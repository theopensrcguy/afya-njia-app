import 'package:flutter/foundation.dart';

import '../../core/i18n.dart';
import '../../core/ids.dart';
import '../../core/money.dart';
import '../../core/format.dart' show shopPayKeys;
import '../../models/product.dart';
import 'dose.dart';

/// One product in the basket, sold in ONE unit (kidonge, kadi or boksi).
/// [quantity] counts that unit: 2 kadi, not 20 tablets.
class CartLine {
  CartLine(this.product, this.unit, this.quantity);

  final Product product;
  ProductUnit unit;
  int quantity;

  int get lineTotal => unit.price * quantity;

  /// What leaves the shelf, in base units: 2 kadi of 10 = 20.
  int get baseQuantity => unit.baseQuantity * quantity;
}

/// One way of paying part of a sale: 15,000 by M-Pesa.
class PaymentPart {
  PaymentPart(this.method, [this.amount = 0]);

  String method; // cash | mobile | insurance | credit | pm:5 (the shop's own way, v0.54)
  int amount; // TSh; for the LAST row of a split it is worked out (the rest)
}

/// Why the payment can't be sent yet.
enum SplitProblem { missingAmount, overTotal, sameMethodTwice, needCustomer, customerNotApproved, overCreditLimit }

/// The basket for one sale, kept OUT of the screen on purpose.
///
/// Why separate: the rules (can't add more than is in stock, totals, building
/// the request) are plain Dart with no widgets, so they are easy to read and
/// easy to test. The screen only draws what the cart says.
///
/// The totals here are a preview for the person at the counter. The server
/// recalculates everything from its own prices; it never trusts these numbers.
class Cart extends ChangeNotifier {
  final Map<int, CartLine> _lines = {}; // product id -> line, keeps the order added

  /// v0.57 dose and prescription by product id (survive a unit or quantity change, and Rudisha).
  final Map<int, LineMed> _med = {};

  /// The dose / prescription of a product in the basket: null for non-medicines.
  /// The first time, it starts from the shop's usual dose.
  LineMed? medOf(Product p) {
    if (!isMedicine(p)) return null;
    return _med.putIfAbsent(p.id, () {
      final u = p.usualDose;
      return u == null ? LineMed() : LineMed(dose: Dose.fromJson(u), auto: true);
    });
  }

  /// After changing a dose or prescription: redraw (the cart itself doesn't change shape).
  void medChanged() => notifyListeners();

  /// v0.57.3 The one medicine whose directions are open; every other line is
  /// one folded line, so the basket grows by a line per medicine, not five.
  int? openMed;

  void openDirections(int? productId) {
    openMed = productId;
    notifyListeners();
  }

  /// v0.57.3 "Mauzo ya jumla?" was answered (or closed) for this basket.
  bool dirsHintSeen = false;

  void hideDirsHint() {
    dirsHintSeen = true;
    notifyListeners();
  }

  /// v0.57.3 A new medicine with no usual dose opens its directions (the one
  /// just added is the one being worked on); the one open before folds.
  void _openIfNew(Product p, bool isNew) {
    if (isNew && TillDirections.on.value && isMedicine(p) && p.usualDose == null) openMed = p.id;
  }

  /// v0.57.3 "Nakili kwa nyingine": the dose of [from] onto the products [to].
  ///
  /// [whole]: the same dose exactly (amount, times, days, food, directions).
  /// Otherwise only the general part: the food choice if [from] has one, and
  /// its directions added to theirs; each medicine keeps its own amount.
  /// Returns how many got it (a line whose directions would pass the label's
  /// limit is left as it was).
  int copyDose(int from, Set<int> to, {required bool whole}) {
    final src = _med[from]?.dose;
    if (src == null) return 0;
    var n = 0;
    for (final l in _lines.values) {
      if (!to.contains(l.product.id) || l.product.id == from) continue;
      final m = medOf(l.product);
      if (m == null) continue;
      final cur = m.dose ?? const Dose();
      final Dose next;
      if (whole) {
        // v0.57.6 the amount goes only to a medicine counted the same way (5 ml of a
        // syrup is not 5 tablets); otherwise it keeps its own amount and takes the rest.
        final fromKind = _lines[from]?.product.doseKind ?? 'unit';
        final same = (l.product.doseKind ?? 'unit') == fromKind;
        next = Dose(
          amount: same ? src.amount : cur.amount,
          times: same ? src.times : cur.times,
          unit: same ? src.unit : cur.unit,
          days: src.days,
          food: src.food,
          note: src.note,
        );
      } else {
        final notes = cur.notes;
        for (final s in src.notes) {
          if (!notes.any((c) => Dose.sameNote(c, s))) notes.add(s);
        }
        next = cur.copy(food: src.food ?? cur.food).withNotes(notes);
      }
      if ((next.note ?? '').length > Dose.maxNoteLength) continue;
      m.dose = next;
      m.auto = false;
      n++;
    }
    notifyListeners();
    return n;
  }

