import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/brand.dart';
import '../../core/dose_calc.dart';
import '../../core/i18n.dart';

/// v0.66 The parts of "Dozi kwa uzito" shared by the till's pop-up and the
/// Kikokotoo cha dozi screen: the weight box, the age bands, the result card,
/// and the "we don't calculate" card. Same look as the web (public/js/dozi.js).

const doseBandLabels = {'lt3m': '< miezi 3', '3to12m': 'Miezi 3–12', '1to5y': 'Miaka 1–5', '5plus': '5+'};

Widget doseLabel(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: mutedText)),
    );

/// A row of choices, one on (Dawa, Umri).
class DoseSegment extends StatelessWidget {
  const DoseSegment({super.key, required this.options, required this.value, required this.onChanged});

  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: const Color(0xFFE1EAE6), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          for (final e in options.entries)
            Expanded(
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(e.key);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(color: e.key == value ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(11)),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(tr(e.value),
                        style: TextStyle(fontSize: 13, fontWeight: e.key == value ? FontWeight.w800 : FontWeight.w600, color: e.key == value ? inkColor : mutedText)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// − [ 12 kg ] +, and quick weights underneath.
class DoseWeightBox extends StatelessWidget {
  const DoseWeightBox({super.key, required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<double?> onChanged;

  double? get _kg {
    final v = double.tryParse(controller.text.replaceAll(',', '.'));
    return v != null && v > 0 ? (v * 10).roundToDouble() / 10 : null;
  }

  void _put(double v) {
    final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    controller.value = TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length));
    onChanged(_kg);
  }

  @override
  Widget build(BuildContext context) {
    Widget step(String label, double by) => SizedBox(
          width: 48,
          height: 48,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, side: const BorderSide(color: Color(0xFFCFE0D8), width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () {
              HapticFeedback.selectionClick();
              final v = (_kg ?? 0) + by;
              if (v >= 0.5) _put(v);
            },
            child: Text(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: brandGreen)),
          ),
        );
    final now = _kg;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      doseLabel(tr('Uzito wa mtoto')),
      Row(children: [
        step('−', -0.5),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            decoration: BoxDecoration(border: Border.all(color: brandGreen, width: 1.5), borderRadius: BorderRadius.circular(14)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              SizedBox(
                width: 92,
                child: TextField(
                  controller: controller,
                  textAlign: TextAlign.right,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(5)],
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: inkColor),
                  decoration: const InputDecoration(border: InputBorder.none, hintText: '0', isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 8)),
                  onChanged: (_) => onChanged(_kg),
                ),
              ),
              const SizedBox(width: 6),
              const Text('kg', style: TextStyle(fontWeight: FontWeight.w700, color: mutedText)),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        step('+', 0.5),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final k in const [5, 8, 10, 12, 15, 20, 25])
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              _put(k.toDouble());
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: now == k ? primarySoft : Colors.white,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: now == k ? primaryStrong : const Color(0xFFDCE5E1)),
              ),
              child: Text('$k', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: now == k ? primaryStrong : mutedText)),
            ),
          ),
      ]),
    ]);
  }
}

/// "7.5 ml = 180 mg · kila saa 4–6 · hadi mara 4 · isizidi 30 ml kwa siku", or why not.
class DoseResultCard extends StatelessWidget {
  const DoseResultCard({super.key, required this.result, required this.rule});

  final DoseResult? result;
  final DoseRule? rule;

  @override
  Widget build(BuildContext context) {
    final r = result;
    if (r == null) {
      return _plain(tr('Andika uzito wa mtoto kwa kilo.'));
    }
    if (!r.ok) {
      final (title, body) = switch (r.reason) {
        'young' => (tr('Hatukokotoi kwa mtoto huyu'),
            tr(':name haitolewi kwa kokotoo kwa mtoto chini ya miezi 3 au kilo 5. Homa kwa mtoto mchanga ni dalili ya hatari: mpeleke kituo cha afya leo.', {'name': r.name})),
        'heavy' => (tr('Hii ni dozi ya mtu mzima'), tr('Kilo 40 na zaidi: tumia dozi iliyo kwenye kibox, au muulize mfamasia.')),
        'too_small' => (tr('Nguvu hii ni kubwa mno kwa uzito huu'), tr('Hata nusu kidonge ni zaidi ya dozi yake. Tumia sharubati ya watoto.')),
        _ => (tr('Kikokotoo hakijawashwa'), tr('Kanuni hizi bado zinasubiri mfamasia azikague.')),
      };
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF8A1C12))),
          const SizedBox(height: 4),
          Text(body, style: const TextStyle(fontSize: 13.5, height: 1.45, color: Color(0xFF5E1A13))),
        ]),
      );
    }
    final unit = r.unit ?? (r.amount == '½' || r.amount == '1' ? tr('kidonge') : tr('vidonge'));
    final dayUnit = r.unit ?? tr('vidonge');
    Widget cell(String k, String v) => Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: const TextStyle(fontSize: 11, color: mutedText)),
              Text(v, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            ]),
          ),
        );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: Container(
        key: ValueKey('${r.amount}${r.unit}${r.times}'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: primarySoft, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('DOZI MOJA'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: primaryStrong, letterSpacing: .5)),
          Text.rich(TextSpan(children: [
            TextSpan(text: r.amount, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: inkColor)),
            TextSpan(text: ' $unit', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: inkColor)),
          ])),
          Text('= ${doseAmountText(r.mg, true)} mg${rule != null ? ' · ${tr(':n mg kwa kilo', {'n': doseAmountText(rule!.mgPerKg, true)})}' : ''}',
              style: const TextStyle(fontSize: 13, color: mutedText)),
          const SizedBox(height: 10),
          Row(children: [
            cell(tr('Kila'), tr('saa :a – :b', {'a': r.everyMin, 'b': r.everyMax})),
            const SizedBox(width: 8),
            cell(tr('Mara kwa siku'), tr('hadi :n', {'n': r.times})),
            const SizedBox(width: 8),
            cell(tr('Isizidi kwa siku'), '${r.perDay} $dayUnit'),
          ]),
          if ((lang.isEnglish ? (rule?.adviceEn ?? rule?.advice) : rule?.advice)?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text(lang.isEnglish ? (rule!.adviceEn ?? rule!.advice!) : rule!.advice!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: primaryStrong)),
          ],
          if (r.syringe) ...[
            const SizedBox(height: 8),
            Text(tr('Pima kwa sirinji ya dawa, si kijiko.'), style: const TextStyle(fontSize: 12.5, color: Color(0xFF7A5300))),
          ],
        ]),
      ),
    );
  }

  Widget _plain(String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFF6FAF8), borderRadius: BorderRadius.circular(14)),
        child: Text(text, style: const TextStyle(color: mutedText)),
      );
}

Widget doseReviewed(DoseRule? rule) => rule?.approvedBy == null
    ? const SizedBox.shrink()
    : Text(tr('Kanuni zimekaguliwa na mfamasia :name · Mfamasia ndiye anayeamua.', {'name': rule!.approvedBy}),
        style: const TextStyle(fontSize: 11.5, color: mutedText));
