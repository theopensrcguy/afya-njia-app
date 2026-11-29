import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/share_export.dart';
import '../../core/smooth.dart';
import 'insight_parts.dart';

/// v0.53 Faida na hasara and the Daftari, the same numbers as the web's
/// Ripoti → Faida na hasara (GET finance/pnl, finance/ledger). Needs costs.
String _monthKey(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';
String _m(int v) => v < 0 ? '−${groupDigits(-v)}' : groupDigits(v);

/// ‹ Novemba 2026 › with the next month disabled in the future.
Widget _monthBar(BuildContext context, String label, DateTime month, void Function(int) step) {
  final now = DateTime.now();
  final isNow = month.year == now.year && month.month == now.month;
  return Row(children: [
    IconButton.filledTonal(onPressed: () => step(-1), icon: const Icon(Icons.chevron_left_rounded), tooltip: tr('Mwezi uliopita')),
    Expanded(child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kInk))),
    IconButton.filledTonal(onPressed: isNow ? null : () => step(1), icon: const Icon(Icons.chevron_right_rounded), tooltip: tr('Mwezi ujao')),
  ]);
}

class PnlScreen extends StatefulWidget {
  const PnlScreen({super.key, required this.session, this.month});

  final Session session;
  final DateTime? month;

  @override
  State<PnlScreen> createState() => _PnlScreenState();
}

class _PnlScreenState extends State<PnlScreen> {
  late DateTime _month = widget.month ?? DateTime(DateTime.now().year, DateTime.now().month);

  void _step(int by) {
    tick();
    setState(() => _month = DateTime(_month.year, _month.month + by));
  }