  /// The first line whose prescription question isn't answered (Kamilisha waits for it).
  CartLine? get rxProblem {
    for (final l in _lines.values) {
      if (!l.product.needsRx) continue;
      final m = medOf(l.product);
      if (m == null || !m.rxOk(l.product.rxClass)) return l;
    }
    return null;
  }

  /// Every product's dose and prescription: the photos are sent after the sale.
  Map<int, LineMed> get medicines => Map.unmodifiable(_med);

  String paymentMethod = 'cash'; // cash | mobile | insurance
  int discount = 0;

  /// Paid in parts (e.g. M-Pesa + cash), or null = all one way ([paymentMethod]).
  /// The person types every part except the LAST, which is always "the rest":
  /// so the parts add up to the total by construction, even when the
  /// discount or a quantity changes afterwards.
  List<PaymentPart>? split;

  static const builtIn = ['cash', 'mobile', 'insurance', 'credit'];

  /// The shop's ways in its order (Mipangilio → Njia za malipo), or the four built-in ones.
  static List<String> get methods {
    final shop = shopPayKeys;
    return shop.isEmpty ? builtIn : shop;
  }

  /// Deni is offered only to someone allowed to sell on credit (set by the counter).
  bool creditAllowed = false;
  List<String> get allowedMethods => [for (final m in methods) if (m != 'credit' || creditAllowed) m];

  /// The server takes up to three parts.
  int get maxParts => allowedMethods.length < 3 ? allowedMethods.length : 3;

  /// The customer: who takes the credit part, or (on any sale) someone who agreed to be kept
  /// on record: {id, name, phone, consent, credit_status, available, owes} from GET customers.
  Map<String, dynamic>? customer;

  void setCustomer(Map<String, dynamic>? c) {
    if (!canEdit) return;
    customer = c;
    notifyListeners();
  }

  /// The part of this sale paid later (deni).
  int get creditDue => payments.where((p) => p.method == 'credit').fold<int>(0, (s, p) => s + p.amount);

  /// This sale's id, created on the phone. Sent with the sale so the server
  /// can recognise a retry. A new id is made only after a sale is confirmed.
  String saleId = randomId();

  /// True when we sent the sale but don't know if the server saved it
  /// (timeout, network dropped, server error). While true, the basket is
  /// FROZEN: the only way forward is to send exactly the same sale again.
  ///
  /// Why freeze: if the server did save it and the helper then adds an item
  /// and sends again, the server would return the OLD sale (same id) and the
  /// new item would silently go unrecorded. And if he cleared the basket,
  /// a sale that never arrived would be lost while the customer has the medicine.
  bool uncertain = false;

  List<CartLine> get lines => _lines.values.toList();
  bool get isEmpty => _lines.isEmpty;
  bool get canEdit => !uncertain;
  int get itemCount => _lines.length;
  int get subtotal => _lines.values.fold(0, (sum, line) => sum + line.lineTotal);
  int get total => (subtotal - discount).clamp(0, subtotal);

  /// How many of the line's unit (2 kadi = 2). 0 if not in the basket.
  int quantityOf(int productId) => _lines[productId]?.quantity ?? 0;

  /// The unit this product is being sold in (null if not in the basket).
  ProductUnit? unitOf(int productId) => _lines[productId]?.unit;

  /// Most of [unit] the shelf allows: 336 tablets = 33 kadi of 10.
  static int maxOf(Product product, ProductUnit unit) => product.onHand ~/ unit.baseQuantity;

