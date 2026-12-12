import 'package:flutter/material.dart';

import '../../core/brand.dart';
import '../../core/dose_calc.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../../models/product.dart';
import '../sale/counter_screen.dart';
import '../sale/dose.dart';
import 'dose_calc_widgets.dart';

/// v0.66 Kikokotoo cha dozi: a child's dose for each matching medicine the shop
/// has (paracetamol, ibuprofen with a known strength), so the seller sees at
/// once which bottle fits and how much; "Uza hii" puts it in the basket with
/// the dose already filled. Works without network (rules kept on the phone).
class DoseScreen extends StatefulWidget {
  const DoseScreen({super.key, required this.session});

  final Session session;

  @override
  State<DoseScreen> createState() => _DoseScreenState();
}

class _DoseScreenState extends State<DoseScreen> {
  final _kg = TextEditingController(text: '12');
  double? _weight = 12;
  String _band = '1to5y';
  String? _drug;
  List<Product> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = widget.session.api;
    await DoseRules.load(api);
    List<Product> items = [];
    try {
      final list = await api.get('products', query: {'all': '1'}) as List;
      items = list.cast<Map<String, dynamic>>().map(Product.fromJson).where((p) => p.doseCalc != null).toList()
        ..sort((a, b) => b.onHand.compareTo(a.onHand));
    } catch (_) {
      // No network: the calculator still shows; the shop's list waits.
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _drug ??= DoseRules.rules.value.keys.isEmpty ? null : DoseRules.rules.value.keys.first;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _kg.dispose();
    super.dispose();
  }

  DoseResult? _of(Product p) {
    final c = p.doseCalc!;
    final kg = _weight;
    if (kg == null) return null;
    return calcDose(DoseRules.rules.value['${c['drug']}'], kg, _band, (c['mg'] as num).toDouble(), (c['ml'] as num?)?.toDouble());
  }

  void _sell(Product p, DoseResult r) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CounterScreen(
        session: widget.session,
        start: (product: p, dose: Dose(amount: r.amount, unit: r.unit, times: r.times, days: 3, note: r.note, kg: r.kg)),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final rules = DoseRules.rules.value;
    final rule = rules[_drug];
    final mine = _items.where((p) => p.doseCalc!['drug'] == _drug).toList();
    final young = _weight != null && mine.isNotEmpty && mine.every((p) => _of(p)?.reason == 'young');
    return Scaffold(
      appBar: AppBar(title: Text(tr('Kikokotoo cha dozi'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : rules.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: DoseResultCard(result: const DoseResult.no('no_rule'), rule: null),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (rules.length > 1) ...[
                        doseLabel(tr('Dawa')),
                        DoseSegment(options: {for (final r in rules.values) r.drug: r.name}, value: _drug ?? '', onChanged: (v) => setState(() => _drug = v)),
                        const SizedBox(height: 12),
                      ],
                      DoseWeightBox(controller: _kg, onChanged: (v) => setState(() => _weight = v)),
                      const SizedBox(height: 12),
                      doseLabel(tr('Umri')),
                      DoseSegment(options: doseBandLabels, value: _band, onChanged: (v) => setState(() => _band = v)),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
                    child: Text(tr('ULIZONAZO DUKANI'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .6, color: mutedText)),
                  ),
                  if (_weight == null)
                    DoseResultCard(result: null, rule: rule)
                  else if (young)
                    DoseResultCard(result: _of(mine.first), rule: rule)
                  else if (mine.isEmpty)
                    Text(tr('Huna dawa hii yenye nguvu inayojulikana (mfano "120mg/5ml" kwenye jina).'), style: const TextStyle(color: mutedText))
                  else
                    for (final p in mine) _item(p, _of(p)!),
                  const SizedBox(height: 14),
                  Text(tr('Kanuni: zinashushwa, hazipandishwi (nusu ml, nusu kidonge). Isizidi dozi ya juu kwa dozi moja wala kwa siku. Dawa zilizochanganywa hazikokotolewi.'),
                      style: const TextStyle(fontSize: 12, color: mutedText)),
                  const SizedBox(height: 6),
                  doseReviewed(rule),
                ]),
    );
  }

  Widget _item(Product p, DoseResult r) {
    final unit = r.unit ?? (r.amount == '½' || r.amount == '1' ? tr('kidonge') : tr('vidonge'));
    final why = switch (r.reason) {
      'too_small' => tr('Si kwa uzito huu: hata nusu kidonge ni zaidi ya dozi yake'),
      'heavy' => tr('Kilo 40 na zaidi: dozi ya mtu mzima'),
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Opacity(
        opacity: r.ok ? 1 : .6,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  Text(why ?? '${groupDigits(p.onHand)} ${p.baseUnit} · ${formatTsh(p.unitPrice)}', style: const TextStyle(fontSize: 12, color: mutedText)),
                  if (r.ok && r.syringe)
                    Text(tr('Pima kwa sirinji ya dawa, si kijiko.'), style: const TextStyle(fontSize: 12, color: Color(0xFF7A5300))),
                ]),
              ),
              if (r.ok)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${r.amount} $unit', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  Text(tr('mara :n kwa siku', {'n': r.times}), style: const TextStyle(fontSize: 12, color: mutedText)),
                ]),
            ]),
            if (r.ok && p.onHand > 0) ...[
              const SizedBox(height: 10),
              Pressable(
                onTap: () => _sell(p, r),
                haptic: true,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: brandGreen, borderRadius: BorderRadius.circular(14)),
                  child: Text(tr('Uza hii'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