  Future<void> _share() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Kwa mhasibu au mshirika: kiungo kinafunguka bila kuingia, kwa siku 3.'), style: const TextStyle(color: kMuted)),
            const SizedBox(height: 8),
            for (final o in [
              (Icons.print_outlined, tr('Fungua: chapisha au PDF'), 'pdf', 'open'),
              (Icons.grid_on_rounded, tr('Pakua Excel'), 'xlsx', 'open'),
              (Icons.chat_outlined, tr('Tuma kwa WhatsApp'), 'pdf', 'wa'),
              (Icons.link_rounded, tr('Nakili kiungo'), 'pdf', 'copy'),
            ])
              ListTile(
                leading: Icon(o.$1, color: kPrimary),
                title: Text(o.$2),
                onTap: () {
                  Navigator.of(sheet).pop();
                  shareFinance(context, api: widget.session.api, month: _monthKey(_month), format: o.$3, how: o.$4);
                },
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: kBg,
        appBar: AppBar(
          backgroundColor: kBg,
          surfaceTintColor: Colors.transparent,
          title: const T('Faida na hasara'),
          actions: [IconButton(onPressed: _share, tooltip: tr('Chapisha / shiriki'), icon: const Icon(Icons.ios_share_rounded))],
        ),
        body: CachedJson(
          api: widget.session.api,
          path: 'finance/pnl',
          query: {'month': _monthKey(_month)},
          skeleton: const Padding(padding: EdgeInsets.all(16), child: Column(children: [CardSkeleton(height: 140), SizedBox(height: 14), CardSkeleton(height: 380)])),
          builder: (context, d, reload) {
            final n = (d['now'] as Map).cast<String, dynamic>();
            final b = (d['before'] as Map).cast<String, dynamic>();
            final net = asInt(n['net_profit']);
            final check = (d['check'] as Map).cast<String, dynamic>();
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: staggered([
                _monthBar(context, '${d['label']}', _month, _step),
                const SizedBox(height: 10),
                InsightCard(
                  color: net < 0 ? kBad : kDeep,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(net < 0 ? tr('Hasara halisi') : tr('Faida halisi'), style: const TextStyle(color: Color(0xFFB7D3C9), fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    CountUp(value: net, format: formatTsh, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (n['net_margin'] != null) tr(':p% ya mauzo', {'p': n['net_margin']}),
                        tr(':p: :a', {'p': d['compare']['label'], 'a': formatTsh(asInt(b['net_profit']))}),
                      ].join(' · '),
                      style: const TextStyle(color: Color(0xFFB7D3C9), fontSize: 12.5),
                    ),
                  ]),
                ),
                const SizedBox(height: 14),
                InsightCard(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      const Expanded(child: SizedBox()),
                      SizedBox(width: 96, child: Text('${d['label']}', textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: kMuted))),
                      SizedBox(width: 86, child: Text('${d['compare']['label']}', textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: kMuted))),
                    ]),
                    _head(tr('Mapato')),
                    _row(tr('Mauzo ghafi'), asInt(n['gross_sales']), asInt(b['gross_sales']), indent: true),
                    if (asInt(n['discount']) != 0 || asInt(b['discount']) != 0) _row(tr('Punguzo'), -asInt(n['discount']), -asInt(b['discount']), indent: true),
                    _row(tr('Mauzo halisi'), asInt(n['net_sales']), asInt(b['net_sales']), total: true),
                    _row(tr('Gharama ya bidhaa zilizouzwa'), -asInt(n['cogs']), -asInt(b['cogs']), indent: true),
                    _row(n['gross_margin'] == null ? tr('Faida ghafi') : '${tr('Faida ghafi')} · ${n['gross_margin']}%', asInt(n['gross_profit']), asInt(b['gross_profit']), total: true),
                    _head(tr('Matumizi ya uendeshaji')),
                    for (final e in (n['expenses'] as List).cast<Map<String, dynamic>>())
                      _row('${e['name']}', -asInt(e['amount']), -_find(b['expenses'], e['account']), indent: true),
                    if ((n['expenses'] as List).isEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 4, 0, 4), child: Text(tr('Hakuna matumizi yaliyoandikwa kipindi hiki.'), style: const TextStyle(color: kMuted, fontSize: 12.5))),
                    _row(tr('Jumla ya matumizi'), -asInt(n['expenses_total']), -asInt(b['expenses_total']), total: true),
                    if ((n['losses'] as List).isNotEmpty || (b['losses'] as List).isNotEmpty) ...[
                      _head(tr('Hasara')),
                      for (final e in (n['losses'] as List).cast<Map<String, dynamic>>())
                        _row('${e['name']}', -asInt(e['amount']), -_find(b['losses'], e['account']), indent: true),
                    ],
                    if (asInt(n['other_income']) != 0 || asInt(b['other_income']) != 0)
                      _row(tr('Mapato mengine (ziada ya hisa)'), asInt(n['other_income']), asInt(b['other_income'])),
                    const Divider(height: 18, thickness: 2, color: kInk),
                    _row(net < 0 ? tr('Hasara halisi') : tr('Faida halisi'), net, asInt(b['net_profit']), total: true, strong: true),
                  ]),
                ),
                const SizedBox(height: 10),
                Text(tr('Faida inahesabiwa bidhaa zinapouzwa, kwa bei ya kununua ya batch iliyouzwa. Mzigo mpya unaingia kwenye hisa, si kwenye matumizi.'),
                    style: const TextStyle(fontSize: 12, color: kMuted)),
                const SizedBox(height: 14),
                InsightCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LedgerScreen(session: widget.session, month: _month))),
                  child: Row(children: [
                    Icon(check['balanced'] == true ? Icons.verified_rounded : Icons.error_outline_rounded, color: check['balanced'] == true ? kGood : kBad),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const T('Daftari', style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
                        Text(check['balanced'] == true ? tr('Inalingana · debit = credit · matukio :n', {'n': check['entries']}) : tr('Hailingani'),
                            style: const TextStyle(fontSize: 12.5, color: kMuted)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: kMuted),
                  ]),
                ),
              ])),
            );
          },
        ),
      );

  static int _find(dynamic list, dynamic account) {
    for (final e in ((list as List?) ?? const []).cast<Map<String, dynamic>>()) {
      if (e['account'] == account) return asInt(e['amount']);
    }
    return 0;
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(t.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: .4, fontWeight: FontWeight.w700, color: kMuted)),
      );

  Widget _row(String label, int now, int before, {bool indent = false, bool total = false, bool strong = false}) => Container(
        padding: EdgeInsets.fromLTRB(indent ? 14 : 0, 7, 0, 7),
        decoration: total && !strong ? const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE3EBE7)))) : null,
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: strong ? 15 : 13.5, fontWeight: total ? FontWeight.w700 : FontWeight.w500, color: kInk))),
          SizedBox(
            width: 96,
            child: Text(_m(now), textAlign: TextAlign.right,
                style: TextStyle(fontSize: strong ? 15 : 13.5, fontWeight: total ? FontWeight.w800 : FontWeight.w500, color: strong ? (now < 0 ? kBad : kGood) : kInk, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
          SizedBox(width: 86, child: Text(_m(before), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: kMuted, fontFeatures: [FontFeature.tabularFigures()]))),
        ]),
      );
}