  /// Returns false if there isn't enough stock to add one more (or the basket is frozen).
  bool add(Product product, [int qty = 1]) {
    if (!canEdit) return false;
    final line = _lines[product.id];
    final unit = line?.unit ?? product.defaultUnit;
    final next = (line?.quantity ?? 0) + qty;
    if (next > maxOf(product, unit)) return false;
    _lines[product.id] = CartLine(product, unit, next);
    _openIfNew(product, line == null);
    notifyListeners();
    return true;
  }

  /// Add [qty] of a chosen unit (a scan, a Haraka tile). If the product is
  /// already in the basket in another unit, that line switches to this unit
  /// and adds up, as long as the shelf allows it.
  bool addIn(Product product, ProductUnit unit, [int qty = 1]) {
    if (!canEdit) return false;
    final line = _lines[product.id];
    final same = line != null && line.unit.sameAs(unit);
    final next = (same ? line.quantity : 0) + qty;
    if (next > maxOf(product, unit)) return false;
    _lines[product.id] = CartLine(product, unit, next);
    _openIfNew(product, line == null);
    _clampDiscount();
    notifyListeners();
    return true;
  }

  /// Switch kidonge ↔ kadi ↔ boksi. Keeps the number if the shelf allows it,
  /// otherwise lowers it to what's there. False if not even one fits.
  bool setUnit(int productId, ProductUnit unit) {
    if (!canEdit) return false;
    final line = _lines[productId];
    if (line == null) return false;
    final max = maxOf(line.product, unit);
    if (max == 0) return false;
    line.unit = unit;
    line.quantity = line.quantity.clamp(1, max);
    _clampDiscount();
    notifyListeners();
    return true;
  }

  /// Set an exact quantity (e.g. typed "21"). 0 removes the line.
  bool setQuantity(int productId, int qty) {
    if (!canEdit) return false;
    final line = _lines[productId];
    if (line == null) return false;
    if (qty <= 0) {
      _lines.remove(productId);
    } else if (qty > maxOf(line.product, line.unit)) {
      return false;
    } else {
      line.quantity = qty;
    }
    _clampDiscount();
    notifyListeners();
    return true;
  }

  /// "Futa zote" (v0.49): every line out, the rest of the sale (payment,
  /// customer) kept. Returns what was there, so "Rudisha" can put it back.
  List<CartLine> takeAllLines() {
    if (!canEdit) return const [];
    final was = [for (final l in _lines.values) CartLine(l.product, l.unit, l.quantity)];
    _lines.clear();
    _clampDiscount();
    notifyListeners();
    return was;
  }

  /// Put lines back (undo of × or Futa zote), in their order, as far as the shelf allows.
  void restoreLines(List<CartLine> lines) {
    if (!canEdit) return;
    for (final l in lines) {
      final max = maxOf(l.product, l.unit);
      if (max > 0) _lines[l.product.id] = CartLine(l.product, l.unit, l.quantity.clamp(1, max));
    }
    _clampDiscount();
    notifyListeners();
  }

  void setPaymentMethod(String method) {
    if (!canEdit) return;
    paymentMethod = method;
    notifyListeners();
  }

  bool get isSplit => split != null;

  /// Start paying in parts. The usual case is "some by M-Pesa, the rest cash",
  /// so the typed row is the non-cash one and cash takes the rest.
  void startSplit() {
    if (!canEdit) return;
    final other = allowedMethods.firstWhere((m) => m != 'cash', orElse: () => 'mobile');
    split = paymentMethod == 'cash'
        ? [PaymentPart(other), PaymentPart('cash')]
        : [PaymentPart(paymentMethod), PaymentPart('cash')];
    notifyListeners();
  }

  void endSplit() {
    if (!canEdit) return;
    split = null;
    notifyListeners();
  }

  void setSplitAmount(int i, int amount) {
    if (!canEdit || split == null || i >= split!.length - 1) return;
    split![i].amount = amount < 0 ? 0 : amount;
    notifyListeners();
  }

  void setSplitMethod(int i, String method) {
    if (!canEdit || split == null || i >= split!.length) return;
    split![i].method = method;
    notifyListeners();
  }

