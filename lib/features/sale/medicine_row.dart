import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dose_calc.dart';
import '../../core/dialogs.dart';
import '../../core/form_style.dart';
import '../../core/i18n.dart';
import '../../core/smooth.dart';
import '../dose/dose_sheet.dart';
import 'cart.dart';
import 'dose.dart';

/// v0.57.1 Directions this phone's staff typed themselves ("paka mara 2"),
/// offered back as one-tap chips on every medicine. Newest first, at most 8;
/// hold a chip that isn't on to take it off the list.
class DoseNotes {
  static const _store = FlutterSecureStorage();
  static const _key = 'dose.notes';
  static const _max = 8;

  static final List<String> recent = [];

  /// Bumped on every change, so every open medicine row redraws its chips.
  static final ValueNotifier<int> changed = ValueNotifier(0);
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _store.read(key: _key);
      if (raw == null) return;
      recent
        ..clear()
        ..addAll((jsonDecode(raw) as List).whereType<String>());
      changed.value++;
    } catch (_) {
      // Storage refused: the list lives until the app closes.
    }
  }

  static void remember(String n) {
    recent.removeWhere((r) => Dose.sameNote(r, n));
    recent.insert(0, n);
    if (recent.length > _max) recent.removeRange(_max, recent.length);
    _save();
  }

  /// Puts [n] back at [at] (Rudisha after a forget).
  static void restore(String n, int at) {
    if (recent.any((r) => Dose.sameNote(r, n))) return;
    recent.insert(at.clamp(0, recent.length), n);
    _save();
  }

  /// Returns where it was, for Rudisha (-1 if it wasn't there).
  static int forget(String n) {
    final i = recent.indexWhere((r) => Dose.sameNote(r, n));
    if (i >= 0) {
      recent.removeAt(i);
      _save();
    }
    return i;
  }

  static Future<void> _save() async {
    changed.value++;
    try {
      await _store.write(key: _key, value: jsonEncode(recent));
    } catch (_) {}
  }
}

/// v0.57 Under a medicine in the basket: how to take it, and, for a
/// prescription medicine, the prescription (or why it went without one).
///
/// Smooth on purpose:
///  * the shop's usual dose is already chosen, shown folded on one line
///    ("1×3 · siku 5 · baada ya kula  Badilisha"), so most sales
///    need no tap at all;
///  * open, it's chips: 1×1 1×2 1×3 2×2 …, days, before/after food, and
///    directions (v0.57.1: several at once, each on / off by a tap);
///  * a prescription is one tap to photograph, or a short form, or a reason
///    chip; Kamilisha waits only for that, never for the dose.
class MedicineRow extends StatefulWidget {
  const MedicineRow({super.key, required this.cart, required this.line, this.api});

  final Cart cart;
  final CartLine line;

  /// v0.66 for "Kokotoa kwa uzito" (a customer's last weight); the calculator itself works offline.
  final ApiClient? api;

  @override
  State<MedicineRow> createState() => _MedicineRowState();
}

class _MedicineRowState extends State<MedicineRow> {
  Cart get cart => widget.cart;

  @override
  void initState() {
    super.initState();
    DoseNotes.load();
    TillDirections.load();
  }