/// The Daftari: every entry with its debits and credits; an account chip shows
/// that account alone with its running balance.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key, required this.session, required this.month});

  final Session session;
  final DateTime month;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  late DateTime _month = widget.month;
  String? _account;
  int _page = 1;
  List<Map<String, dynamic>> _entries = [];
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = (await widget.session.api.get('finance/ledger', query: {
        'month': _monthKey(_month),
        'page': '${more ? _page + 1 : 1}',
        'account': ?_account,
      }) as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _page = more ? _page + 1 : 1;
        final list = (r['entries'] as List).cast<Map<String, dynamic>>();
        _entries = more ? [..._entries, ...list] : list;
        _data = r;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final accounts = ((d?['trial'] as Map?)?['accounts'] as List? ?? const []).cast<Map<String, dynamic>>();
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(backgroundColor: kBg, surfaceTintColor: Colors.transparent, title: Text(_account == null ? tr('Daftari') : '${d?['account_name'] ?? ''}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
        _monthBar(context, '${d?['label'] ?? ''}', _month, (by) {
          setState(() => _month = DateTime(_month.year, _month.month + by));
          _load();
        }),
        const SizedBox(height: 10),
        if (d != null)
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChipX(label: tr('Zote'), selected: _account == null, onTap: () {
                setState(() => _account = null);
                _load();
              })),
              for (final a in accounts)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChipX(label: '${a['name']}', selected: _account == a['account'], onTap: () {
                    setState(() => _account = '${a['account']}');
                    _load();
                  }),
                ),
            ]),
          ),
        if (d != null) ...[
          const SizedBox(height: 10),
          InsightCard(
            padding: const EdgeInsets.all(14),
            color: d['balanced'] == true ? kGoodSoft : kBadSoft,
            child: Row(children: [
              Icon(d['balanced'] == true ? Icons.verified_rounded : Icons.error_outline_rounded, color: d['balanced'] == true ? kGood : kBad),
              const SizedBox(width: 10),
              Expanded(child: Text(d['balanced'] == true ? tr('Inalingana') : tr('Hailingani'), style: TextStyle(fontWeight: FontWeight.w800, color: d['balanced'] == true ? kGood : kBad))),
              Text('${tr('Debit')} ${groupDigits(asInt(d['trial']['dr']))}\n${tr('Credit')} ${groupDigits(asInt(d['trial']['cr']))}',
                  textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: kInk)),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        if (_error != null) Text(_error!, style: const TextStyle(color: kBad)),
        if (_entries.isEmpty && !_loading) Padding(padding: const EdgeInsets.all(24), child: Text(tr('Hakuna tukio kipindi hiki.'), textAlign: TextAlign.center, style: const TextStyle(color: kMuted))),
        for (final e in _entries) _entry(e),
        if (_loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
        if (!_loading && d?['has_more'] == true)
          TextButton(onPressed: () => _load(more: true), child: Text(tr('Pakia zaidi'))),
      ]),
    );
  }

  Widget _entry(Map<String, dynamic> e) {
    final lines = (e['lines'] as List).cast<Map<String, dynamic>>();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${e['text']}', style: const TextStyle(fontWeight: FontWeight.w700, color: kInk))),
          Text('${e['date']}', style: const TextStyle(fontSize: 12, color: kMuted)),
        ]),
        const SizedBox(height: 6),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(width: asInt(l['cr']) > 0 ? 22 : 6),
              Expanded(
                child: Text('${l['name']}',
                    style: TextStyle(fontSize: 13, color: _account != null && l['account'] != _account ? kMuted : kInk)),
              ),
              SizedBox(width: 78, child: Text(asInt(l['dr']) > 0 ? groupDigits(asInt(l['dr'])) : '', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]))),
              SizedBox(width: 78, child: Text(asInt(l['cr']) > 0 ? groupDigits(asInt(l['cr'])) : '', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]))),
            ]),
          ),
        if (e['balance'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tr('Salio: :a', {'a': asInt(e['balance']) < 0 ? '${groupDigits(-asInt(e['balance']))} Cr' : '${groupDigits(asInt(e['balance']))} Dr'}),
                textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: kMuted, fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }
}

/// v0.53.1: the way in, where people look for money: under the profit card on
/// Fedha and on top of Ripoti (Zaidi has its own tiles). Two tiles side by side.
class BooksTiles extends StatelessWidget {
  const BooksTiles({super.key, required this.session, this.month});

  final Session session;
  final DateTime? month;

  @override
  Widget build(BuildContext context) {
    final m = month ?? DateTime(DateTime.now().year, DateTime.now().month);
    Widget tile(IconData icon, String title, String sub, Widget screen) => Expanded(
          child: InsightCard(
            padding: const EdgeInsets.all(14),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: kGoodSoft, borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, size: 18, color: kGood),
                ),
                const Spacer(),
                const Icon(Icons.chevron_right_rounded, color: kMuted, size: 20),
              ]),
              const SizedBox(height: 8),
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, color: kInk)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kMuted)),
            ]),
          ),
        );
    return Row(children: [
      tile(Icons.balance_rounded, tr('Faida na hasara'), tr('Taarifa ya mwezi'), PnlScreen(session: session, month: m)),
      const SizedBox(width: 10),
      tile(Icons.menu_book_rounded, tr('Daftari'), tr('Debit na credit'), LedgerScreen(session: session, month: m)),
    ]);
  }
}
