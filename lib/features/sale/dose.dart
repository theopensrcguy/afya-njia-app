
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../models/product.dart';

/// v0.57.3 "Maelekezo: Ndiyo / Hapana" for the till, kept on this phone.
///
/// Off (a bulk sale to a clinic or another shop): no direction rows, and no
/// dose goes with the sale, so nothing extra on the receipt, SMS or labels.
/// The prescription box never hides: whether a prescription medicine went
/// with or without a prescription is a record the owner relies on.
class TillDirections {
  static const _store = FlutterSecureStorage();
  static const _key = 'till.directions';
  static final ValueNotifier<bool> on = ValueNotifier(true);
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final v = await _store.read(key: _key);
      if (v != null) on.value = v != 'off';
    } catch (_) {
      // Storage refused: on, until the app closes.
    }
  }

  static Future<void> set(bool value) async {
    on.value = value;
    try {
      await _store.write(key: _key, value: value ? 'on' : 'off');
    } catch (_) {}
  }
}

/// v0.57 How a medicine is taken, chosen at the till and printed for the patient
/// (receipt, SMS, a sticker on the box). The same shape and words as the
/// server's App\Support\Dose. The printed text is always Kiswahili: it is for
/// the patient, whatever language the staff use.
class Dose {
  const Dose({this.amount, this.times, this.days, this.food, this.note, this.unit, this.kg});

  final String? amount; // "1", "2", "½"
  final int? times; // a day, 1–6; 0 = only when needed
  final int? days;
  final String? food; // before | after
  final String? note;
  final String? unit;

  /// v0.66 the weight this dose was worked out from (Dozi kwa uzito). Goes with
  /// the sale, never on the label; any change by hand to the amount clears it.
  final double? kg;

  static const presets = [('1', 1), ('1', 2), ('1', 3), ('2', 2), ('2', 3), ('½', 2)];

  /// v0.57.6 The chips and the unit for each kind of medicine (the server's
  /// MedicineKind::doseKind), so a syrup never prints "1 bottle mara 3".
  static const kinds = <String, ({List<(String, int)> chips, String? unit, bool food})>{
    'unit': (chips: presets, unit: null, food: true),
    'syrup': (chips: [('2.5', 2), ('2.5', 3), ('5', 2), ('5', 3), ('10', 2), ('10', 3)], unit: 'ml', food: true),
    'drops': (chips: [('1', 2), ('1', 3), ('2', 2), ('2', 3), ('3', 3)], unit: 'tone', food: false),
    'cream': (chips: [('', 1), ('', 2), ('', 3)], unit: 'paka', food: false),
    'injection': (chips: <(String, int)>[], unit: null, food: false),
  };

  /// "5ml×3", "matone 2×3", "paka ×2", "1×3".
  static String amountLabel(String a, int t, String? unit, String Function(String, [Map<String, Object?>]) tr) {
    final what = switch (unit) {
      'paka' => tr('paka'),
      'ml' => '${a}ml',
      'tone' || 'matone' => a == '1' ? tr('tone :n', {'n': a}) : tr('matone :n', {'n': a}),
      _ => a,
    };
    if (t == 0) return '$what · ${tr('inapohitajika')}';
    return unit == 'paka' ? '$what ×$t' : '$what×$t';
  }
  static const dayChoices = [3, 5, 7, 10, 14, 30];

  /// v0.57.1 Days are a course (an antibiotic, a dewormer). Longer than a month
  /// is an ongoing medicine: no days, and the refill reminder works out when it
  /// runs out from the quantity sold. 30 is already accepted by every server.
  static const maxDays = 30;

  /// v0.57.1 Directions that come up again and again, one tap each. Kept in
  /// Kiswahili because they are printed for the patient; the chip shows them
  /// in the staff's language.
  static const commonNotes = [
    'maliza dozi yote',
    'meza bila kutafuna',
    'tafuna kabla ya kumeza',
    'tikisa kabla ya kutumia',
    'usinywe pombe',
    'inaweza kuleta usingizi',
  ];

  /// All directions travel as one `note` (the server and older phones know
  /// only that), joined the way the printed line is: "…, baada ya kula, usinywe pombe".
  static const noteSeparator = ', ';

  /// The longest `note` sent (v0.57.2: 80, the limit the web till's box always
  /// had); the receipt, SMS and a 58 mm sticker must hold it.
  static const maxNoteLength = 80;

  /// The directions one by one (a chip each).
  List<String> get notes => (note ?? '').split(noteSeparator).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  Dose withNotes(List<String> list) {
    final joined = list.map((s) => s.trim()).where((s) => s.isNotEmpty).join(noteSeparator);
    return copy(note: joined.isEmpty ? null : joined);
  }