  void _set(LineMed m, Dose? d) {
    HapticFeedback.selectionClick();
    m.dose = d;
    m.auto = false;
    cart.medChanged();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.line.product;
    final m = cart.medOf(p);
    if (m == null) return const SizedBox.shrink();
    final edit = cart.canEdit;
    final d = m.dose ?? const Dose();
    // v0.57.3 One medicine open at a time (Cart.openMed); the rest are one line each.
    final dirs = TillDirections.on.value;
    final open = dirs && edit && cart.openMed == p.id;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (dirs)
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            // v0.59.15: like the web till, a tap on empty space inside the open
            // directions folds them (Sawa). Chips, fields and buttons keep their own
            // taps: the innermost tap wins, so only the gaps reach this one.
            child: open
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      cart.openDirections(null);
                    },
                    child: _chips(m, d, edit),
                  )
                : _summary(m, d, edit),
          ),
        // Never hidden, not even with Maelekezo off.
        if (p.needsRx) _rxBox(m, edit),
      ]),
    );
  }

  /// One line: what will be printed, and Badilisha. Nothing chosen yet: "+ Jinsi ya kutumia".
  Widget _summary(LineMed m, Dose d, bool edit) {
    final openIt = edit ? () => cart.openDirections(widget.line.product.id) : null;
    if (d.isEmpty) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: openIt,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(children: [
            const Icon(Icons.add_circle_outline_rounded, size: 16, color: brandGreen),
            const SizedBox(width: 6),
            T('Jinsi ya kutumia', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: brandGreen)),
          ]),
        ),
      );
    }
    return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: openIt,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
          decoration: BoxDecoration(color: const Color(0xFFF2F7F5), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const Icon(Icons.schedule_rounded, size: 16, color: primaryStrong),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                doseSummary(d),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: primaryStrong),
              ),
            ),
            if (m.auto) Padding(padding: const EdgeInsets.only(left: 4), child: T('kawaida', style: const TextStyle(fontSize: 11, color: mutedText))),
            if (edit) Padding(padding: const EdgeInsets.only(left: 6), child: T('Badilisha', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: brandGreen))),
          ]),
        ),
      );
  }

  Widget _chip(String label, bool on, VoidCallback? onTap, {VoidCallback? onLongPress}) => GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: on ? primarySoft : Colors.white,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? primaryStrong : const Color(0xFFDCE5E1)),
          ),
          child: Text(label, style: TextStyle(fontSize: 12, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? primaryStrong : mutedText)),
        ),
      );

  Widget _chips(LineMed m, Dose d, bool edit) {
    // v0.57.6 chips and unit by how this medicine is counted (ml, matone, paka, its own unit)
    final kind = Dose.kinds[widget.line.product.doseKind] ?? Dose.kinds['unit']!;
    void tapDose(String a, int t) {
      final same = (d.amount ?? '') == a && d.times == t;
      // v0.66 chosen by hand: no longer the dose worked out from a weight
      _set(m, same ? d.copy(amount: null, times: null, kg: null) : d.copy(amount: a.isEmpty ? null : a, times: t, unit: kind.unit, kg: null));
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: const Color(0xFFF7FAF9), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          // v0.57.1 not "Matumizi": that key is "Expenses" in English.
          Expanded(child: T('Jinsi ya kutumia', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: mutedText))),
          // v0.57.3 the same directions onto other medicines in the basket
          if (!d.isEmpty && _others().isNotEmpty)
            GestureDetector(
              onTap: edit ? () => _copy(m) : null,
              child: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: T('Nakili kwa nyingine…', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: brandGreen)),
              ),
            ),
          GestureDetector(
            onTap: () => cart.openDirections(null),
            child: T('Sawa', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: brandGreen)),
          ),
        ]),
        if (_calcRule != null && widget.api != null) _calcCard(m, d, edit),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (a, t) in kind.chips) _chip(Dose.amountLabel(a, t, kind.unit, tr), (d.amount ?? '') == a && d.times == t, edit ? () => tapDose(a, t) : null),
          if (kind.unit != 'paka' && kind.chips.isNotEmpty)
            _chip(tr('inapohitajika'), d.times == 0, edit ? () => tapDose(kind.unit == 'ml' ? '5' : '1', 0) : null),
        ]),
        const SizedBox(height: 6),
        // v0.57.1 a Wrap, not a sideways scroll: 14 and 30 were off the edge
        // and nobody knew to swipe. "Siku…" takes any other number.
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final n in Dose.dayChoices) _chip(tr('siku :n', {'n': n}), d.days == n, edit ? () => _set(m, d.copy(days: d.days == n ? null : n)) : null),
          () {
            final other = d.days != null && !Dose.dayChoices.contains(d.days);
            return _chip(other ? tr('siku :n', {'n': d.days}) : tr('Siku…'), other, edit ? () => _askDays(m) : null);
          }(),
        ]),
        const SizedBox(height: 6),
        if (kind.food) Wrap(spacing: 6, runSpacing: 6, children: [
          _chip(tr('kabla ya kula'), d.food == 'before', edit ? () => _set(m, d.copy(food: d.food == 'before' ? null : 'before')) : null),
          _chip(tr('baada ya kula'), d.food == 'after', edit ? () => _set(m, d.copy(food: d.food == 'after' ? null : 'after')) : null),
        ]),
        const SizedBox(height: 6),
        _notes(m, d, edit),
      ]),
    );
  }

  // ------------------------------------------------------------ v0.66 dose by weight

  /// The approved rule for this product, when its strength is known (else no card at all).
  DoseRule? get _calcRule {
    final c = widget.line.product.doseCalc;
    return c == null ? null : DoseRules.rules.value['${c['drug']}'];
  }

  Future<void> _calc(LineMed m, Dose d) async {
    final dose = await showDoseSheet(context, api: widget.api!, product: widget.line.product, current: d, customer: cart.customer);
    if (dose == null || !mounted) return;
    _set(m, dose);
    _say(tr('Dozi imewekwa: :a', {'a': dose.text(widget.line.product.baseUnit)}));
  }

  Widget _calcCard(LineMed m, Dose d, bool edit) {
    final onTap = edit ? () => _calc(m, d) : null;
    if (d.kg != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Pressable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(color: primarySoft, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              const Text('⚖️', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 8),
              Expanded(child: Text(tr(':kg kg · kwa uzito', {'kg': doseAmountText(d.kg!, true)}), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: primaryStrong))),
              T('Badili', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: brandGreen)),
            ]),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Pressable(
        onTap: onTap,
        haptic: true,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: brandGreen, width: 1.5)),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: primarySoft, borderRadius: BorderRadius.circular(10)),
              child: const Text('⚖️', style: TextStyle(fontSize: 16)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Ni ya mtoto? Kokotoa kwa uzito'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                Text(tr('Andika kilo, dozi inajaa yenyewe'), style: const TextStyle(fontSize: 12, color: mutedText)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: brandGreen),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ copy

  /// The other medicines in the basket.
  List<CartLine> _others() => [
        for (final l in cart.lines)
          if (l.product.id != widget.line.product.id && isMedicine(l.product)) l,
      ];

  Future<void> _copy(LineMed m) async {
    final src = m.dose;
    if (src == null || src.isEmpty) return;
    final others = _others();
    final r = await showModalBottomSheet<(Set<int>, bool)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _CopySheet(
        from: widget.line.product.name,
        dose: src,
        lines: [
          for (final l in others) (id: l.product.id, name: l.product.name, unit: l.product.baseUnit, dose: cart.medOf(l.product)?.dose),
        ],
      ),
    );
    if (r == null || !mounted) return;
    final n = cart.copyDose(widget.line.product.id, r.$1, whole: r.$2);
    _say(n == r.$1.length
        ? tr('Imenakiliwa kwa dawa :n.', {'n': n})
        : tr('Imenakiliwa kwa dawa :n. Nyingine :m zina maelezo mengi mno kwa lebo.', {'n': n, 'm': r.$1.length - n}));
  }

  // ------------------------------------------------------------ days

  Future<void> _askDays(LineMed m) async {
    final cur = m.dose ?? const Dose();
    final t = await askText(
      context,
      title: tr('Siku ngapi?'),
      message: tr('Siku 1 hadi :max. Dawa ya kudumu (ya miezi): usichague siku. Ukumbusho wa kurudia dawa utahesabu kutoka idadi aliyonunua.', {'max': Dose.maxDays}),
      label: tr('Siku'),
      digitsOnly: true,
      initial: cur.days?.toString() ?? '',
      clearLabel: cur.days != null ? tr('Ondoa siku') : null,
    );
    if (t == null || !mounted) return;
    final now = m.dose ?? const Dose();
    final n = int.tryParse(t.trim());
    if (n == null || n <= 0) {
      _set(m, now.copy(days: null));
      return;
    }
    if (n > Dose.maxDays) {
      _say(tr('Siku :max ndizo nyingi zaidi. Dawa ya kudumu: usichague siku.', {'max': Dose.maxDays}));
      return;
    }
    _set(m, now.copy(days: n));
  }

  // ------------------------------------------------------------ directions

  /// A common direction shows in the staff's language; one they typed, as typed.
  String _noteLabel(String n) => Dose.commonNotes.contains(n) ? tr(n) : n;

  /// v0.57.1 Every direction is its own chip: the common ones, then this phone's
  /// own, then any the shop's usual dose brought. Tap = on / off, as many as
  /// needed. The order never changes on a tap, so the next tap lands where the
  /// eye expects.
  Widget _notes(LineMed m, Dose d, bool edit) => ValueListenableBuilder<int>(
        valueListenable: DoseNotes.changed,
        builder: (context, _, _) {
          final chosen = d.notes;
          bool isOn(String n) => chosen.any((c) => Dose.sameNote(c, n));
          final offered = <String>[];
          void offer(String n) {
            if (!offered.any((o) => Dose.sameNote(o, n))) offered.add(n);
          }

          Dose.commonNotes.forEach(offer);
          DoseNotes.recent.forEach(offer);
          chosen.forEach(offer);

          return Wrap(spacing: 6, runSpacing: 6, children: [
            for (final n in offered)
              _chip(
                _noteLabel(n),
                isOn(n),
                edit ? () => _toggleNote(m, n) : null,
                // Hold one of the phone's own (not on) to take it off the list.
                onLongPress: edit && !isOn(n) && DoseNotes.recent.any((r) => Dose.sameNote(r, n)) ? () => _forgetNote(n) : null,
              ),
            _chip(tr('+ maelezo'), false, edit ? () => _addNote(m) : null),
          ]);
        },
      );

  void _toggleNote(LineMed m, String n) {
    final d = m.dose ?? const Dose();
    final list = d.notes;
    final i = list.indexWhere((c) => Dose.sameNote(c, n));
    if (i >= 0) {
      list.removeAt(i);
    } else {
      list.add(n);
    }
    final next = d.withNotes(list);
    if ((next.note ?? '').length > Dose.maxNoteLength) {
      _tooLong();
      return;
    }
    _set(m, next);
  }

  Future<void> _addNote(LineMed m) async {
    final t = await askText(
      context,
      title: tr('Ongeza maelezo'),
      message: tr('Yanachapishwa kwenye risiti, SMS na lebo kama ulivyoandika: andika kwa Kiswahili ili mgonjwa aelewe. Koma (,) inatenganisha maelezo mawili.'),
      label: tr('Maelezo'),
      hint: tr('mfano paka mara 2, au usiendeshe gari'),
    );
    if (t == null || !mounted) return;
    var d = m.dose ?? const Dose();
    final list = d.notes;
    // "paka mara 2, usiku" is two directions: two chips, each on/off by itself.
    for (final raw in t.split(',')) {
      final text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (text.isEmpty) continue;
      // Typed "after food": that's the food chip, not a second "after food".
      final food = Dose.foodOf(text);
      if (food != null) {
        d = d.copy(food: food);
        continue;
      }
      // A common direction typed in either language is that chip.
      var n = text;
      for (final c in Dose.commonNotes) {
        if (Dose.sameNote(c, text) || Dose.sameNote(tr(c), text)) n = c;
      }
      if (!Dose.commonNotes.contains(n)) DoseNotes.remember(n);
      if (!list.any((c) => Dose.sameNote(c, n))) list.add(n);
    }
    final next = d.withNotes(list);
    if ((next.note ?? '').length > Dose.maxNoteLength) {
      _tooLong();
      return;
    }
    _set(m, next);
  }

  void _forgetNote(String n) {
    HapticFeedback.mediumImpact();
    final at = DoseNotes.forget(n);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null || at < 0) return;
    showUndoSnack(
      messenger,
      SnackBar(
        content: Text(tr('":n" imeondolewa kwenye orodha', {'n': n})),
        action: SnackBarAction(label: tr('Rudisha'), onPressed: () => DoseNotes.restore(n, at)),
      ),
    );
  }

  void _tooLong() => _say(tr('Maelezo ni mengi mno kwa lebo. Ondoa moja kwanza.'));

  void _say(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ------------------------------------------------------------ prescription

  Widget _rxBox(LineMed m, bool edit) {
    final p = widget.line.product;
    final ctl = p.rxClass == 'controlled';
    final ok = m.rxOk(p.rxClass);
    final reason = (m.rx['reason'] ?? '').trim();
    final (bg, edge, fg) = ok
        ? (primarySoft, primaryStrong, primaryStrong)
        : ctl
            ? (dangerSoft, const Color(0xFFE7A99C), dangerRed)
            : (warnSoft, const Color(0xFFF0D49A), warnAmber);

    String? said;
    if (m.hasPrescription) {
      said = [
        m.rx['prescriber'],
        m.rx['facility'],
        m.rx['number'],
        if (m.photo != null) tr('picha'),
      ].where((x) => (x ?? '').trim().isNotEmpty).join(' · ');
    } else if (reason.isNotEmpty) {
      said = tr('Bila cheti: :r', {'r': reason});
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: edge)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(ok ? Icons.verified_outlined : Icons.description_outlined, size: 17, color: fg),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              ctl ? tr('Dawa inayodhibitiwa: cheti ni lazima') : tr('Inahitaji cheti cha daktari'),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: fg),
            ),
          ),
        ]),
        if (said != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 23),
            child: Text(said, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: fg)),
          ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _rxButton(Icons.photo_camera_outlined, m.photo == null ? tr('Piga picha') : tr('Picha ✓'), edit ? () => _photo(m) : null),
          _rxButton(Icons.edit_note_rounded, tr('Andika cheti'), edit ? () => _write(m) : null),
          if (!ctl) _rxButton(Icons.do_not_disturb_on_outlined, tr('Bila cheti'), edit ? () => _without(m) : null),
        ]),
      ]),
    );
  }

  Widget _rxButton(IconData icon, String label, VoidCallback? onTap) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: const Color(0xFF0E3B31)),
              const SizedBox(width: 5),
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0E3B31))),
            ]),
          ),
        ),
      );

  Future<void> _photo(LineMed m) async {
    // Small enough to send on a slow line, sharp enough to read the doctor's writing.
    final file = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    m.photo = bytes;
    m.photoName = file.name.contains('.') ? file.name : '${file.name}.jpg';
    cart.medChanged();
  }

  Future<void> _write(LineMed m) async {
    final r = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _RxForm(initial: m.rx, controlled: widget.line.product.rxClass == 'controlled'),
    );
    if (r == null) return;
    m.rx
      ..['prescriber'] = r['prescriber'] ?? ''
      ..['facility'] = r['facility'] ?? ''
      ..['number'] = r['number'] ?? '';
    if (m.hasPrescription) m.rx['reason'] = '';
    cart.medChanged();
  }

  Future<void> _without(LineMed m) async {
    final reasons = [tr('Anarudia dawa yake ya kawaida'), tr('Dharura'), tr('Daktari amethibitisha kwa simu')];
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _ReasonSheet(reasons: reasons, initial: m.rx['reason'] ?? ''),
    );
    if (r == null) return;
    m.rx['reason'] = r;
    cart.medChanged();
  }
}

