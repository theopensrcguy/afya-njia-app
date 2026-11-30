import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/form_style.dart';
import '../../core/i18n.dart';
import '../../core/smooth.dart';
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
  const MedicineRow({super.key, required this.cart, required this.line});

  final Cart cart;
  final CartLine line;

  @override
  State<MedicineRow> createState() => _MedicineRowState();
}

class _MedicineRowState extends State<MedicineRow> {
  bool _open = false;

  Cart get cart => widget.cart;

  @override
  void initState() {
    super.initState();
    DoseNotes.load();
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
    final folded = !_open && d.hasAmount;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: folded ? _summary(m, d, edit) : _chips(m, d, edit),
        ),
        if (p.needsRx) _rxBox(m, edit),
      ]),
    );
  }

  /// One line: what will be printed, and Badilisha.
  Widget _summary(LineMed m, Dose d, bool edit) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: edit ? () => setState(() => _open = true) : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
          decoration: BoxDecoration(color: const Color(0xFFF2F7F5), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const Icon(Icons.schedule_rounded, size: 16, color: primaryStrong),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                [d.short, if (d.days != null) tr('siku :n', {'n': d.days}), if (d.food != null) (d.food == 'before' ? tr('kabla ya kula') : tr('baada ya kula')), for (final n in d.notes) _noteLabel(n)]
                    .whereType<String>()
                    .join(' · '),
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
    void tapDose(String a, int t) {
      final same = d.amount == a && d.times == t;
      _set(m, same ? d.copy(amount: null, times: null) : d.copy(amount: a, times: t));
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: const Color(0xFFF7FAF9), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          // v0.57.1 not "Matumizi": that key is "Expenses" in English.
          Expanded(child: T('Jinsi ya kutumia', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: mutedText))),
          if (d.hasAmount)
            GestureDetector(
              onTap: () => setState(() => _open = false),
              child: T('Sawa', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: brandGreen)),
            ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (a, t) in Dose.presets) _chip('$a×$t', d.amount == a && d.times == t, edit ? () => tapDose(a, t) : null),
          _chip(tr('inapohitajika'), d.times == 0, edit ? () => tapDose('1', 0) : null),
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
        Wrap(spacing: 6, runSpacing: 6, children: [
          _chip(tr('kabla ya kula'), d.food == 'before', edit ? () => _set(m, d.copy(food: d.food == 'before' ? null : 'before')) : null),
          _chip(tr('baada ya kula'), d.food == 'after', edit ? () => _set(m, d.copy(food: d.food == 'after' ? null : 'after')) : null),
        ]),
        const SizedBox(height: 6),
        _notes(m, d, edit),
      ]),
    );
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