  /// A third way (e.g. insurance + M-Pesa + cash), typed, before "the rest".
  void addSplitPart() {
    if (!canEdit || split == null || split!.length >= maxParts) return;
    final used = split!.map((p) => p.method).toSet();
    split!.insert(split!.length - 1, PaymentPart(allowedMethods.firstWhere((m) => !used.contains(m))));
    notifyListeners();
  }

  void removeSplitPart(int i) {
    if (!canEdit || split == null || split!.length <= 2) return;
    split!.removeAt(i);
    notifyListeners();
  }

  /// The parts as they'd be sent; the last one gets whatever is left.
  List<PaymentPart> get payments {
    final parts = split;
    if (parts == null) return [PaymentPart(paymentMethod, total)];
    final typed = [for (final p in parts.take(parts.length - 1)) PaymentPart(p.method, p.amount)];
    final rest = total - typed.fold<int>(0, (s, p) => s + p.amount);
    return [...typed, PaymentPart(parts.last.method, rest)];
  }

  /// Null when the payment can be sent. The server checks the same again.
  SplitProblem? get splitProblem {
    if (split != null) {
      final ps = payments;
      if (ps.take(ps.length - 1).any((p) => p.amount <= 0)) return SplitProblem.missingAmount;
      if (ps.last.amount <= 0) return SplitProblem.overTotal;
      if (ps.map((p) => p.method).toSet().length != ps.length) return SplitProblem.sameMethodTwice;
    }
    // Deni: someone approved must take it, within what they may still owe.
    final credit = creditDue;
    if (credit > 0) {
      final c = customer;
      if (c == null) return SplitProblem.needCustomer;
      if (c['credit_status'] == 'blocked') return SplitProblem.customerNotApproved;
      final available = c['available'] as int?;
      if (available != null && credit > available) return SplitProblem.overCreditLimit;
    }
    return null;
  }

  void setDiscount(int value) {
    if (!canEdit) return;
    discount = value < 0 ? 0 : value;
    _clampDiscount();
    notifyListeners();
  }

  void _clampDiscount() {
    if (discount > subtotal) discount = subtotal;
  }

  /// We sent it, but the answer never came back.
  void markUncertain() {
    uncertain = true;
    notifyListeners();
  }

  /// The server answered "no" (e.g. not enough stock): nothing was saved,
  /// so the helper may fix the basket. The same id can be reused safely.
  void markRejected() {
    uncertain = false;
    notifyListeners();
  }

  /// The server confirmed the sale: start a fresh basket with a NEW id.
  /// Bima: what the insurer's claim needs (insurer, member_number, patient_name…), v0.46.1.
  Map<String, String> insurance = {};

  /// Some or all of this sale is paid by an insurer.
  bool get usesInsurance => payments.any((p) => p.method == 'insurance' && p.amount > 0);

  void setInsurance(Map<String, String> details) {
    insurance = details;
    notifyListeners();
  }

  void clear() {
    insurance = {};
    _lines.clear();
    _med.clear();
    openMed = null;
    dirsHintSeen = false;
    discount = 0;
    paymentMethod = 'cash';
    split = null;
    customer = null;
    uncertain = false;
    saleId = randomId();
    notifyListeners();
  }

  // ------------------------------------------------------------ v0.66.11 saved carts

  /// The basket as it is, to keep on the phone ("Weka kando", or left the screen).
  /// A prescription photo is not kept (it can be big): it is asked for again.
  Map<String, dynamic> toSaved() => {
        'lines': [
          for (final l in _lines.values) {'product': l.product.toJson(), 'unit_id': l.unit.id, 'unit_name': l.unit.name, 'unit_price': l.unit.price, 'qty': l.quantity},
        ],
        'discount': discount,
        'payment': paymentMethod,
        'customer': customer,
        'insurance': insurance,
        'med': {
          for (final e in _med.entries)
            if (_lines.containsKey(e.key))
              '${e.key}': {'dose': e.value.dose?.toJson(), 'auto': e.value.auto, 'rx': e.value.rx, 'photo': e.value.photo != null},
        },
      };