/// Daktari, kituo, namba ya cheti. Owns its controllers (no "used after dispose").
class _RxForm extends StatefulWidget {
  const _RxForm({required this.initial, required this.controlled});

  final Map<String, String> initial;
  final bool controlled;

  @override
  State<_RxForm> createState() => _RxFormState();
}

class _RxFormState extends State<_RxForm> {
  late final _doc = TextEditingController(text: widget.initial['prescriber']);
  late final _fac = TextEditingController(text: widget.initial['facility']);
  late final _num = TextEditingController(text: widget.initial['number']);
  String? _error;

  @override
  void dispose() {
    _doc.dispose();
    _fac.dispose();
    _num.dispose();
    super.dispose();
  }

  void _save() {
    if (widget.controlled && (_doc.text.trim().isEmpty || _num.text.trim().isEmpty)) {
      setState(() => _error = tr('Dawa inayodhibitiwa: jina la daktari na namba ya cheti ni lazima.'));
      return;
    }
    if (_doc.text.trim().isEmpty && _num.text.trim().isEmpty) {
      setState(() => _error = tr('Andika angalau jina la daktari au namba ya cheti.'));
      return;
    }
    Navigator.pop(context, {'prescriber': _doc.text.trim(), 'facility': _fac.text.trim(), 'number': _num.text.trim()});
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            T('Cheti cha daktari', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            formLabel(tr('Daktari')),
            TextField(controller: _doc, textCapitalization: TextCapitalization.words, maxLength: 120, decoration: formBox(tr('mfano Dr. Mushi'), counter: '')),
            formLabel(tr('Kituo (hospitali / kliniki)')),
            TextField(controller: _fac, textCapitalization: TextCapitalization.words, maxLength: 120, decoration: formBox(tr('mfano Mwananyamala'), counter: '')),
            formLabel(tr('Namba ya cheti')),
            TextField(controller: _num, maxLength: 60, decoration: formBox('RX-0412', counter: ''), onSubmitted: (_) => _save()),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: dangerRed, fontSize: 12.5))),
            const SizedBox(height: 14),
            FilledButton(onPressed: _save, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), child: const T('Hifadhi')),
          ]),
        ),
      );
}

