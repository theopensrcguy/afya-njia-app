import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dose_calc.dart';
import '../../core/i18n.dart';
import '../../models/product.dart';
import '../sale/dose.dart';
import 'dose_calc_widgets.dart';

/// v0.66 The till's pop-up: "Ni ya mtoto? Kokotoa kwa uzito". Kilos and age in,
/// the dose out; "Weka kwenye maelekezo" returns the Dose for the line (amount,
/// ml, times, days, "kila saa 6, usizidishe mara 4 kwa siku", and the weight,
/// which goes with the sale and never on the label).
///
/// [customer]: when the basket has someone who agreed to be on record, the
/// weight last used for them (90 days) fills the box.
Future<Dose?> showDoseSheet(BuildContext context, {required ApiClient api, required Product product, Dose? current, Map<String, dynamic>? customer}) {
  return showModalBottomSheet<Dose>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _DoseSheet(api: api, product: product, current: current, customer: customer),
  );
}

class _DoseSheet extends StatefulWidget {
  const _DoseSheet({required this.api, required this.product, this.current, this.customer});

  final ApiClient api;
  final Product product;
  final Dose? current;
  final Map<String, dynamic>? customer;

  @override
  State<_DoseSheet> createState() => _DoseSheetState();
}

class _DoseSheetState extends State<_DoseSheet> {
  final _kg = TextEditingController();
  String _band = '1to5y';
  int _days = 3;
  double? _weight;
  String? _hint;

  Map<String, dynamic> get _calc => widget.product.doseCalc!;
  DoseRule? get _rule => DoseRules.rules.value['${_calc['drug']}'];

  @override
  void initState() {
    super.initState();
    final c = widget.current;
    if (c?.kg != null) _setKg(c!.kg!);
    if (c?.days != null) _days = c!.days!;
    if (_weight == null) _lastWeight();
  }

  void _setKg(double v) {
    _weight = v;
    _kg.text = v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
  }

  Future<void> _lastWeight() async {
    final c = widget.customer;
    if (c == null || c['consent'] != true || c['id'] == null) return;
    try {
      final w = await widget.api.get('dose/weight/${c['id']}') as Map<String, dynamic>;
      final kg = (w['kg'] as num?)?.toDouble();
      if (kg == null || !mounted || _weight != null) return;
      final at = DateTime.tryParse('${w['at']}')?.toLocal();
      setState(() {
        _setKg(kg);
        _hint = tr(':name · :kg kg, :d', {'name': c['name'], 'kg': _kg.text, 'd': at == null ? '' : '${at.day}/${at.month}/${at.year}'});
      });
    } catch (_) {
      // No network: they type it.
    }
  }

  DoseResult? get _result {
    final kg = _weight;
    if (kg == null) return null;
    return calcDose(_rule, kg, _band, (_calc['mg'] as num).toDouble(), (_calc['ml'] as num?)?.toDouble());
  }

  void _apply() {
    final r = _result;
    if (r == null || !r.ok) return;
    Navigator.of(context).pop(Dose(amount: r.amount, unit: r.unit, times: r.times, days: _days, note: r.note, kg: r.kg));
  }

  @override
  void dispose() {
    _kg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final ml = _calc['ml'];
    final strength = ml == null ? '${doseAmountText((_calc['mg'] as num).toDouble(), true)}mg' : '${doseAmountText((_calc['mg'] as num).toDouble(), true)}mg/${doseAmountText((ml as num).toDouble(), true)}ml';
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Dozi kwa uzito'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          Text('${_rule?.name ?? ''} · $strength', style: const TextStyle(fontSize: 12.5, color: mutedText)),
          if (_hint != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_hint!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: primaryStrong))),
          const SizedBox(height: 12),
          DoseWeightBox(controller: _kg, onChanged: (v) => setState(() => _weight = v)),
          const SizedBox(height: 12),
          doseLabel(tr('Umri')),
          DoseSegment(options: doseBandLabels, value: _band, onChanged: (v) => setState(() => _band = v)),
          const SizedBox(height: 12),
          DoseResultCard(result: r, rule: _rule),
          const SizedBox(height: 12),
          doseLabel(tr('Siku')),
          Wrap(spacing: 6, children: [
            for (final d in const [2, 3, 5])
              ChoiceChip(label: Text('$d'), selected: _days == d, onSelected: (_) => setState(() => _days = d), selectedColor: primarySoft, showCheckmark: false),
          ]),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: r != null && r.ok ? _apply : null,
            child: Text(tr('Weka kwenye maelekezo'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 10),
          doseReviewed(_rule),
        ]),
      ),
    );
  }
}
