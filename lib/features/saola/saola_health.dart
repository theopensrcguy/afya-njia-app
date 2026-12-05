import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/dialogs.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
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

  String _ago(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    return d == null ? '—' : timeAgo(d.toLocal());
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
    final status = '${h['status']}';
    final problems = ((h['problems'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final errors = (h['errors'] as Map).cast<String, dynamic>();
    final open = ((errors['open'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final jobs = ((h['jobs'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final backup = (h['backup'] as Map).cast<String, dynamic>();
    final sms = (h['sms'] as Map).cast<String, dynamic>();
    final pay = ((h['payments'] as Map)['week'] as Map).cast<String, dynamic>();
    final apps = (h['apps'] as Map).cast<String, dynamic>();
    final srv = (h['server'] as Map).cast<String, dynamic>();
    final (fg, bg, icon, title) = switch (status) {
      'ok' => (sGood, const Color(0xFFE7F6EF), Icons.check_circle_rounded, tr('Kila kitu kiko sawa')),
      'bad' => (sBad, const Color(0xFFFBE9E5), Icons.error_rounded, tr('Kuna tatizo linalohitaji kurekebishwa sasa')),
      _ => (sWarn, const Color(0xFFFFF4DC), Icons.warning_amber_rounded, tr('Kuna mambo ya kuangalia')),
    };

    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: fg),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 15))),
          ]),
          for (final p in problems)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Container(width: 7, height: 7, decoration: BoxDecoration(color: p['level'] == 'bad' ? sBad : sWarn, shape: BoxShape.circle)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('${p['text']}', style: const TextStyle(color: sInk, fontSize: 13))),
              ]),
            ),
          if (asInt(h['alert_phones']) == 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(tr('Hakuna namba ya kupokea taarifa za dharura. Weka SAOLA_ALERT_PHONES kwenye .env, au namba kwenye akaunti yako ya Saola.'),
                  style: const TextStyle(color: sBad, fontSize: 12)),
            ),
        ]),
      ),
      sHeading(tr('Hitilafu za seva'), trailing: Text(tr('leo :n', {'n': asInt(errors['today'])}), style: const TextStyle(color: sMuted, fontSize: 12.5))),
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
                  if (g['reopened'] == true) pill(tr('Imerudi'), sBad, const Color(0xFFFBE9E5)),
                ]),
                const SizedBox(height: 4),
                Text('${g['message']}', maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: sMuted)),
                const SizedBox(height: 8),
                Text(
                  [
                    tr('saa 24: :n', {'n': asInt(g['last_24h'])}),
                    tr('jumla :n', {'n': asInt(g['count'])}),
                    if (asInt(g['shops']) > 0) tr('maduka :n', {'n': asInt(g['shops'])}),
                    _ago(g['last_seen']),
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: asInt(g['last_24h']) > 0 ? sBad : sMuted, fontWeight: FontWeight.w600),
                ),
                if (g['latest'] is Map)
                  Text(
                    [
                      '${(g['latest'] as Map)['method'] ?? ''} ${(g['latest'] as Map)['url'] ?? ''}'.trim(),
                      if ((g['latest'] as Map)['shop'] != null) '${(g['latest'] as Map)['shop']}',
                      if ((g['latest'] as Map)['app_version'] != null) tr('programu :v', {'v': '${(g['latest'] as Map)['app_version']}'}),
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: sMuted),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(onPressed: () => _resolve(g), icon: const Icon(Icons.done_rounded, size: 18), label: Text(tr('Nimeirekebisha'))),
                ),
              ]),
            ),
          ),
      sHeading(tr('Kazi za kila siku')),
      sCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          for (final j in jobs) _row('${j['label']}', _state('${j['state']}'), sub: '${tr('ya mwisho')}: ${_ago(j['last_run'])}${j['note'] != null ? ' · ${j['note']}' : ''}'),
          _row(tr('Nakala ya usiku (backup)'), _state('${backup['state']}'), sub: _ago(backup['at'])),
        ]),
      ),
      sHeading(tr('SMS')),
      sCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          _row(tr('Mtoa huduma'), Text(sms['driver'] == 'africastalking' ? (sms['live'] == true ? "Africa's Talking" : "Africa's Talking · sandbox") : tr('Log (hazitumwi kweli)'),
              style: const TextStyle(fontWeight: FontWeight.w700, color: sInk, fontSize: 13))),
          _row(tr('Salio'), Text('${sms['balance'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w700, color: sInk))),
          _row(tr('Saa 24'), Text(tr('zimetumwa :a · zimeshindwa :b', {'a': asInt(sms['sent_24h']), 'b': asInt(sms['failed_24h'])}),
              style: TextStyle(color: asInt(sms['failed_24h']) > 0 ? sBad : sInk, fontSize: 13, fontWeight: FontWeight.w600))),
          if (sms['last_failure'] is Map)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${tr('Ya mwisho kushindwa')}: ${(sms['last_failure'] as Map)['reason']}', style: const TextStyle(color: sBad, fontSize: 12)),
            ),
        ]),
      ),
      sHeading(tr('Malipo kwa simu, siku 7')),
      sCard(
        child: Text(
          tr('yamelipwa :a · yanasubiri :b · yameshindwa :c · yameisha muda :d',
              {'a': asInt(pay['success']), 'b': asInt(pay['pending']), 'c': asInt(pay['failed']), 'd': asInt(pay['expired'])}),
          style: const TextStyle(color: sInk, fontSize: 13),
        ),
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
      sHeading(tr('Seva')),
      sCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          _row(tr('Toleo la mfumo'), Text('${srv['release'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w700, color: sInk))),
          _row(tr('Nafasi ya diski'), Text(srv['disk_free_pct'] == null ? '—' : '${srv['disk_free_pct']}% · ${srv['disk_free_gb']} GB',
              style: TextStyle(fontWeight: FontWeight.w700, color: (srv['disk_free_pct'] ?? 100) < 15 ? sBad : sInk))),
          _row(tr('Database'), Text(srv['db_mb'] == null ? '—' : '${srv['db_mb']} MB', style: const TextStyle(color: sInk))),
          _row(tr('Kazi za foleni'), Text(tr('zinasubiri :a · zimeshindwa :b', {'a': asInt(srv['queued_jobs']), 'b': asInt(srv['failed_jobs'])}),
              style: const TextStyle(color: sInk, fontSize: 13))),
        ]),
      ),
      const SizedBox(height: 10),
      Text(tr('Kwa SMS kwenda namba :n. Dharura inatumwa saa yoyote; mengine si usiku (saa 3 usiku mpaka saa 1 asubuhi).', {'n': asInt(h['alert_phones'])}),
          textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: sMuted)),
    ];
  }

  Widget _state(String s) {
    final (text, fg, bg) = switch (s) {
      'ok' => (tr('Sawa'), sGood, const Color(0xFFE7F6EF)),
      'late' => (tr('Imechelewa'), sWarn, const Color(0xFFFFF4DC)),
      'failed' => (tr('Imeshindwa'), sBad, const Color(0xFFFBE9E5)),
      'never' => (tr('Haijaendeshwa bado'), sMuted, const Color(0xFFEEF3F1)),
      _ => (tr('Haijulikani'), sMuted, const Color(0xFFEEF3F1)),
    };
    return pill(text, fg, bg);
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
