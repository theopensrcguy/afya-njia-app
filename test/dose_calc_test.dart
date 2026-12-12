import 'dart:convert';
import 'dart:io';

import 'package:afya_njia_app/core/dose_calc.dart';
import 'package:flutter_test/flutter_test.dart';

/// v0.66 The same cases as the server's DoseCalculatorTest: phone and web can never disagree.
void main() {
  const rules = {
    'paracetamol': DoseRule(drug: 'paracetamol', name: 'Paracetamol', words: ['paracetamol'], mgPerKg: 15, everyMin: 4, everyMax: 6,
        maxTimes: 4, maxMgKgDay: 60, maxMgDose: 1000, minMonths: 3, minKg: 5, maxKg: 40),
    'ibuprofen': DoseRule(drug: 'ibuprofen', name: 'Ibuprofen', words: ['ibuprofen'], mgPerKg: 10, everyMin: 6, everyMax: 8,
        maxTimes: 3, maxMgKgDay: 30, maxMgDose: 400, minMonths: 3, minKg: 5, maxKg: 40),
  };

  test('the shared dose cases', () {
    final cases = (jsonDecode(File('test/fixtures/dose_cases.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    expect(cases.length, greaterThan(10));
    for (final c in cases) {
      final r = calcDose(rules[c['drug']], (c['kg'] as num).toDouble(), c['band'] as String, (c['mg'] as num).toDouble(),
          c['ml'] == null ? null : (c['ml'] as num).toDouble());
      expect(r.ok, c['ok'], reason: '$c');
      if (r.ok) {
        expect(r.amount, c['amount'], reason: '$c');
        expect(r.times, c['times'], reason: '$c');
        expect(r.perDay, c['per_day'], reason: '$c');
        expect(r.everyMax, c['every_max'], reason: '$c');
      } else {
        expect(r.reason, c['reason'], reason: '$c');
      }
    }
  });
}