  /// "after food", "Baada ya kula " → 'after'. A typed direction that is
  /// really the food chip selects the chip instead of printing it twice.
  static String? foodOf(String text) {
    final t = _plain(text);
    const before = {'kabla ya kula', 'kabla ya chakula', 'before food', 'before meals', 'before eating'};
    const after = {'baada ya kula', 'baada ya chakula', 'after food', 'after meals', 'after eating'};
    if (before.contains(t)) return 'before';
    if (after.contains(t)) return 'after';
    return null;
  }

  static String _plain(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'[.!]+$'), '');

  /// Same direction, whatever the case or spacing.
  static bool sameNote(String a, String b) => _plain(a) == _plain(b);

  bool get hasAmount => times != null && (amount != null || unit == 'paka');
  bool get isEmpty => !hasAmount && (note == null || note!.isEmpty) && days == null && food == null;

  factory Dose.fromJson(Map<String, dynamic> j) => Dose(
        amount: j['amount'] as String?,
        times: (j['times'] as num?)?.toInt(),
        days: (j['days'] as num?)?.toInt(),
        food: j['food'] as String?,
        note: j['note'] as String?,
        unit: j['unit'] as String?,
        kg: (j['kg'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => {
        if (amount != null) 'amount': amount,
        if (times != null) 'times': times,
        if (days != null) 'days': days,
        if (food != null) 'food': food,
        if (note != null && note!.isNotEmpty) 'note': note,
        if (unit != null) 'unit': unit,
        if (kg != null) 'kg': kg,
      };

  Dose copy({Object? amount = _keep, Object? times = _keep, Object? days = _keep, Object? food = _keep, Object? note = _keep, Object? unit = _keep, Object? kg = _keep}) => Dose(
        amount: amount == _keep ? this.amount : amount as String?,
        times: times == _keep ? this.times : times as int?,
        days: days == _keep ? this.days : days as int?,
        food: food == _keep ? this.food : food as String?,
        note: note == _keep ? this.note : note as String?,
        unit: unit == _keep ? this.unit : unit as String?,
        kg: kg == _keep ? this.kg : kg as double?,
      );

  /// "1 kidonge mara 3 kwa siku, siku 5, baada ya kula"
  String text(String baseUnit) {
    final out = <String>[];
    if (hasAmount) {
      final how = times == 0 ? 'inapohitajika' : 'mara $times kwa siku';
      final what = switch (unit) {
        'paka' => 'paka',
        'tone' || 'matone' => amount == '1' ? 'tone 1' : 'matone $amount',
        _ => '$amount ${unit ?? baseUnit}',
      };
      out.add('$what $how');
    }
    if (days != null) out.add('siku $days');
    if (food != null) out.add(food == 'before' ? 'kabla ya kula' : 'baada ya kula');
    if (note != null && note!.isNotEmpty) out.add(note!);
    return out.join(', ');
  }

  /// "1×3" for a chip.
  String? get short => hasAmount ? amountLabel(amount ?? '', times!, unit, (s, [a = const {}]) => s.replaceAll(':n', amount ?? '')) : null;

  /// How many days the units sold last at this dose (for the refill reminder), or null.
  int? lastsDays(int baseUnitsSold) {
    final a = double.tryParse((amount ?? '').replaceAll('½', '.5').replaceAll('¼', '.25'));
    // ml, drops or a cream can't be counted against the bottles or tubes sold.
    if (unit != null || a == null || a <= 0 || times == null || times! <= 0) return null;
    final d = (baseUnitsSold / (a * times!)).floor();
    return d > 0 ? d : null;
  }
}

const _keep = Object();

/// A medicine is anything with a prescription class, a dose already learned,
/// or a medicine form (tablet, syrup…). Soap and diapers get no dose row.
bool isMedicine(Product p) => p.takesDose ?? (p.needsRx || p.usualDose != null || (p.form != null && p.form != 'other'));   // v0.57.4 the server decides

/// Dose and prescription of one product in the basket. Kept by product id in
/// the Cart, so changing the unit or the quantity never loses them.
class LineMed {
  LineMed({this.dose, this.auto = false});

  Dose? dose;

  /// The shop's usual dose, put in by itself (shown folded: one look, and on).
  bool auto;

  /// prescriber, facility, number, reason
  final Map<String, String> rx = {};
  Uint8List? photo;
  String? photoName;

  bool get hasPrescription =>
      (rx['prescriber'] ?? '').trim().isNotEmpty || (rx['number'] ?? '').trim().isNotEmpty || photo != null;

  /// Can this line go? Controlled: the doctor and the number. Prescription: those, a photo, or a reason.
  bool rxOk(String rxClass) {
    if (rxClass == 'controlled') return (rx['prescriber'] ?? '').trim().isNotEmpty && (rx['number'] ?? '').trim().isNotEmpty;
    if (rxClass == 'prescription') return hasPrescription || (rx['reason'] ?? '').trim().isNotEmpty;
    return true;
  }
}
