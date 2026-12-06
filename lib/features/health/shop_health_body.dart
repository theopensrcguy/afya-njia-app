import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../saola/saola_parts.dart';
import 'health_widgets.dart';

/// v0.59 One shop's system, for Saola's drill-down and the owner's Afya ya duka:
/// the score and what to do, phones (version, last active, sales waiting),
/// offline, 14 days, sign-ins or staff, and its errors explained.
/// [owner] adds staff; Saola sees sign-ins and the technical detail of errors.
List<Widget> shopHealthBody(Map<String, dynamic> h, {required bool owner}) {
  final score = asInt(h['score'] ?? 100);
  final level = '${h['level']}';
  final reasons = ((h['reasons'] as List?) ?? const []).cast<Map<String, dynamic>>();
  final phones = ((h['phones'] as List?) ?? const []).cast<Map<String, dynamic>>();
  final off = ((h['offline'] as Map?) ?? const {}).cast<String, dynamic>();
  final days = ((h['days'] as List?) ?? const []).cast<Map<String, dynamic>>();
  final errors = ((h['errors'] as List?) ?? const []).cast<Map<String, dynamic>>();
  final today = ((h['today'] as Map?) ?? const {}).cast<String, dynamic>();
  final app = ((h['app'] as Map?) ?? const {}).cast<String, dynamic>();
  final head = level == 'ok' ? tr('Mfumo wa duka uko sawa') : (level == 'bad' ? tr('Kuna jambo la kurekebisha sasa') : tr('Kuna mambo ya kuangalia'));
  final roles = {'owner': tr('Mmiliki'), 'helper': tr('Msaidizi')};

  Widget stat(String label, int n, {bool warn = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFF2F6F4), borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 2, style: const TextStyle(fontSize: 11, color: sMuted)),
            const SizedBox(height: 2),
            Text('$n', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: warn && n > 0 ? sWarn : sInk)),
          ]),
        ),
      );

  return [
    sCard(
      child: Column(children: [
        Row(children: [
          ScoreRing(score: score, size: 96, caption: tr('kati ya 100')),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(head, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scoreColor(score))),
              const SizedBox(height: 4),
              Text(tr('mauzo leo :a · maombi :b', {'a': asInt(today['sales']), 'b': asInt(today['requests'])}), style: const TextStyle(color: sMuted, fontSize: 12)),
            ]),
          ),
        ]),
        const Divider(height: 22),
        ReasonList(reasons: reasons),
      ]),
    ),
    sHeading(tr('Simu na vivinjari'), trailing: Text(tr('jipya: :v', {'v': '${app['latest'] ?? '—'}'}), style: const TextStyle(fontSize: 12, color: sMuted))),
    sCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(children: [
        if (phones.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(tr('Hakuna simu iliyoidhinishwa.'), style: const TextStyle(color: sMuted))),
        for (final p in phones)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              Icon(p['is_browser'] == true ? Icons.computer_rounded : (p['mode'] == 'shared' ? Icons.storefront_rounded : Icons.smartphone_rounded), color: sDeep),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700, color: sInk)),
                  Text('${p['last_user'] ?? '—'} · ${agoText(p['last_used'])}', style: const TextStyle(fontSize: 12, color: sMuted)),
                  if (asInt(p['offline_pending']) > 0)
                    Text(tr('mauzo :n yanasubiri mtandao', {'n': asInt(p['offline_pending'])}),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p['offline_stuck'] == true ? sBad : sWarn)),
                ]),
              ),
              if (p['is_browser'] == true)
                pill(tr('wavuti'), sMuted, const Color(0xFFEEF3F1))
              else if (p['app_version'] == null)
                pill(tr('kabla ya 0.58'), sMuted, const Color(0xFFEEF3F1))
              else if (p['must_update'] == true)
                pill('${p['app_version']} · ${tr('lazima isasishwe')}', sBad, const Color(0xFFFBE9E5))
              else if (p['behind'] == true)
                pill('${p['app_version']} · ${tr('ipo mpya')}', sWarn, const Color(0xFFFFF4DC))
              else
                pill('${p['app_version']} ✓', sGood, const Color(0xFFE7F6EF)),
            ]),
          ),
      ]),
    ),
    sHeading(tr('Bila mtandao')),
    sCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          stat(tr('Yanasubiri kwenye simu'), asInt(off['waiting']), warn: true),
          const SizedBox(width: 8),
          stat(tr('Yaliyotumwa siku 7'), asInt(off['synced_7d'])),
          const SizedBox(width: 8),
          stat(tr('Mambo ya kukagua'), asInt(off['issues_open']), warn: true),
        ]),
        const SizedBox(height: 8),
        Text(tr('Simu ikiuza bila mtandao inahifadhi mauzo na kuyatuma mtandao ukirudi. Yakikaa zaidi ya saa 2, simu hiyo haijapata mtandao au kutuma kunashindwa.'),
            style: const TextStyle(fontSize: 12, color: sMuted)),
      ]),
    ),
    if (days.isNotEmpty) ...[
      sHeading(tr('Siku 14')),
      sCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SimpleBars(
            values: [for (final d in days) asInt(d['sales'])],
            labels: [for (final d in days) '${d['day']}'.substring(8)],
            red: [for (final d in days) asInt(d['errors']) > 0],
            height: 100,
          ),
          const SizedBox(height: 6),
          Text('${tr('Urefu = mauzo; nyekundu = siku yenye hitilafu.')} ${tr('Hisa ilihesabiwa: :t', {'t': agoText(h['last_counted'])})}',
              style: const TextStyle(fontSize: 11.5, color: sMuted)),
        ]),
      ),
    ],
    if (owner && h['staff'] is List) ...[
      sHeading(tr('Wafanyakazi')),
      sCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(children: [
          for (final st in (h['staff'] as List).cast<Map<String, dynamic>>())
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${st['name']}${st['active'] == true ? '' : ' · ${tr('Ameacha')}'}',
                        style: TextStyle(fontWeight: FontWeight.w700, color: st['active'] == true ? sInk : sMuted)),
                    Text('${roles[st['role']] ?? st['role']} · ${tr('aliingia :t', {'t': agoText(st['last_sign_in'])})}', style: const TextStyle(fontSize: 12, color: sMuted)),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${asInt(st['sales_today'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: sInk)),
                  Text(tr('mauzo leo'), style: const TextStyle(fontSize: 11, color: sMuted)),
                ]),
              ]),
            ),
        ]),
      ),
    ],
    if (!owner && h['sign_ins'] is List && (h['sign_ins'] as List).isNotEmpty) ...[
      sHeading(tr('Walioingia karibuni')),
      sCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(children: [
          for (final si in (h['sign_ins'] as List).cast<Map<String, dynamic>>())
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(child: Text('${si['user']} (${roles[si['role']] ?? si['role']}) · ${si['device']}', style: const TextStyle(fontSize: 13, color: sInk))),
                Text(agoText(si['at']), style: const TextStyle(fontSize: 12, color: sMuted)),
              ]),
            ),
        ]),
      ),
    ],
    sHeading(tr('Hitilafu za duka hili, siku 7')),
    if (errors.isEmpty)
      sCard(child: Text('✓ ${tr('Hakuna hitilafu kwa duka hili siku 7 zilizopita.')}', style: const TextStyle(color: sGood, fontWeight: FontWeight.w700)))
    else
      for (final e in errors)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: sCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${e['short']}', style: const TextStyle(fontWeight: FontWeight.w800, color: sInk))),
                if (e['fixed'] == true) pill(tr('imerekebishwa'), sGood, const Color(0xFFE7F6EF)),
                const SizedBox(width: 6),
                Text('× ${asInt(e['count'])}', style: const TextStyle(fontWeight: FontWeight.w800, color: sBad)),
              ]),
              Text([if (e['url'] != null) '${e['url']}', if (e['app_version'] != null) tr('programu :v', {'v': '${e['app_version']}'}), agoText(e['last'])].join(' · '),
                  style: const TextStyle(fontSize: 12, color: sMuted)),
              if (e['message'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${e['message']}', style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: sInk))),
              if (e['place'] != null) Text('${e['place']}', style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: sMuted)),
              if (e['explain'] is Map) ExplainBox(x: (e['explain'] as Map).cast<String, dynamic>()),
            ]),
          ),
        ),
  ];
}
