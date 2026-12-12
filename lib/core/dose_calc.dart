import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';

/// v0.66 Dozi kwa uzito: a child's dose from their weight.
///
/// Why weight: the same age can be 8 kg or 16 kg, and a dose by age alone is
/// how small children get twice what they should. The rule (approved by the
/// pharmacist in Saola) gives mg per kg; the bottle or tablet gives mg per ml
/// or per tablet; this works out what to measure.
///
/// The same arithmetic as the server's App\Services\DoseCalculator, here so
/// the till works without network. Both are tested with the same cases
/// (test/fixtures/dose_cases.json), so they can never disagree:
///  - ml rounded DOWN to half a ml, tablets DOWN to half a tablet; never up;
///  - never above the most per dose, nor the most per day;
///  - refuses under 3 months / 5 kg (a newborn with fever goes to a clinic)
///    and above the rule's max kg (an adult's dose, on the pack).
class DoseRule {
  const DoseRule({
    required this.drug,
    required this.name,
    required this.words,
    required this.mgPerKg,
    required this.everyMin,
    required this.everyMax,
    required this.maxTimes,
    required this.maxMgKgDay,
    required this.maxMgDose,
    required this.minMonths,
    required this.minKg,
    required this.maxKg,
    this.approvedBy,
    this.advice,
    this.adviceEn,
  });

  final String drug;
  final String name;
  final List<String> words;
  final double mgPerKg;
  final int everyMin;
  final int everyMax;
  final int maxTimes;
  final double maxMgKgDay;
  final int maxMgDose;
  final int minMonths;
  final double minKg;
  final double maxKg;
  final String? approvedBy;

  /// v0.66.6 one line shown with the dose ("Maliza dozi yote").
  final String? advice;
  final String? adviceEn;

  static double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  static int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  factory DoseRule.fromJson(Map<String, dynamic> j) => DoseRule(
        drug: '${j['drug']}',
        name: '${j['name']}',
        words: ((j['words'] as List?) ?? const []).map((e) => '$e').toList(),
        mgPerKg: _d(j['mg_per_kg']),
        everyMin: _i(j['every_min']),
        everyMax: _i(j['every_max']),
        maxTimes: _i(j['max_times']),
        maxMgKgDay: _d(j['max_mg_kg_day']),
        maxMgDose: _i(j['max_mg_dose']),
        minMonths: _i(j['min_months']),
        minKg: _d(j['min_kg']),
        maxKg: _d(j['max_kg']),
        approvedBy: j['approved_by'] as String?,
        advice: j['advice'] as String?,
        adviceEn: j['advice_en'] as String?,
      );
}

/// Age bands → their lowest age in months (the server's DoseCalculator::BANDS).
const doseBands = <String, int>{'lt3m': 0, '3to12m': 3, '1to5y': 12, '5plus': 60};

class DoseResult {
  const DoseResult.no(this.reason, {this.name = '', this.kg = 0})
      : ok = false,
        amount = '',
        unit = null,
        mg = 0,
        everyMin = 0,
        everyMax = 0,
        times = 0,
        perDay = '',
        syringe = false,
        note = '';

  const DoseResult({
    required this.name,
    required this.kg,
    required this.amount,
    required this.unit,
    required this.mg,
    required this.everyMin,
    required this.everyMax,
    required this.times,
    required this.perDay,
    required this.syringe,
    required this.note,
  })  : ok = true,
        reason = null;

  final bool ok;
  final String? reason; // young | heavy | too_small | no_rule
  final String name;
  final double kg;
  final String amount; // as the till writes it: "7.5", "½"
  final String? unit; // "ml", or null for tablets
  final double mg;
  final int everyMin;
  final int everyMax;
  final int times;
  final String perDay;
  final bool syringe;
  final String note; // Kiswahili, for the label: "kila saa 6, usizidishe mara 4 kwa siku"
}

DoseResult calcDose(DoseRule? r, double kg, String band, double mg, double? ml) {
  if (r == null) return const DoseResult.no('no_rule');
  kg = (kg * 10).roundToDouble() / 10;
  final months = doseBands[band] ?? 0;
  if (months < r.minMonths || kg < r.minKg) return DoseResult.no('young', name: r.name, kg: kg);
  if (kg > r.maxKg) return DoseResult.no('heavy', name: r.name, kg: kg);
  final target = (kg * r.mgPerKg) < r.maxMgDose ? kg * r.mgPerKg : r.maxMgDose.toDouble();
  final per = ml != null ? mg / ml : mg; // mg in one ml, or in one tablet
  final halves = _floor6(target / per * 2); // 7.4999999 is 7.5
  if (halves < 1) return DoseResult.no('too_small', name: r.name, kg: kg);
  final amount = halves / 2;
  final doseMg = amount * per;
  var times = _floor6(kg * r.maxMgKgDay / doseMg);
  if (times > r.maxTimes) times = r.maxTimes;
  if (times < 1) return DoseResult.no('too_small', name: r.name, kg: kg);
  final liquid = ml != null;
  return DoseResult(
    name: r.name,
    kg: kg,
    amount: doseAmountText(amount, liquid),
    unit: liquid ? 'ml' : null,
    mg: (doseMg * 10).roundToDouble() / 10,
    everyMin: r.everyMin,
    everyMax: r.everyMax,
    times: times,
    perDay: doseAmountText(amount * times, liquid),
    syringe: liquid && (amount % 2.5) != 0,
    note: 'kila saa ${r.everyMax}, usizidishe mara $times kwa siku',
  );
}

int _floor6(double v) => (double.parse(v.toStringAsFixed(6))).floor();

/// 7.5 → "7.5", 7.0 → "7"; tablets 0.5 → "½", 1.5 → "1½".
String doseAmountText(double a, bool liquid) {
  if (liquid) {
    final s = a.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }
  final whole = a.floor();
  final half = a - whole >= 0.5;
  return half ? (whole > 0 ? '$whole½' : '½') : '$whole';
}

/// The approved rules, from the server, kept on this phone for selling
/// without network. Empty until the pharmacist has approved them.
class DoseRules {
  static const _store = FlutterSecureStorage();
  static const _key = 'dose.rules';
  static final ValueNotifier<Map<String, DoseRule>> rules = ValueNotifier(const {});
  static DateTime? _fetched;

  static Map<String, DoseRule> _parse(List list) =>
      {for (final r in list.cast<Map>()) '${r['drug']}': DoseRule.fromJson(r.cast<String, dynamic>())};

  /// Kept copy first (instant, offline), then the server's when it answers.
  static Future<void> load(ApiClient api, {bool force = false}) async {
    if (rules.value.isEmpty) {
      try {
        final s = await _store.read(key: _key);
        if (s != null) rules.value = _parse(jsonDecode(s) as List);
      } catch (_) {}
    }
    if (!force && _fetched != null && DateTime.now().difference(_fetched!) < const Duration(hours: 1)) return;
    try {
      final r = await api.get('dose/rules') as Map<String, dynamic>;
      final list = (r['rules'] as List?) ?? const [];
      rules.value = _parse(list);
      _fetched = DateTime.now();
      await _store.write(key: _key, value: jsonEncode(list));
    } catch (_) {
      // No network or an older server: what this phone has.
    }
  }
}
