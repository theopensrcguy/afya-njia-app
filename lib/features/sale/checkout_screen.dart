import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/format.dart' show payUsesOf, asInt, paymentLabels, partLabel, payNumberOf, payKindOf;
import '../../core/money.dart';
import '../../core/units.dart';
import '../credit/customer_picker.dart';
import '../customers/customer_consent.dart';
import 'cart.dart';
import 'quantity_dialog.dart';
import '../../core/i18n.dart';
import '../insurance/insurance_form.dart';
import '../../core/product_photo.dart';
import '../../core/smooth.dart';
import '../../models/product.dart';
import '../../core/receipt_share.dart';
import '../../models/staff.dart';
import '../../core/offline_sales.dart';
import 'dose.dart';
import 'medicine_row.dart';

/// Checkout: the basket in full, quantities, discount, payment, "Kamilisha".
///
/// Why a separate screen: on the search screen the basket competed for space
/// with the results and the keyboard. Here it has the whole screen, and the
/// search screen keeps the whole screen for searching.
///
/// It shares the SAME Cart object as the search screen (passed in, not copied),
/// so a change here shows there instantly and nothing has to be synced.
/// Pops with `true` when a sale was completed.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.api, required this.cart, this.canApproveCredit = false, this.asSheet = false, this.seller});

  /// Who is selling (v0.56): a sale kept offline is sent under this person only.
  final Staff? seller;

  /// Opened as a sheet over the counter: a ⌄ closes it to keep choosing.
  final bool asSheet;

  final ApiClient api;
  final Cart cart;

  /// A new customer added here is approved at once (else they wait for the owner).
  final bool canApproveCredit;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  bool _submitting = false;

  Cart get _cart => widget.cart;

  @override
  void initState() {
    super.initState();
    TillDirections.load(); // v0.57.3 Maelekezo on / off, as this phone last had it
  }

  /// v0.57 What's printed under a medicine: "1 kidonge mara 3 kwa siku, siku 5", or null.
  String? _doseText(CartLine l) {
    if (!TillDirections.on.value) return null; // v0.57.3 Maelekezo off: none printed
    final Dose? d = _cart.medicines[l.product.id]?.dose;
    return d == null || d.isEmpty ? null : d.text(l.product.baseUnit);
  }

  /// v0.57 The prescription photos taken at the till go to the sale's medicines, quietly
  /// in the background; a failure is said, the sale stands either way.
  void _sendRxPhotos(Map<String, dynamic> sale) {
    final meds = _cart.medicines;
    for (final m in ((sale['medicines'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      final lm = meds[(m['product_id'] as num).toInt()];
      if (lm?.photo == null) continue;
      widget.api.upload('sale-medicines/${m['id']}/photo', 'photo', lm!.photo!, lm.photoName ?? 'cheti.jpg').catchError((Object e) {
        if (mounted) _showMessage(tr('Picha ya cheti haikutumwa: :e', {'e': e is ApiException ? e.message : '$e'}));
        return null;
      });
    }
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty || _submitting) return;
    // Bima: ask for the claim details once before sending (they can be filled
    // later in Madai ya bima, but the till is where the card is in hand).
    if (_cart.usesInsurance && !_insuranceComplete && !_cart.uncertain) {
      final ok = await _editInsurance(skip: true);
      if (ok == null || !mounted) return;
    }
    setState(() => _submitting = true);
    // v0.56: already known to be offline: keep it on the phone now, not after a 15-second wait.
    if (!apiOnline.value && _canKeepOffline) {
      try {
        await _keepOffline();
      } finally {
        if (mounted) setState(() => _submitting = false);
      }
      return;
    }
    try {
      final sale = await widget.api.post('sales', _cart.toRequest()) as Map<String, dynamic>;
      if (!mounted) return;
      if (sale['status'] == 'awaiting_credit') {
        // A credit REQUEST: held until the owner says yes. The answer shows on Madeni.
        await _showRequested(sale);
        _cart.clear();
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      _sendRxPhotos(sale);
      await _showReceipt(sale);
      _cart.clear();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (_isUncertain(e) && _canKeepOffline) {
        // v0.56: no network. Keep it on the phone with the SAME sale id: if the server
        // did get it, sending again later returns that sale, so it never counts twice.
        await _keepOffline();
      } else if (_isUncertain(e)) {
        // We don't know if it was saved. Freeze the basket; the retry
        // button resends the SAME sale id, so it can never count twice.
        _cart.markUncertain();
        _showMessage(_cart.creditDue > 0
            // v0.56 credit needs the server (limit, approval): say so, it isn't a fault
            ? tr('Mtandao umekatika. Deni haliwezi kuuzwa bila mtandao. Bonyeza "Tuma tena" mtandao ukirudi, au lipwe pesa taslimu.')
            : tr('Mtandao umekatika. Mauzo hayajathibitishwa. Bonyeza "Tuma tena".'));
      } else {
        // A clear "no" from the server: nothing was saved, the basket can be fixed.
        // The message is already the right Swahili sentence,
        // e.g. "Punguzo zaidi ya 10% linahitaji mmiliki."
        _cart.markRejected();
        _showMessage(e.message);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// v0.56: can this basket be sold with no network? Not on credit (its limit and
  /// approval need the server), and only within the offline limits.
  bool get _canKeepOffline =>
      widget.seller != null && _cart.creditDue == 0 && OfflineSales.instance.blockedReason == null;

  /// Keep the sale on the phone, show its receipt (SMS and print work offline), start a new basket.
  Future<void> _keepOffline() async {
    final seller = widget.seller!;
    final lines = _cart.lines;
    final total = _cart.total;
    final entry = await OfflineSales.instance.keep(
      body: _cart.toRequest(withPrices: true),
      lines: [for (final l in lines) {'product_id': l.product.id, 'base': l.quantity * l.unit.baseQuantity}],
      total: total,
      userId: seller.id,
      userName: seller.name,
    );
    final receipt = localReceipt(
      shop: {...?seller.receipt, 'name': seller.receipt?['name'] ?? seller.shopName ?? ''},
      ref: '${entry['ref']}',
      items: [
        for (final l in lines)
          {
            'name': l.product.name,
            'qty': l.quantity,
            'unit': unitLabel(l.unit.name, l.quantity),
            'total': l.lineTotal,
            // v0.57 the dose goes on the temporary receipt too
            'dose': _doseText(l),
          },
      ],
      discount: _cart.discount,
      total: total,
      payments: [for (final p in _cart.payments) if (p.amount > 0) {'label': paymentLabels[p.method] ?? p.method, 'amount': p.amount}],
      seller: seller.name,
      customer: _cart.customer?['name'] as String?,
    );
    final phone = '${_cart.customer?['phone'] ?? ''}';
    if (mounted) await _showOfflineReceipt(entry, receipt, phone);
    _cart.clear();
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _showOfflineReceipt(Map<String, dynamic> entry, Map<String, dynamic> receipt, String phone) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.cloud_off_rounded, color: warnAmber, size: 44),
        title: const T('Mauzo yamehifadhiwa kwenye simu'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: warnSoft, borderRadius: BorderRadius.circular(99)),
            child: Text(tr('Risiti ya muda · :r', {'r': entry['ref']}), style: const TextStyle(color: warnAmber, fontWeight: FontWeight.w700, fontSize: 12.5)),
          ),
          const SizedBox(height: 8),
          Text(formatTsh(asInt(entry['total'])), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(tr('Hakuna mtandao. Yatatumwa yenyewe mtandao ukirudi, na namba rasmi ya risiti itakuja hapo.'),
              textAlign: TextAlign.center, style: const TextStyle(color: mutedText, fontSize: 13)),
        ]),
        actionsOverflowButtonSpacing: 8,
        actions: [
          OutlinedButton.icon(
            onPressed: () => shareReceiptSheet(d, api: widget.api, saleId: 0, receipt: receipt, phone: phone, offline: true),
            icon: const Icon(Icons.sms_outlined, size: 18),
            label: const T('SMS au chapisha risiti'),
          ),
          FilledButton(onPressed: () => Navigator.of(d).pop(), child: const T('Mteja anayefuata')),
        ],
      ),
    );
  }

  /// Errors where the sale MIGHT have been saved: the request may have reached
  /// the server before the network dropped, or the server failed half-way.
  /// Everything else (wrong discount, not enough stock, ...) is a definite "no".
  bool _isUncertain(ApiException e) =>
      e.code == 'offline' || e.code == 'timeout' || (e.status != null && e.status! >= 500);

  /// The receipt as plain text: what WhatsApp sends. Built from the basket
  /// (still full while the dialog is open) and the server's sale.
  String _receiptText(Map<String, dynamic> sale) {
    final shop = (sale['shop'] as Map?) ?? const {};
    final parts = (sale['payments'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final discount = (sale['discount'] as num?)?.toInt() ?? 0;
    return [
      '*${shop['name'] ?? ''}*',
      if ((shop['location'] ?? '').toString().isNotEmpty) '${shop['location']}',
      // Mipangilio (v0.52): the shop's number and TIN, when it chose to show them.
      if ((shop['phone'] ?? '').toString().isNotEmpty) '${tr('Simu')}: ${shop['phone']}',
      if ((shop['tin'] ?? '').toString().isNotEmpty) 'TIN: ${shop['tin']}',
      '${tr('Risiti')} ${sale['receipt_number']}',
      '',
      for (final l in _cart.lines)
        '${l.product.name}\n  ${l.quantity} ${unitLabel(l.unit.name, l.quantity)} × ${formatTsh(l.unit.price)} = ${formatTsh(l.lineTotal)}',
      '',
      if (discount > 0) '${tr('Punguzo')}: -${formatTsh(discount)}',
      '*${tr('Jumla')}: ${formatTsh(sale['total'] as int)}*',
      for (final p in parts) '${partLabel(p)}: ${formatTsh(p['amount'] as int)}',
      // v0.54: "Lipa kwa: M-Pesa 512345", the numbers the shop wants on receipts.
      if (((shop['pay_numbers'] as List?) ?? const []).isNotEmpty) ...[
        '',
        tr('Lipa kwa:'),
        for (final n in (shop['pay_numbers'] as List).cast<Map>()) '${n['name']} ${n['number']}',
      ],
      '',
      if (_cart.customer != null && parts.any((p) => p['method'] == 'credit')) '${tr('Deni la')}: ${_cart.customer!['name']}',
      if (sale['seller'] != null && shop['show_seller'] != false) tr('Umehudumiwa na :name', {'name': sale['seller']}),
      (shop['footer'] ?? '').toString().isNotEmpty ? '${shop['footer']}' : tr('Asante!'),
    ].join('\n');
  }

  /// v0.55: the receipt as a picture, PDF or link, by WhatsApp, SMS, print or any app.
  /// A server before v0.55 sends no receipt data: then WhatsApp with the text, as before.
  Future<void> _shareReceipt(Map<String, dynamic> sale, BuildContext dialogContext) async {
    if (sale['receipt'] is Map) {
      return shareReceiptSheet(dialogContext, api: widget.api, saleId: asInt(sale['id']),
          receipt: (sale['receipt'] as Map).cast<String, dynamic>(), phone: '${_cart.customer?['phone'] ?? ''}');
    }
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(_receiptText(sale))}');
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && dialogContext.mounted) {
      ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(tr('WhatsApp haikufunguka kwenye simu hii.'))));
    }
  }

  Future<void> _showRequested(Map<String, dynamic> sale) {
    final credit = ((sale['payments'] as List?) ?? const []).cast<Map<String, dynamic>>()
        .where((p) => p['method'] == 'credit').fold<int>(0, (s, p) => s + (p['amount'] as num).toInt());
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => AlertDialog(
        icon: const Icon(Icons.hourglass_top_rounded, color: warnAmber, size: 44),
        title: const T('Ombi la deni limetumwa'),
        content: Text(
          '${tr('Deni la :a kwa :name linasubiri idhini ya mmiliki. Dawa zimewekwa pembeni.', {'a': formatTsh(credit), 'name': _cart.customer?['name'] ?? ''})}\n\n'
          '${tr('Angalia jibu kwenye Zaidi → Madeni. Ukikubaliwa, mpe mteja dawa.')}',
        ),
        actions: [FilledButton(onPressed: () => Navigator.of(dialog).pop(), child: const T('Sawa'))],
      ),
    );
  }

  Future<void> _showReceipt(Map<String, dynamic> sale) {
    // A customer who agreed (and has a phone) may be reminded before the medicine runs out.
    final who = sale['customer_id'] != null && customerWantsReminders(_cart.customer) && '${_cart.customer!['phone'] ?? ''}'.isNotEmpty ? _cart.customer : null;
    final seen = <int>{};
    final refill = [for (final l in _cart.lines) if (seen.add(l.product.id)) (productId: l.product.id, name: l.product.name)];
    // v0.57 an ongoing medicine (a dose with no "siku N") suggests when it runs out: 60 at 1×2 = 30 days.
    final lasts = <int, int>{};
    for (final l in TillDirections.on.value ? _cart.lines : const <CartLine>[]) {
      final d = _cart.medicines[l.product.id]?.dose;
      final n = d == null || d.days != null ? null : d.lastsDays(l.baseQuantity);
      if (n != null) lasts[l.product.id] = n;
    }
    String? remindOn;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (receipt) => StatefulBuilder(builder: (receipt, setReceipt) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: brandGreen, size: 48),
        title: const T('Mauzo yamekamilika'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(sale['receipt_number'] as String, style: const TextStyle(color: mutedText)),
            const SizedBox(height: 8),
            Text(formatTsh(sale['total'] as int), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            // Paid in parts: say how, so the seller can check before the customer leaves.
            if ((sale['payments'] as List?)?.length case final n? when n > 1) ...[
              const SizedBox(height: 6),
              for (final p in (sale['payments'] as List).cast<Map<String, dynamic>>())
                Text('${partLabel(p)}: ${formatTsh(p['amount'] as int)}', style: const TextStyle(color: mutedText)),
            ],
            if (remindOn != null) ...[
              const SizedBox(height: 10),
              Text(tr('Kikumbusho kimewekwa: atakumbushwa :d.', {'d': dayText(remindOn)}), textAlign: TextAlign.center, style: const TextStyle(color: brandGreen)),
            ],
          ],
        ),
        actionsOverflowButtonSpacing: 8,
        actions: [
          if (who != null && remindOn == null)
            OutlinedButton.icon(
              onPressed: () async {
                final on = await askRefillReminder(receipt, api: widget.api, customer: who, saleId: (sale['id'] as num).toInt(), lines: refill, suggested: lasts);
                if (on != null && receipt.mounted) setReceipt(() => remindOn = on);
              },
              icon: const Icon(Icons.notifications_active_outlined, size: 18),
              label: const T('Mkumbushe kurudia dawa'),
            ),
          OutlinedButton.icon(
            onPressed: () => _shareReceipt(sale, receipt),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: const T('Tuma risiti'),
          ),
          FilledButton(onPressed: () => Navigator.of(receipt).pop(), child: const T('Mteja anayefuata')),
        ],
      )),
    );
  }

  Future<void> _editDiscount() async {
    final value = await askText(
      context,
      title: tr('Punguzo (TSh)'),
      label: tr('Kiasi'),
      helper: tr('Jumla: :a', {'a': formatTsh(_cart.subtotal)}),
      initial: _cart.discount == 0 ? '' : '${_cart.discount}',
      money: true,
      clearLabel: tr('Ondoa'), // "Ondoa" returns '' = no discount
    );
    if (value != null) _cart.setDiscount(int.tryParse(value) ?? 0);
  }

  Future<void> _typeQuantity(CartLine line) async {
    final value = await askQuantity(context, line.product, line.quantity, unit: line.unit);
    if (value == null || !mounted) return;
    if (!_cart.setQuantity(line.product.id, value)) {
      _showMessage(tr('Hisa haitoshi: :name (zilizopo :a).', {'name': line.product.name, 'a': describeStock(line.product.onHand, line.product.units)}));
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), backgroundColor: dangerRed));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // v0.57.3 the Maelekezo switch redraws the basket too
      listenable: Listenable.merge([_cart, TillDirections.on]),
      builder: (context, _) => PopScope(
        // While a sale is uncertain, leaving would throw away a basket that
        // may or may not have been recorded, so the back button is blocked.
        canPop: !_cart.uncertain,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _showMessage(tr('Tuma mauzo haya kwanza kabla ya kutoka.'));
        },
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: !widget.asSheet,
            leading: widget.asSheet
                ? IconButton(
                    tooltip: tr('Endelea kuchagua'),
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                    onPressed: () => Navigator.of(context).maybePop(),
                  )
                : null,
            // v0.47.3: smaller title and a compact "+ Ongeza" pill, so "Kikapu · 1 bidhaa" is never cut.
            titleSpacing: widget.asSheet ? 0 : null,
            title: Text(tr('Kikapu · :item_count bidhaa', {'item_count': _cart.itemCount}),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            actions: [
              if (widget.asSheet)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const T('Ongeza'),
                  ),
                ),
            ],
          ),
          body: _cart.isEmpty ? _buildEmpty() : _buildBasket(),
        ),
      ),
    );
  }

  static IconData _payIcon(String key) => switch (payKindOf(key)) {
        'cash' => Icons.payments_outlined,
        'mobile' => Icons.phone_android_rounded,
        'bank' => Icons.credit_card_rounded,
        'insurance' => Icons.health_and_safety_outlined,
        'credit' => Icons.account_balance_wallet_outlined,
        _ => Icons.payments_outlined,
      };

  /// v0.58.2 The shop's three most used ways in the last 30 days (Taslimu always
  /// among them), Taslimu first. Fewer than four ways: all of them.
  List<String> get _topPay {
    final all = _cart.allowedMethods;
    if (all.length <= 3) return all;
    final pos = {for (var i = 0; i < all.length; i++) all[i]: i};
    final byUse = [...all]..sort((a, b) {
        final u = payUsesOf(b).compareTo(payUsesOf(a));
        return u != 0 ? u : pos[a]!.compareTo(pos[b]!);
      });
    var top = byUse.take(3).toList();
    if (all.contains('cash') && !top.contains('cash')) top = [top[0], top[1], 'cash'];
    top.sort((a, b) => a == 'cash' ? -1 : (b == 'cash' ? 1 : byUse.indexOf(a).compareTo(byUse.indexOf(b))));
    return top;
  }

  /// One row: the top ways, then Zaidi (the rest, and Gawanya malipo).
  /// At least 48 tall; the chosen one has a ✓ as well as the green, and a
  /// long label goes to two lines instead of being cut.
  Widget _payRow() {
    final top = _topPay;
    final chosen = _cart.paymentMethod;
    final inMore = !top.contains(chosen);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xFFEFF4F2), borderRadius: BorderRadius.circular(16)),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final m in top) Expanded(child: _paySegment(paymentLabels[m] ?? m, chosen == m, () => _cart.setPaymentMethod(m))),
          Expanded(
            child: _paySegment(
              inMore ? (paymentLabels[chosen] ?? chosen) : tr('Zaidi'),
              inMore,
              _morePay,
              trailing: Icons.expand_more_rounded,
            ),
          ),
        ]),
      ),
    );
  }

  Widget _paySegment(String label, bool on, VoidCallback onTap, {IconData? trailing}) {
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _cart.canEdit
              ? () {
                  HapticFeedback.selectionClick();
                  onTap();
                }
              : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: on ? BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: brandGreen, width: 1.5)) : null,
            alignment: Alignment.center,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (on) ...[const Icon(Icons.check_rounded, size: 16, color: brandGreen), const SizedBox(width: 3)],
              Flexible(
                child: Text(label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, height: 1.15, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? brandGreen : inkColor)),
              ),
              if (trailing != null && !on) Icon(trailing, size: 18, color: mutedText),
            ]),
          ),
        ),
      ),
    );
  }

  /// Zaidi: every other way of paying, and Gawanya malipo.
  Future<void> _morePay() async {
    final top = _topPay;
    final rest = [for (final m in _cart.allowedMethods) if (!top.contains(m)) m];
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Align(alignment: Alignment.centerLeft, child: T('Njia nyingine za malipo', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          ),
          for (final m in rest)
            ListTile(
              minTileHeight: 52,
              leading: Icon(_payIcon(m), color: _cart.paymentMethod == m ? brandGreen : mutedText),
              title: Text(paymentLabels[m] ?? m, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: payNumberOf(m) == null ? null : Text(tr('Namba :n', {'n': payNumberOf(m)!})),
              trailing: _cart.paymentMethod == m ? const Icon(Icons.check_rounded, color: brandGreen) : null,
              onTap: () => Navigator.of(s).pop(m),
            ),
          if (_cart.maxParts >= 2)
            ListTile(
              minTileHeight: 52,
              leading: const Icon(Icons.call_split, color: mutedText),
              title: const T('Gawanya malipo', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: T('Sehemu kwa simu, sehemu taslimu…'),
              onTap: () => Navigator.of(s).pop('__split'),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == '__split') {
      _cart.startSplit();
    } else {
      _cart.setPaymentMethod(pick);
    }
  }

  /// "+ Mteja" as a small link (the customer is optional on a cash sale).
  Widget _addCustomerLink() => TextButton.icon(
        onPressed: _cart.canEdit
            ? () async {
                final picked = await pickCustomer(context, api: widget.api, canApprove: widget.canApproveCredit, forCredit: false);
                if (picked == null) return;
                _cart.setCustomer(picked);
                if (!customerAgreed(picked) && mounted) {
                  final yes = await askCustomerConsent(context, api: widget.api, customer: picked);
                  if (yes != null && _cart.customer?['id'] == picked['id']) _cart.setCustomer({...picked, ...yes});
                }
              }
            : null,
        style: TextButton.styleFrom(minimumSize: const Size(48, 44), visualDensity: VisualDensity.compact),
        icon: const Icon(Icons.person_add_alt_1_outlined, size: 17),
        label: const T('Weka mteja'),
      );

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const T('Kikapu ni tupu.', style: TextStyle(color: mutedText)),
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: () => Navigator.of(context).pop(), child: const T('Rudi kutafuta')),
        ],
      ),
    );
  }

  Widget _buildBasket() {
    // v0.57.1 The pay panel's limit comes from the space this sheet really has.
    // It used to be 60% of the whole screen: with a keyboard up (the "how many?"
    // dialog, a split part) the sheet shrinks but the panel didn't, and the
    // column ran 43 px past the bottom (the yellow and black stripes).
    return LayoutBuilder(builder: (context, box) => Column(
      children: [
        if (_cart.uncertain)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFF1D6), borderRadius: BorderRadius.circular(10)),
            child: Text(
              tr('Mauzo haya hayajathibitishwa kwa sababu ya mtandao. Kikapu kimefungwa. Bonyeza "Tuma tena" hadi yathibitishwe. Hayatahesabiwa mara mbili.'),
              style: TextStyle(color: warnAmber, fontWeight: FontWeight.w600),
            ),
          ),
        // v0.49: count + "Futa zote" above the lines, which get the space left and scroll.
        _linesHeader(),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            itemCount: _cart.lines.length,
            itemBuilder: (context, i) {
              final line = _cart.lines[i];
              return Dismissible(
                key: ValueKey('line-${line.product.id}'),
                direction: _cart.canEdit ? DismissDirection.endToStart : DismissDirection.none,
                background: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 22),
                  decoration: BoxDecoration(color: dangerSoft, borderRadius: BorderRadius.circular(18)),
                  child: const Icon(Icons.delete_outline_rounded, color: dangerRed),
                ),
                onDismissed: (_) => _removeLine(line),
                child: Appear(index: i.clamp(0, 6), child: _line(line)),
              );
            },
          ),
        ),
        _buildPayPanel(maxHeight: box.maxHeight * 0.62),
      ],
    ));
  }

  /// "Bidhaa 3 · vipande 14", the Maelekezo switch (v0.57.3) and Futa zote (with Rudisha).
  Widget _linesHeader() {
    final pieces = _cart.lines.fold<int>(0, (n, l) => n + l.quantity);
    final hasMed = _cart.lines.any((l) => isMedicine(l.product));
    final dirs = TillDirections.on.value;
    // Ten lines or more is usually a clinic or another shop: directions aren't needed.
    final hint = hasMed && dirs && !_cart.dirsHintSeen && _cart.lines.length >= 10 && _cart.canEdit;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
        child: Row(children: [
          Expanded(
            child: Text(tr('Bidhaa :n · vipande :m', {'n': _cart.itemCount, 'm': pieces}),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
          ),
          if (hasMed) _dirsSwitch(dirs),
          TextButton.icon(
            onPressed: _cart.canEdit ? _clearLines : null,
            style: TextButton.styleFrom(foregroundColor: dangerRed, visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.delete_sweep_outlined, size: 19),
            label: const T('Futa zote'),
          ),
        ]),
      ),
      if (hint)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          decoration: BoxDecoration(color: warnSoft, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(child: T('Mauzo ya jumla? Maelekezo ya dawa hayahitajiki.', style: const TextStyle(fontSize: 12.5, color: warnAmber, fontWeight: FontWeight.w600))),
            TextButton(
              onPressed: () {
                TillDirections.set(false);
                _cart.hideDirsHint();
              },
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: warnAmber),
              child: const T('Zima'),
            ),
            IconButton(
              tooltip: tr('Funga'),
              visualDensity: VisualDensity.compact,
              onPressed: _cart.hideDirsHint,
              icon: const Icon(Icons.close_rounded, size: 18, color: warnAmber),
            ),
          ]),
        ),
    ]);
  }

  /// v0.57.3 "Maelekezo ✓ / ✕": directions on this sale, remembered on this phone.
  Widget _dirsSwitch(bool on) => Tooltip(
        message: on ? tr('Maelekezo ya dawa yanachapishwa. Gusa kuzima (mauzo ya jumla).') : tr('Maelekezo ya dawa yamezimwa. Gusa kuwasha.'),
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: _cart.canEdit
              ? () {
                  HapticFeedback.selectionClick();
                  TillDirections.set(!on);
                  _cart.hideDirsHint();
                }
              : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: on ? primarySoft : Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: on ? primaryStrong : const Color(0xFFDCE5E1)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(on ? Icons.check_rounded : Icons.close_rounded, size: 14, color: on ? primaryStrong : mutedText),
              const SizedBox(width: 3),
              T('Maelekezo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? primaryStrong : mutedText)),
            ]),
          ),
        ),
      );

  void _clearLines() {
    HapticFeedback.mediumImpact();
    final was = _cart.takeAllLines();
    if (was.isEmpty) return;
    _undo(tr('Kikapu kimeondolewa'), () => _cart.restoreLines(was));
  }

  /// × or swipe: the whole line out, with Rudisha for 4 seconds.
  void _removeLine(CartLine line) {
    HapticFeedback.selectionClick();
    final was = CartLine(line.product, line.unit, line.quantity);
    _cart.setQuantity(line.product.id, 0);
    _undo(tr(':name imeondolewa', {'name': line.product.name}), () => _cart.restoreLines([was]));
  }

  void _undo(String text, VoidCallback undo) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    showUndoSnack(m, SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      action: SnackBarAction(label: tr('Rudisha'), onPressed: undo),
    ));
  }

  /// One line (v0.49): photo, name and ×; the units as chips with their
  /// price (tap to switch kidonge ↔ kadi ↔ boksi); "zimebaki 2 tu" when the
  /// shelf is nearly out; − n + (tap n to type it), and the line total.
  Widget _line(CartLine line) {
    final p = line.product;
    final max = Cart.maxOf(p, line.unit);
    final left = max - line.quantity; // more of this unit the shelf still allows
    final edit = _cart.canEdit;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ProductThumb(
          url: p.photoUrl,
          size: 46,
          radius: 13,
          fallback: Container(
            color: const Color(0xFFEFF4F2),
            child: const Icon(Icons.medication_outlined, color: Color(0xFF0E3B31), size: 22),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, height: 1.25)),
              ),
              const SizedBox(width: 6),
              // The × : the whole line out, whatever the quantity.
              Semantics(
                button: true,
                label: tr('Ondoa'),
                child: GestureDetector(
                  onTap: edit ? () => _removeLine(line) : null,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(color: dangerSoft, shape: BoxShape.circle),
                    child: const Icon(Icons.close_rounded, size: 16, color: dangerRed),
                  ),
                ),
              ),
            ]),
            if (p.units.length > 1) ...[
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final u in p.units)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _unitChip(line, u),
                    ),
                ]),
              ),
            ],
            if (left <= 2)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  left <= 0
                      ? tr('Ndizo zote zilizopo')
                      : tr('zimebaki :n tu', {'n': '${unitLabel(line.unit.name, left)} $left'}),
                  style: const TextStyle(fontSize: 11.5, color: warnAmber, fontWeight: FontWeight.w700),
                ),
              ),
            const SizedBox(height: 8),
            Row(children: [
              _stepper(line, max),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${unitLabel(line.unit.name, line.quantity)} ${line.quantity} × ${groupDigits(line.unit.price)}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: mutedText)),
              ),
              const SizedBox(width: 6),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                child: Text(groupDigits(line.lineTotal),
                    key: ValueKey(line.lineTotal), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              ),
            ]),
            // v0.57 how to take it, and the prescription
            MedicineRow(key: ValueKey('med-${p.id}'), cart: _cart, line: line, api: widget.api),
          ]),
        ),
      ]),
    );
  }

  Widget _unitChip(CartLine line, ProductUnit u) {
    final on = line.unit.sameAs(u);
    final fits = Cart.maxOf(line.product, u) > 0;
    return GestureDetector(
      onTap: !_cart.canEdit || on
          ? null
          : () {
              HapticFeedback.selectionClick();
              if (!_cart.setUnit(line.product.id, u)) {
                _showMessage(tr('Hisa haitoshi kwa :u moja.', {'u': unitLabel(u.name)}));
              }
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: on ? brandGreen : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: on ? brandGreen : const Color(0xFFDCE5E1)),
        ),
        child: Text('${unitLabel(u.name)} ${groupDigits(u.price)}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: on ? FontWeight.w800 : FontWeight.w600,
              color: on ? Colors.white : (fits ? mutedText : const Color(0xFFB8C4C0)),
              decoration: fits || on ? null : TextDecoration.lineThrough,
            )),
      ),
    );
  }

  /// − n + in one pill; tap n to type an exact amount (e.g. 21 for a 7-day course).
  Widget _stepper(CartLine line, int max) {
    final edit = _cart.canEdit;
    Widget btn(IconData icon, VoidCallback? onTap) => InkResponse(
          onTap: onTap,
          radius: 20,
          child: SizedBox(
            width: 34,
            height: 32,
            child: Icon(icon, size: 18, color: onTap == null ? const Color(0xFFB8C4C0) : const Color(0xFF0E3B31)),
          ),
        );
    return Container(
      height: 32,
      decoration: BoxDecoration(color: const Color(0xFFEFF4F2), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        btn(Icons.remove_rounded, !edit
            ? null
            : () {
                HapticFeedback.selectionClick();
                if (line.quantity <= 1) {
                  _removeLine(line);
                } else {
                  _cart.setQuantity(line.product.id, line.quantity - 1);
                }
              }),
        GestureDetector(
          onTap: edit ? () => _typeQuantity(line) : null,
          child: Container(
            constraints: const BoxConstraints(minWidth: 26),
            alignment: Alignment.center,
            child: Text('${line.quantity}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
        ),
        btn(Icons.add_rounded, !edit || line.quantity >= max
            ? null
            : () {
                HapticFeedback.selectionClick();
                if (!_cart.setQuantity(line.product.id, line.quantity + 1)) {
                  _showMessage(tr('Hisa haitoshi: :name (zilizopo :a).', {'name': line.product.name, 'a': describeStock(line.product.onHand, line.product.units)}));
                }
              }),
      ]),
    );
  }

  Widget _buildPayPanel({required double maxHeight}) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(blurRadius: 12, color: Color(0x22000000))],
      ),
      child: SafeArea(
        top: false,
        // With the keyboard up (typing the M-Pesa part) the panel may not fit: let it scroll.
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // v0.58.2 one slim line: Jumla, and the total (a discount shows under it).
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                const T('Jumla', style: TextStyle(color: mutedText, fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    if (_cart.discount > 0)
                      Text(tr('punguzo :a', {'a': formatTsh(_cart.discount)}), style: const TextStyle(fontSize: 11.5, color: mutedText)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(formatTsh(_cart.total), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                    ),
                  ]),
                ),
              ]),
              const SizedBox(height: 8),
              if (_cart.isSplit) _buildSplit() else ...[
                // v0.58.2 the shop's three most used ways in one row; everything else under Zaidi.
                _payRow(),
                if (payNumberOf(_cart.paymentMethod) case final n?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                    child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12.5, color: mutedText), children: [
                      TextSpan(text: tr('Mteja alipe namba')),
                      const TextSpan(text: ' '),
                      TextSpan(text: n, style: const TextStyle(fontWeight: FontWeight.w800, color: inkColor)),
                    ])),
                  ),
              ],
              if (_cart.usesInsurance) Padding(padding: const EdgeInsets.only(top: 8), child: _buildInsurance()),
              if (_cart.creditDue > 0) _buildCustomer() else if (_cart.customer != null) _buildOptionalCustomer(),
              // Rare actions: small links on one line.
              Wrap(spacing: 4, children: [
                TextButton.icon(
                  onPressed: _cart.canEdit ? _editDiscount : null,
                  style: TextButton.styleFrom(minimumSize: const Size(48, 44), visualDensity: VisualDensity.compact),
                  icon: const Icon(Icons.local_offer_outlined, size: 17),
                  label: Text(_cart.discount > 0 ? tr('Punguzo :a', {'a': formatTsh(_cart.discount)}) : tr('Punguzo')),
                ),
                if (_cart.customer == null && _cart.creditDue == 0) _addCustomerLink(),
              ]),
              // v0.57 a prescription medicine waits for its prescription (or the reason it goes without)
              if (_cart.rxProblem case final l? when !_cart.uncertain)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l.product.rxClass == 'controlled'
                        ? tr(':name: andika daktari na namba ya cheti.', {'name': l.product.name})
                        : tr(':name: andika cheti, au sababu ya kuuza bila cheti.', {'name': l.product.name}),
                    style: const TextStyle(color: warnAmber, fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                height: 56,
                child: FilledButton(
                  // A split that doesn't add up can't be sent (the server would refuse it anyway).
                  onPressed: _submitting || ((_cart.splitProblem != null || _cart.rxProblem != null) && !_cart.uncertain) ? null : _completeSale,
                  child: _submitting
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(
                          _cart.uncertain ? tr('Tuma tena · :a', {'a': formatTsh(_cart.total)}) : tr('Kamilisha mauzo · :a', {'a': formatTsh(_cart.total)}),
                          style: const TextStyle(fontSize: 17),
                        ),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  /// No credit: a customer is optional, and goes on the sale only if they agree
  /// (their history, and a reminder before the medicine runs out).
  bool get _insuranceComplete => kInsuranceRequired.every((f) => (_cart.insurance[f] ?? '').isNotEmpty);

  int get _insuranceAmount => _cart.payments.where((p) => p.method == 'insurance').fold<int>(0, (a, p) => a + p.amount);

  /// Returns the details (empty = "later"), or null when closed.
  Future<Map<String, String>?> _editInsurance({bool skip = false}) async {
    final d = await askInsuranceDetails(context,
        initial: _cart.insurance, amount: _insuranceAmount, skipLabel: skip ? tr('Ruka: nitajaza baadaye (Madai ya bima)') : null);
    if (d != null) _cart.setInsurance(d);
    if (mounted) setState(() {});
    return d;
  }

  /// Bima on this sale: who pays and the card, or a nudge to fill it.
  Widget _buildInsurance() {
    final i = _cart.insurance;
    final done = _insuranceComplete;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: done ? const Color(0xFFE7F6EF) : const Color(0xFFFFF4DC),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _cart.canEdit ? () => _editInsurance() : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(children: [
              Icon(done ? Icons.verified_outlined : Icons.health_and_safety_outlined, color: done ? brandGreen : warnAmber),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  done
                      ? [i['insurer'], i['member_number'], i['patient_name']].join(' · ')
                      : tr('Jaza taarifa za bima: kampuni, namba ya kadi, mgonjwa'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700, color: done ? const Color(0xFF0E5A44) : const Color(0xFF7A5300)),
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionalCustomer() {
    final c = _cart.customer;
    final agreed = customerAgreed(c);
    Future<void> ask() async {
      final cur = _cart.customer;
      if (cur == null) return;
      final yes = await askCustomerConsent(context, api: widget.api, customer: cur);
      if (yes != null && _cart.customer?['id'] == cur['id']) _cart.setCustomer({...cur, ...yes});
    }

    if (c == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _cart.canEdit
              ? () async {
                  final picked = await pickCustomer(context, api: widget.api, canApprove: widget.canApproveCredit, forCredit: false);
                  if (picked == null) return;
                  _cart.setCustomer(picked);
                  if (!customerAgreed(picked) && mounted) await ask();
                }
              : null,
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          label: const T('Weka mteja (si lazima)'),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFDDE5E0)), borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(agreed ? Icons.verified_user_outlined : Icons.person_outline, color: agreed ? brandGreen : null),
        title: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(agreed ? tr('Amekubali: mauzo haya yataingia kwenye historia yake.') : tr('Hajakubali: mauzo haya hayatahifadhiwa kwa jina lake.')),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!agreed) TextButton(onPressed: _cart.canEdit ? ask : null, child: const T('Amekubali?')),
          IconButton(onPressed: _cart.canEdit ? () => _cart.setCustomer(null) : null, icon: const Icon(Icons.close), tooltip: tr('Ondoa')),
        ]),
      ),
    );
  }

  /// Deni: who takes it. Tap to choose (or add) a customer.
  Widget _buildCustomer() {
    final c = _cart.customer;
    final problem = _cart.splitProblem;
    final msg = switch (problem) {
      SplitProblem.needCustomer => tr('Chagua mteja anayechukua kwa deni.'),
      SplitProblem.customerNotApproved => tr(':name bado hajaidhinishwa kukopa.', {'name': c?['name'] ?? ''}),
      SplitProblem.overCreditLimit => tr(':name anaweza kuchukua deni la hadi :a tu.', {'name': c?['name'] ?? '', 'a': formatTsh((c?['available'] as num?)?.toInt() ?? 0)}),
      _ => null,
    };
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFDDE5E0)), borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: const Icon(Icons.person_outline),
        title: Text(c == null ? tr('Deni la nani?') : '${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: msg != null
            ? Text(msg, style: const TextStyle(color: dangerRed))
            : Text('${tr('Deni')}: ${formatTsh(_cart.creditDue)}${c != null ? ' · ${customerLine(c)}' : ''}'),
        trailing: Text(c == null ? tr('Chagua') : tr('Badilisha'), style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w700)),
        onTap: _cart.canEdit
            ? () async {
                final picked = await pickCustomer(context, api: widget.api, canApprove: widget.canApproveCredit);
                if (picked != null) _cart.setCustomer(picked);
              }
            : null,
      ),
    );
  }

  /// Paid in parts: type every part except the last, which is "the rest".
  Widget _buildSplit() {
    final parts = _cart.split!;
    final sent = _cart.payments;
    final problem = _cart.splitProblem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: T('Malipo kwa njia zaidi ya moja', style: TextStyle(fontWeight: FontWeight.w700))),
          TextButton(onPressed: _cart.canEdit ? _cart.endSplit : null, child: const T('Njia moja')),
        ]),
        for (var i = 0; i < parts.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('method-$i-${parts.length}'),
                  initialValue: parts[i].method,
                  isDense: true,
                  decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                  items: [for (final m in _cart.allowedMethods) DropdownMenuItem(value: m, child: Text(paymentLabels[m] ?? m))],
                  onChanged: _cart.canEdit ? (m) => _cart.setSplitMethod(i, m!) : null,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 130,
                child: i < parts.length - 1
                    ? TextFormField(
                        key: ValueKey('amount-$i-${parts.length}'),
                        initialValue: parts[i].amount > 0 ? '${parts[i].amount}' : '',
                        enabled: _cart.canEdit,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [MoneyInput()],
                        textAlign: TextAlign.right,
                        decoration: InputDecoration(border: const OutlineInputBorder(), isDense: true, hintText: tr('kiasi')),
                        onChanged: (v) => _cart.setSplitAmount(i, moneyValue(v) ?? 0),
                      )
                    // The last row: worked out, never typed.
                    : Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(formatTsh(sent.last.amount), style: TextStyle(fontWeight: FontWeight.w700, color: sent.last.amount > 0 ? null : dangerRed)),
                        T('kinachobaki', style: const TextStyle(fontSize: 11, color: mutedText)),
                      ]),
              ),
              if (parts.length > 2)
                IconButton(
                  tooltip: tr('Ondoa'),
                  onPressed: _cart.canEdit ? () => _cart.removeSplitPart(i) : null,
                  icon: const Icon(Icons.close, size: 18),
                ),
            ]),
          ),
        Row(children: [
          if (parts.length < _cart.maxParts)
            TextButton(onPressed: _cart.canEdit ? _cart.addSplitPart : null, child: const T('+ njia nyingine')),
          const Spacer(),
          if (problem != null)
            Flexible(
              child: Text(
                switch (problem) {
                  SplitProblem.missingAmount => tr('Weka kiasi kwa kila njia.'),
                  SplitProblem.overTotal => tr('Kiasi kimezidi jumla.'),
                  SplitProblem.sameMethodTwice => tr('Njia moja imerudiwa.'),
                  // Shown by the customer box below instead.
                  SplitProblem.needCustomer || SplitProblem.customerNotApproved || SplitProblem.overCreditLimit => '',
                },
                textAlign: TextAlign.right,
                style: const TextStyle(color: dangerRed, fontSize: 12),
              ),
            ),
        ]),
      ],
    );
  }
}
