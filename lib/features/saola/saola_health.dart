import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/dialogs.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../health/health_widgets.dart';
import 'saola_parts.dart';

/// v0.58 Afya ya mfumo on the phone: the same as the web page (GET saola/health).
/// What needs a look first, then errors by kind ("Nimeirekebisha"), the daily
/// jobs and the backup, SMS, mobile payments, app versions and the server.
class SaolaHealthScreen extends StatefulWidget {
  const SaolaHealthScreen({super.key, required this.session});

  final Session session;

  @override
  State<SaolaHealthScreen> createState() => _SaolaHealthScreenState();
}

class _SaolaHealthScreenState extends State<SaolaHealthScreen> {
  Map<String, dynamic>? _h;
  String? _error;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final h = await _api.get('saola/health') as Map<String, dynamic>;
      if (mounted) setState(() => (_h = h, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _resolve(Map<String, dynamic> g) async {
    final ok = await confirmDialog(context,
        title: tr('Umeirekebisha?'),
        message: tr('Ikitokea tena, itafunguka yenyewe na utapata SMS.'),
        confirm: tr('Nimeirekebisha'));
    if (ok != true) return;
    try {
      final h = await _api.post('saola/errors/${g['id']}/resolve') as Map<String, dynamic>;
      tick();
      if (mounted) setState(() => _h = h);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = _h;
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: Text(tr('Afya ya mfumo'))),
      body: h == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!, textAlign: TextAlign.center))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: staggered(_body(h))),
            ),
    );
  }

  List<Widget> _body(Map<String, dynamic> h) {
    // v0.59 laid out like the web: the score and what needs a look, trends,
    // 7 days of errors and jobs, then the errors explained.
    final score = asInt(h['score'] ?? 100);
    final status = '${h['status']}';
    final problems = ((h['problems'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final errors = (h['errors'] as Map).cast<String, dynamic>();
    final open = ((errors['open'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final sms = (h['sms'] as Map).cast<String, dynamic>();
    final pay = ((h['payments'] as Map)['week'] as Map).cast<String, dynamic>();
    final apps = (h['apps'] as Map).cast<String, dynamic>();
    final srv = (h['server'] as Map).cast<String, dynamic>();
    final req = ((h['requests'] as Map?) ?? const {}).cast<String, dynamic>();
    final days = ((h['days'] as Map?) ?? const {}).cast<String, dynamic>();
    final labels = ((days['labels'] as List?) ?? const []).map((e) => '$e').toList();
    final errDays = ((days['errors'] as List?) ?? const []).cast<Map>();
    final errTotals = [for (final d in errDays) d.entries.where((e) => e.key != 'day').fold<int>(0, (a, e) => a + asInt(e.value))];
    final jobs = ((days['jobs'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final smsAll = asInt(sms['sent_24h']) + asInt(sms['failed_24h']);
    final freePct = srv['disk_free_pct'] == null ? null : asInt(srv['disk_free_pct']);
    final usedPct = freePct == null ? null : 100 - freePct;
    final head = switch (status) {
      'ok' => tr('Kila kitu kiko sawa'),
      'bad' => tr('Kuna tatizo linalohitaji kurekebishwa sasa'),
      _ => tr('Angalia mambo :n', {'n': problems.length}),
    };
    final change = req['change_pct'];

    return [
      sCard(
        child: Column(children: [
          Row(children: [
            ScoreRing(score: score, size: 104, caption: tr('kati ya 100')),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(head, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scoreColor(score))),
                const SizedBox(height: 4),
                Text(tr('ilikaguliwa :t', {'t': agoText(h['checked_at'])}), style: const TextStyle(color: sMuted, fontSize: 12)),
                Text(tr('SMS za dharura kwenda namba :n', {'n': asInt(h['alert_phones'])}), style: const TextStyle(color: sMuted, fontSize: 12)),
              ]),
            ),
          ]),
          if (problems.isNotEmpty) const Divider(height: 22),
          for (final p in problems)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                p['level'] == 'bad' ? pill(tr('Sasa'), sBad, const Color(0xFFFBE9E5)) : pill(tr('Angalia'), sWarn, const Color(0xFFFFF4DC)),
                const SizedBox(width: 10),
                Expanded(child: Text('${p['text']}', style: const TextStyle(color: sInk, fontSize: 13))),
              ]),
            ),
          if (asInt(h['alert_phones']) == 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr('Hakuna namba ya kupokea taarifa za dharura. Weka SAOLA_ALERT_PHONES kwenye .env, au namba kwenye akaunti yako ya Saola.'),
                  style: const TextStyle(color: sBad, fontSize: 12)),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.28,
        children: [
          TrendTile(
            label: tr('Maombi ya seva leo'),
            value: groupDigits(asInt(req['today'])),
            spark: ((req['per_day'] as List?) ?? const []).map((e) => asInt(e)).toList(),
            sub: change == null ? tr('siku 7') : tr(':p% kuliko jana saa hii', {'p': '${asInt(change) > 0 ? '+' : ''}${asInt(change)}'}),
          ),
          TrendTile(
            label: tr('Hitilafu leo'),
            value: '${asInt(errors['today'])}',
            valueColor: asInt(errors['today']) > 0 ? sBad : null,
            spark: errTotals,
            sparkColor: sBad,
            sub: tr('aina :n hazijarekebishwa', {'n': open.length}),
          ),
          TrendTile(
            label: tr('SMS saa 24'),
            value: groupDigits(smsAll),
            bar: smsAll == 0 ? 0 : asInt(sms['sent_24h']) / smsAll,
            sub: '${tr('zimeshindwa :n', {'n': asInt(sms['failed_24h'])})} · ${tr('salio :b', {'b': moneyText(sms['balance'] as String?)})}',
          ),
          TrendTile(
            label: tr('Diski ya seva'),
            value: usedPct == null ? '—' : '$usedPct%',
            bar: usedPct == null ? 0 : usedPct / 100,
            barColor: (usedPct ?? 0) >= 85 ? sBad : const Color(0xFF2F6FDB),
            sub: srv['disk_free_gb'] == null ? null : tr('imetumika · GB :f zimebaki kati ya :t', {'f': '${srv['disk_free_gb']}', 't': '${srv['disk_total_gb']}'}),
          ),
        ],
      ),
      if (errTotals.isNotEmpty) ...[
        sHeading(tr('Hitilafu siku 7')),
        sCard(child: SimpleBars(values: errTotals, labels: labels, red: [for (final n in errTotals) n > 0], height: 100)),
      ],
      if (jobs.isNotEmpty) ...[
        sHeading(tr('Kazi za kila siku')),
        sCard(
          child: Column(children: [
            Row(children: [
              const Expanded(child: SizedBox()),
              for (final l in labels) SizedBox(width: 24, child: Text(l, textAlign: TextAlign.center, maxLines: 1, style: const TextStyle(fontSize: 9.5, color: sMuted))),
            ]),
            const SizedBox(height: 4),
            for (final j in jobs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text('${j['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: sInk))),
                  for (final c in ((j['cells'] as List?) ?? const []))
                    Container(
                      width: 20,
                      height: 16,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: switch ('$c') { 'ok' => const Color(0xFF8CCB9B), 'bad' => const Color(0xFFE0735E), _ => const Color(0xFFEEF3F1) },
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ]),
              ),
            const SizedBox(height: 6),
            Text(tr('Siku 7: kijani ilifanyika, nyekundu imeshindwa, kijivu haikuendeshwa.'), style: const TextStyle(fontSize: 11.5, color: sMuted)),
          ]),
        ),
      ],
      sHeading(tr('Hitilafu kwa aina'), trailing: Text(tr('leo :n', {'n': asInt(errors['today'])}), style: const TextStyle(color: sMuted, fontSize: 12.5))),
      if (open.isEmpty)
        sCard(child: Text('${tr('Hakuna hitilafu iliyo wazi.')} ✓', style: const TextStyle(color: sGood, fontWeight: FontWeight.w700)))
      else
        for (final g in open)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: sCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${g['short']}', style: const TextStyle(fontWeight: FontWeight.w800, color: sInk))),
                  if (g['reopened'] == true) pill(tr('Imerudi'), sBad, const Color(0xFFFBE9E5))
                  else if (g['is_new'] == true) pill(tr('mpya'), sBad, const Color(0xFFFBE9E5)),
                ]),
                const SizedBox(height: 4),
                Text('${g['message']}', maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: sMuted)),
                if (g['spark'] is List) Padding(padding: const EdgeInsets.only(top: 6), child: Sparkline(values: [for (final v in g['spark'] as List) asInt(v)], color: sBad, height: 22)),
                const SizedBox(height: 4),
                Text(
                  [
                    tr('saa 24: :n', {'n': asInt(g['last_24h'])}),
                    tr('jumla :n', {'n': asInt(g['count'])}),
                    if (asInt(g['shops']) > 0) tr('maduka :n', {'n': asInt(g['shops'])}),
                    agoText(g['last_seen']),
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: asInt(g['last_24h']) > 0 ? sBad : sMuted, fontWeight: FontWeight.w600),
                ),
                if (g['explain'] is Map) ExplainBox(x: (g['explain'] as Map).cast<String, dynamic>()),
                if ((g['shop_names'] as List?)?.isNotEmpty ?? false)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${tr('Maduka:')} ${(g['shop_names'] as List).map((n) => '${n['name']} (${n['count']})').join(', ')}',
                        style: const TextStyle(fontSize: 12, color: sMuted)),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(onPressed: () => _resolve(g), icon: const Icon(Icons.done_rounded, size: 18), label: Text(tr('Nimeirekebisha'))),
                ),
              ]),
            ),
          ),
      sHeading(tr('Huduma')),
      sCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          _row(tr('SMS'), Text(sms['driver'] == 'africastalking' ? (sms['live'] == true ? "Africa's Talking" : "Africa's Talking · sandbox") : tr('Log (hazitumwi kweli)'),
              style: const TextStyle(fontWeight: FontWeight.w700, color: sInk, fontSize: 13))),
          _row(tr('Salio'), Text(moneyText(sms['balance'] as String?), style: const TextStyle(fontWeight: FontWeight.w700, color: sInk))),
          if (sms['last_failure'] is Map)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${tr('Ya mwisho kushindwa')}: ${(sms['last_failure'] as Map)['reason']}', style: const TextStyle(color: sBad, fontSize: 12)),
            ),
          _row(tr('Malipo kwa simu, siku 7'), Text(tr('yamelipwa :a · yanasubiri :b · yameshindwa :c',
              {'a': asInt(pay['success']), 'b': asInt(pay['pending']), 'c': asInt(pay['failed']) + asInt(pay['expired'])}), style: const TextStyle(color: sInk, fontSize: 12.5))),
          _row(tr('Toleo la mfumo'), Text('${srv['release'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w700, color: sInk))),
          _row(tr('Database'), Text(srv['db_mb'] == null ? '—' : '${srv['db_mb']} MB', style: const TextStyle(color: sInk))),
          _row(tr('Kazi za foleni'), Text(tr('zinasubiri :a · zimeshindwa :b', {'a': asInt(srv['queued_jobs']), 'b': asInt(srv['failed_jobs'])}),
              style: const TextStyle(color: sInk, fontSize: 13))),
        ]),
      ),
      sHeading(tr('Matoleo ya programu kwenye simu')),
      sCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          for (final v in ((apps['versions'] as List?) ?? const []).cast<Map<String, dynamic>>())
            _row(v['version'] == null ? tr('kabla ya 0.58') : '${v['version']}',
                Text(tr('simu :n', {'n': asInt(v['devices'])}), style: const TextStyle(fontWeight: FontWeight.w700, color: sInk))),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(tr('Simu zilizotumika siku 14. Toleo la chini: :min · jipya: :latest', {'min': '${apps['min'] ?? '—'}', 'latest': '${apps['latest'] ?? '—'}'}),
                style: const TextStyle(fontSize: 11.5, color: sMuted)),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Text(tr('Kwa SMS kwenda namba :n. Dharura inatumwa saa yoyote; mengine si usiku (saa 3 usiku mpaka saa 1 asubuhi).', {'n': asInt(h['alert_phones'])}),
          textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: sMuted)),
    ];
  }

  Widget _row(String label, Widget value, {String? sub}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: sInk, fontSize: 13.5, fontWeight: FontWeight.w600)),
              if (sub != null) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: sMuted, fontSize: 11.5)),
            ]),
          ),
          const SizedBox(width: 10),
          value,
        ]),
      );
}
