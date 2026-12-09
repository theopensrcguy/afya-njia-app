import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../saola/saola_parts.dart';

/// v0.61 Data ya mtandao: how much this phone (and every device of the shop)
/// sends to and gets from Afya Njia. Measured on the server: what each side
/// sent, plus a little for the headers. The server compresses before sending,
/// so the real use is lower; the figure is the most it could be. Product
/// photos are counted for the shop (they're fetched without a sign-in), and
/// sales made offline add nothing until they're sent.
class DataUseScreen extends StatefulWidget {
  const DataUseScreen({super.key, required this.session});

  final Session session;

  @override
  State<DataUseScreen> createState() => _DataUseScreenState();
}

/// "24.8 MB", "940 KB", "1.20 GB".
String dataSize(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(2)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  return '${(b / 1024).round()} KB';
}

class _DataUseScreenState extends State<DataUseScreen> {
  Map<String, dynamic>? _d;
  String? _error;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = (await _api.get('shop-health/data') as Map).cast<String, dynamic>();
      if (mounted) setState(() => _d = d);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  static const _kinds = [
    ('sales', 'Mauzo na risiti', Color(0xFF1B7F64)),
    ('stock', 'Hisa na bei', Color(0xFF3B6E8F)),
    ('photos', 'Picha za bidhaa', Color(0xFFC9A227)),
    ('other', 'Mengine', Color(0xFFB9C8C2)),
  ];

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: const T('Data ya mtandao', style: TextStyle(fontWeight: FontWeight.w800))),
      body: d == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
                _hero((d['this_device'] as Map?)?.cast<String, dynamic>()),
                const SizedBox(height: 12),
                _where(d),
                const SizedBox(height: 12),
                _devices(d),
                const SizedBox(height: 12),
                sCard(
                  child: const T(
                    'Tunahesabu kila kinachotumwa na kupokelewa kati ya kifaa na Afya Njia. Seva inabana data kabla ya kutuma, kwa hiyo matumizi halisi ni madogo kuliko haya. Mitandao mingine (WhatsApp, YouTube) haihusiki; mauzo bila mtandao hayaongezi data.',
                    style: TextStyle(fontSize: 13, color: sMuted, height: 1.45),
                  ),
                ),
              ]),
            ),
    );
  }

  Widget _hero(Map<String, dynamic>? me) {
    final days = ((me?['days'] as List?) ?? const []).cast<Map>();
    final max = days.fold<int>(1, (a, x) => asInt(x['bytes']) > a ? asInt(x['bytes']) : a);
    final months = me?['gb_months'] as num?;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: sDeep, borderRadius: BorderRadius.circular(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const T('Simu hii, mwezi huu', style: TextStyle(fontSize: 13, color: Color(0xFFBFD8CD))),
        const SizedBox(height: 4),
        Text(dataSize(asInt(me?['month'])), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white)),
        const SizedBox(height: 4),
        Text(tr('Wastani kwa siku: :a · leo :b', {'a': dataSize(asInt(me?['per_day'])), 'b': dataSize(asInt(me?['today']))}),
            style: const TextStyle(fontSize: 13, color: Color(0xFFBFD8CD))),
        if (days.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            height: 70,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FractionallySizedBox(
                      heightFactor: (asInt(days[i]['bytes']) / max).clamp(.03, 1.0),
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        decoration: BoxDecoration(
                          color: i == days.length - 1 ? sMint : const Color(0xFF7FC8A9).withValues(alpha: .8),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4), bottom: Radius.circular(2)),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ],
        if (months != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: sMint.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
            child: Text.rich(
              TextSpan(style: const TextStyle(fontSize: 13.5, color: Color(0xFFD8F5E8), height: 1.4), children: [
                TextSpan(text: tr('Kifurushi cha 1 GB kinatosha simu hii kwa takriban')),
                TextSpan(text: ' ${tr('miezi :n', {'n': months >= 10 ? months.round() : months})} ', style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white)),
                TextSpan(text: tr('ya kazi ya duka.')),
              ]),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _where(Map<String, dynamic> d) {
    final k = ((d['kinds'] as Map?) ?? const {}).cast<String, dynamic>();
    final total = _kinds.fold<int>(0, (a, x) => a + asInt(k[x.$1]));
    return sCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: T('Inakwenda wapi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: sInk))),
          Text(tr('duka zima: :a', {'a': dataSize(asInt(d['shop_month']))}), style: const TextStyle(fontSize: 12, color: sMuted)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 12,
            child: total == 0
                ? Container(color: sLine)
                : Row(children: [
                    for (final x in _kinds)
                      if (asInt(k[x.$1]) > 0) Expanded(flex: asInt(k[x.$1]), child: Container(margin: const EdgeInsets.only(right: 2), color: x.$3)),
                  ]),
          ),
        ),
        const SizedBox(height: 8),
        for (final x in _kinds)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: x.$3, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 8),
              Expanded(child: Text(tr(x.$2), style: const TextStyle(fontSize: 13.5, color: sInk))),
              Text('${total == 0 ? 0 : (asInt(k[x.$1]) * 100 / total).round()}%', style: const TextStyle(fontWeight: FontWeight.w800, color: sInk)),
            ]),
          ),
      ]),
    );
  }

  Widget _devices(Map<String, dynamic> d) {
    final list = ((d['devices'] as List?) ?? const []).cast<Map>();
    final photos = asInt(d['photos_month']);
    return sCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const T('Kila kifaa, mwezi huu', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: sInk)),
        for (final x in list)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFEEF4F1)))),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: sBg, borderRadius: BorderRadius.circular(12)),
                child: Icon(x['computer'] == true ? Icons.computer_rounded : Icons.smartphone_rounded, size: 20, color: sMuted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, color: sInk))),
                    if (x['this'] == true) ...[const SizedBox(width: 6), pill(tr('hii'), sGood, const Color(0xFFDDF3EA))],
                  ]),
                  if (x['by'] != null) Text('${x['by']}', style: const TextStyle(fontSize: 12, color: sMuted)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(dataSize(asInt(x['month'])), style: const TextStyle(fontWeight: FontWeight.w800, color: sInk)),
                Text(tr('leo :a', {'a': dataSize(asInt(x['today']))}), style: const TextStyle(fontSize: 11.5, color: sMuted)),
              ]),
            ]),
          ),
        if (photos > 0)
          Container(
            padding: const EdgeInsets.only(top: 10),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFEEF4F1)))),
            child: Row(children: [
              const Expanded(child: T('Picha za bidhaa (vifaa vyote)', style: TextStyle(fontSize: 13, color: sMuted))),
              Text(dataSize(photos), style: const TextStyle(fontWeight: FontWeight.w700, color: sMuted)),
            ]),
          ),
      ]),
    );
  }
}