/// Why it went without a prescription: a chip, or a few words.
class _ReasonSheet extends StatefulWidget {
  const _ReasonSheet({required this.reasons, required this.initial});

  final List<String> reasons;
  final String initial;

  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  late final _other = TextEditingController(text: widget.reasons.contains(widget.initial) ? '' : widget.initial);

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            T('Kuuza bila cheti', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            T('Mmiliki ataona sababu hii kwenye Mauzo.', style: const TextStyle(fontSize: 12.5, color: mutedText)),
            const SizedBox(height: 12),
            for (final r in widget.reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context, r),
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: r == widget.initial ? primarySoft : null,
                  ),
                  child: Text(r),
                ),
              ),
            formLabel(tr('Sababu nyingine')),
            TextField(
              controller: _other,
              maxLength: 255,
              decoration: formBox(tr('andika kwa ufupi'), counter: ''),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) Navigator.pop(context, v.trim());
              },
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                if (_other.text.trim().isNotEmpty) Navigator.pop(context, _other.text.trim());
              },
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: const T('Hifadhi'),
            ),
          ]),
        ),
      );
}

/// "1×3 · siku 5 · baada ya kula · usinywe pombe", in the staff's language.
String doseSummary(Dose d) => [
      if (d.kg != null) '⚖ ${doseAmountText(d.kg!, true)} kg',
      if (d.hasAmount) Dose.amountLabel(d.amount ?? '', d.times!, d.unit, tr),
      if (d.days != null) tr('siku :n', {'n': d.days}),
      if (d.food != null) (d.food == 'before' ? tr('kabla ya kula') : tr('baada ya kula')),
      for (final n in d.notes) Dose.commonNotes.contains(n) ? tr(n) : n,
    ].whereType<String>().join(' · ');

