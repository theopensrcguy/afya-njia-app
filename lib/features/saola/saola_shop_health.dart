import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../health/data_use_screen.dart';
import '../health/health_widgets.dart';
import '../health/shop_health_body.dart';
import 'saola_parts.dart';
import 'saola_shops.dart';

/// v0.59 Afya ya maduka (Saola): every shop's system, worst first, and whether
/// Afya Njia is spreading (active and selling shops, new shops, quiet shops,
/// the newest app version's rollout). Counts only, never a shop's money.
class SaolaShopsHealthScreen extends StatefulWidget {
  const SaolaShopsHealthScreen({super.key, required this.session});

  final Session session;

  @override
  State<SaolaShopsHealthScreen> createState() => _SaolaShopsHealthScreenState();
}

class _SaolaShopsHealthScreenState extends State<SaolaShopsHealthScreen> {
  Map<String, dynamic>? _t;
  Map<String, dynamic>? _tr;
  String? _error;
  String _q = '';

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.get('saola/shop-health'), _api.get('saola/trends')]);
      if (mounted) setState(() => (_t = r[0] as Map<String, dynamic>, _tr = r[1] as Map<String, dynamic>, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _t, tr0 = _tr;
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: Text(tr('Afya ya maduka'))),
      body: t == null || tr0 == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!, textAlign: TextAlign.center))
          : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: staggered(_body(t, tr0)))),
    );
  }

  List<Widget> _body(Map<String, dynamic> t, Map<String, dynamic> trn) {
    final s = (t['summary'] as Map).cast<String, dynamic>();
    final rows = ((t['rows'] as List?) ?? const []).cast<Map<String, dynamic>>()
        .where((r) => _q.isEmpty || '${r['name']} ${r['location'] ?? ''}'.toLowerCase().contains(_q)).toList();
    final roll = ((trn['rollout'] as Map?)?['days'] as List? ?? const []).cast<Map>();
    final last = roll.isEmpty ? null : roll.last;
    final rollPct = last == null || asInt(last['phones']) == 0 ? 0 : (asInt(last['on_latest']) * 100 / asInt(last['phones'])).round();
    final active = ((trn['active'] as List?) ?? const []).map((e) => asInt(e)).toList();
    final selling = ((trn['selling'] as List?) ?? const []).map((e) => asInt(e)).toList();
    final quiet = ((trn['quiet'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final weeks = ((trn['new_per_week'] as List?) ?? const []).cast<Map<String, dynamic>>();

    return [
      tileGrid([
          TrendTile(label: tr('Maduka'), value: '${asInt(s['shops'])}',
              sub: tr('sawa :a · angalia :b · mabaya :c', {'a': asInt(s['ok']), 'b': asInt(s['warn']), 'c': asInt(s['bad'])})),
          TrendTile(label: tr('Yanauza leo'), value: '${asInt(s['selling_today'])}', sub: tr(':n yametumia mfumo leo', {'n': asInt(s['active_today'])})),
          TrendTile(label: tr('Toleo jipya :v', {'v': '${(trn['rollout'] as Map?)?['latest'] ?? '—'}'}), value: '$rollPct%', bar: rollPct / 100, barColor: const Color(0xFF2F6FDB),
              sub: tr('simu :a kati ya :b zinazotumika', {'a': asInt(last?['on_latest']), 'b': asInt(last?['phones'])})),
          TrendTile(label: tr('Mauzo yaliyokaa kwenye simu'), value: '${asInt(s['offline_waiting'])}', valueColor: asInt(s['offline_waiting']) > 0 ? sWarn : null,
              sub: tr('simu :n zinahitaji kusasishwa', {'n': asInt(s['phones_old'])})),
          // v0.61 the measured figure to quote: the average shop's data in 30 days.
          if (s['data_avg_30d'] != null)
            TrendTile(label: tr('Data ya duka, siku 30'), value: dataSize(asInt(s['data_avg_30d'])), sub: tr('wastani wa duka (juu kidogo ya halisi)')),
        ],
      ),
      sHeading(tr('Maduka yanayotumia mfumo, siku 30')),
      sCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // v0.59.2 one scale for both lines (0 … the number of shops), so "sold" is never above "used".
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${asInt(trn['shops'])}', style: const TextStyle(fontSize: 10.5, color: sMuted)),
              const SizedBox(height: 74),
              const Text('0', style: TextStyle(fontSize: 10.5, color: sMuted)),
            ]),
            const SizedBox(width: 6),
            Expanded(
              child: SizedBox(
                height: 100,
                child: Stack(children: [
                  Positioned.fill(child: Sparkline(values: active, color: const Color(0xFF2F6FDB), height: 100, max: asInt(trn['shops']))),
                  Positioned.fill(child: Sparkline(values: selling, color: sGood, height: 100, max: asInt(trn['shops']))),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 4, children: [
            _key(const Color(0xFF2F6FDB), tr('yametumia (leo :n)', {'n': active.isEmpty ? 0 : active.last})),
            _key(sGood, tr('yameuza (leo :n)', {'n': selling.isEmpty ? 0 : selling.last})),
            Text(tr('kati ya maduka :n', {'n': asInt(trn['shops'])}), style: const TextStyle(fontSize: 11.5, color: sMuted)),
          ]),
          const SizedBox(height: 4),
          Text(tr('Yametumia = yamefungua mfumo siku hiyo. Yameuza = yameandika angalau mauzo moja. Leo bado haijaisha.'),
              style: const TextStyle(fontSize: 11.5, color: sMuted)),
        ]),
      ),
      if (weeks.isNotEmpty) ...[
        sHeading(tr('Maduka mapya kwa wiki')),
        sCard(child: SimpleBars(values: [for (final w in weeks) asInt(w['new'])], labels: [for (final w in weeks) '${w['week']}'.substring(8)], height: 90)),
      ],
      if (quiet.isNotEmpty) ...[
        sHeading(tr('Yamenyamaza (siku 3 bila kutumia)')),
        sCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            for (final q in quiet)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.bedtime_outlined, color: sWarn),
                title: Text('${q['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: q['location'] == null ? null : Text('${q['location']}'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _open(asInt(q['id']), '${q['name']}'),
              ),
          ]),
        ),
      ],
      sHeading(tr('Kila duka, mabaya kwanza')),
      TextField(
        decoration: InputDecoration(hintText: tr('Tafuta duka…'), prefixIcon: const Icon(Icons.search_rounded), filled: true, fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
        onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
      ),
      const SizedBox(height: 8),
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _open(asInt(r['id']), '${r['name']}'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ScoreRing(score: asInt(r['score']), size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w800, color: sInk)),
                      Text([if (r['location'] != null) '${r['location']}', '${r['status_label']}'].join(' · '), style: const TextStyle(fontSize: 12, color: sMuted)),
                      for (final why in ((r['reasons'] as List?) ?? const []).take(2))
                        Text('${why['text']}', maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: why['level'] == 'bad' ? sBad : sWarn)),
                      const SizedBox(height: 4),
                      Text(
                        [
                          tr('mauzo leo :n', {'n': asInt(r['sales_today'])}),
                          if (asInt(r['errors_24h']) > 0) tr('hitilafu :n', {'n': asInt(r['errors_24h'])}),
                          tr('simu :a/:b', {'a': asInt(r['phones_active']), 'b': asInt(r['phones'])}),
                          if (asInt(r['offline_waiting']) > 0) tr('bila mtandao :n', {'n': asInt(r['offline_waiting'])}),
                          if (asInt(r['data_30d']) > 0) tr('data :a', {'a': dataSize(asInt(r['data_30d']))}),
                        ].join(' · '),
                        style: const TextStyle(fontSize: 11.5, color: sMuted),
                      ),
                    ]),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: sMuted),
                ]),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _key(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 3, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11.5, color: sInk, fontWeight: FontWeight.w600)),
      ]);

  void _open(int id, String name) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SaolaShopHealthScreen(session: widget.session, id: id, name: name)));
}

/// v0.59 One shop up close (Saola): its phones, sign-ins, offline, 14 days, and its errors with the exact message, why and what to do.
class SaolaShopHealthScreen extends StatefulWidget {
  const SaolaShopHealthScreen({super.key, required this.session, required this.id, required this.name});

  final Session session;
  final int id;
  final String name;

  @override
  State<SaolaShopHealthScreen> createState() => _SaolaShopHealthScreenState();
}

class _SaolaShopHealthScreenState extends State<SaolaShopHealthScreen> {
  Map<String, dynamic>? _h;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final h = await widget.session.api.get('saola/shops/${widget.id}/health') as Map<String, dynamic>;
      if (mounted) setState(() => (_h = h, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: sBg,
        appBar: AppBar(
          backgroundColor: sBg,
          title: Text(widget.name),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SaolaShopScreen(session: widget.session, id: widget.id, name: widget.name))),
              child: Text(tr('Ukurasa wa duka')),
            ),
          ],
        ),
        body: _h == null
            ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!, textAlign: TextAlign.center))
            : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: staggered(shopHealthBody(_h!, owner: false)))),
      );
}