  /// Put a saved basket back. [now]: the products as they are now (null = no
  /// network: as they were saved). Returns what changed since it was saved,
  /// one line each, for the person to see before charging.
  List<String> restoreSaved(Map<String, dynamic> saved, Map<int, Product>? now) {
    clear();
    final changes = <String>[];
    final meds = ((saved['med'] as Map?) ?? const {}).cast<String, dynamic>();
    for (final raw in ((saved['lines'] as List?) ?? const [])) {
      final l = (raw as Map).cast<String, dynamic>();
      final was = Product.fromJson((l['product'] as Map).cast<String, dynamic>());
      final p = now == null ? was : now[was.id];
      if (p == null) {
        changes.add(tr(':name haiuzwi tena hapa: imeondolewa.', {'name': was.name}));
        continue;
      }
      final uid = l['unit_id'] as int?;
      final unit = p.units.firstWhere((u) => uid != null ? u.id == uid : u.name == l['unit_name'], orElse: () => p.defaultUnit);
      final oldPrice = (l['unit_price'] as num?)?.toInt() ?? unit.price;
      if (now != null && unit.price != oldPrice) {
        changes.add(tr(':name: bei sasa :a (ilikuwa :b).', {'name': p.name, 'a': groupDigits(unit.price), 'b': groupDigits(oldPrice)}));
      }
      final want = (l['qty'] as num).toInt();
      final max = maxOf(p, unit);
      if (max <= 0) {
        changes.add(tr(':name imekwisha: imeondolewa.', {'name': p.name}));
        continue;
      }
      if (want > max) changes.add(tr(':name: zimebaki :a tu, kikapu kilikuwa na :b.', {'name': p.name, 'a': max, 'b': want}));
      _lines[p.id] = CartLine(p, unit, want.clamp(1, max));
      final m = (meds['${p.id}'] as Map?)?.cast<String, dynamic>();
      if (m != null && isMedicine(p)) {
        final med = LineMed(dose: m['dose'] == null ? null : Dose.fromJson((m['dose'] as Map).cast<String, dynamic>()), auto: m['auto'] == true);
        med.rx.addAll(((m['rx'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', '$v')));
        _med[p.id] = med;
        if (m['photo'] == true) changes.add(tr(':name: piga picha ya cheti tena.', {'name': p.name}));
      }
    }
    discount = (saved['discount'] as num?)?.toInt() ?? 0;
    final pay = saved['payment'] as String?;
    if (pay != null && allowedMethods.contains(pay)) paymentMethod = pay;
    customer = (saved['customer'] as Map?)?.cast<String, dynamic>();
    insurance = ((saved['insurance'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', '$v'));
    _clampDiscount();
    notifyListeners();
    return changes;
  }

  /// The body for POST /api/sales. [withPrices] (v0.56, a sale kept offline):
  /// each line also says the price the customer paid for one unit.
  Map<String, dynamic> toRequest({bool withPrices = false}) => {
        'client_uuid': saleId,
        'items': [
          for (final line in _lines.values)
            {
              'product_id': line.product.id,
              'quantity': line.quantity,
              // The server charges this unit's price and takes quantity × size from stock.
              if (line.unit.id != null) 'unit_id': line.unit.id,
              if (withPrices) 'price': line.unit.price,
              // v0.57 how to take it, and the prescription (a photo follows, except offline)
              ...() {
                final m = _med[line.product.id];
                if (m == null) return const <String, dynamic>{};
                return {
                  // v0.57.3 Maelekezo off (a bulk sale): no dose goes, so none prints.
                  if (TillDirections.on.value && m.dose != null && !m.dose!.isEmpty) 'dose': m.dose!.toJson(),
                  if (line.product.needsRx)
                    'rx': {
                      for (final e in m.rx.entries)
                        if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
                      if (m.photo != null && !withPrices) 'photo': true,
                    },
                };
              }(),
            },
        ],
        // Paid in parts: the server checks they add up to the total exactly.
        if (split != null)
          'payments': [for (final p in payments) {'method': p.method, 'amount': p.amount}]
        else
          'payment_method': paymentMethod,
        'discount': discount,
        if (usesInsurance && insurance.isNotEmpty) 'insurance': insurance,
        // On credit the customer is needed; otherwise they go on the sale only if they agreed to be kept on record.
        if (customer != null && (creditDue > 0 || customer!['consent'] == true)) 'customer_id': customer!['id'],
      };
}