/// v0.57.3 "Nakili kwa nyingine": which medicines, and the whole dose or the
/// directions only. Medicines that already have their own dose start unticked,
/// so by default only the empty ones are filled. Returns (ids, whole).
class _CopySheet extends StatefulWidget {
  const _CopySheet({required this.from, required this.dose, required this.lines});

  final String from;
  final Dose dose;
  final List<({int id, String name, String unit, Dose? dose})> lines;

  @override
  State<_CopySheet> createState() => _CopySheetState();
}

class _CopySheetState extends State<_CopySheet> {
  late final Set<int> _ticked = {
    for (final l in widget.lines)
      if (l.dose == null || l.dose!.isEmpty) l.id,
  };
  bool _whole = true;

  @override
  Widget build(BuildContext context) {
    final general = widget.dose.food != null || widget.dose.notes.isNotEmpty;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            T('Nakili maelekezo', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(tr('Ya :name: :d', {'name': widget.from, 'd': doseSummary(widget.dose)}),
                maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: mutedText)),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: T('Dozi yote')),
                ButtonSegment(value: false, label: T('Maelekezo tu'), enabled: general),
              ],
              selected: {_whole || !general},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _whole = v.first),
            ),
            const SizedBox(height: 6),
            Text(
              _whole || !general
                  ? tr('Kiasi, mara kwa siku, siku, chakula na maelekezo: vilevile kwa dawa ulizochagua.')
                  : tr('Chakula na maelekezo tu; kila dawa inabaki na kiasi chake.'),
              style: const TextStyle(fontSize: 12, color: mutedText),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final l in widget.lines)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _ticked.contains(l.id),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _ticked.add(l.id);
                      } else {
                        _ticked.remove(l.id);
                      }
                    }),
                    title: Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      l.dose == null || l.dose!.isEmpty ? tr('hakuna bado · :u', {'u': l.unit}) : tr('ina yake: :d', {'d': doseSummary(l.dose!)}),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: l.dose == null || l.dose!.isEmpty ? mutedText : warnAmber),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _ticked.isEmpty ? null : () => Navigator.pop(context, (_ticked, _whole || !general)),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: Text(tr('Nakili kwa dawa :n', {'n': _ticked.length})),
            ),
          ]),
        ),
      ),
    );
  }
}
