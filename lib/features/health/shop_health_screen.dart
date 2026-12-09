import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../saola/saola_parts.dart';
import 'data_use_screen.dart';
import 'shop_health_body.dart';

/// v0.59 Afya ya duka (owner): the shop's phones, staff, sales held offline,
/// its score with what to do, and who did what on a day.
class ShopHealthScreen extends StatefulWidget {
  const ShopHealthScreen({super.key, required this.session});

  final Session session;

  @override
  State<ShopHealthScreen> createState() => _ShopHealthScreenState();
}

class _ShopHealthScreenState extends State<ShopHealthScreen> {
  Map<String, dynamic>? _h;
  Map<String, dynamic>? _act;
  String? _error;
  DateTime _day = DateTime.now();
  String _kind = '';

  ApiClient get _api => widget.session.api;

  String get _dayKey => '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.get('shop-health'), _api.get('shop-health/activity?date=$_dayKey')]);
      if (mounted) setState(() => (_h = r[0] as Map<String, dynamic>, _act = r[1] as Map<String, dynamic>, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _day, firstDate: now.subtract(const Duration(days: 90)), lastDate: now);
    if (d == null) return;
    setState(() => (_day = d, _act = null, _kind = ''));
    try {
      final a = await _api.get('shop-health/activity?date=$_dayKey') as Map<String, dynamic>;
      if (mounted) setState(() => _act = a);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = _h;
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: Text(tr('Afya ya duka'))),
      body: h == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: staggered([...shopHealthBody(h, owner: true), _dataTile(), ..._activity()])),
            ),
    );
  }

  /// v0.61 Data ya mtandao: how much data the shop's phones use.
  Widget _dataTile() => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            leading: const Icon(Icons.data_usage_rounded, color: sGood),
            title: const T('Data ya mtandao', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const T('Simu hii na kila kifaa hutumia kiasi gani'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DataUseScreen(session: widget.session))),
          ),
        ),
      );

  static const _icons = {
    'signin': Icons.key_rounded, 'void': Icons.undo_rounded, 'discount': Icons.percent_rounded, 'price': Icons.sell_outlined,
    'stock': Icons.inventory_2_outlined, 'delete': Icons.delete_outline_rounded, 'delivery': Icons.local_shipping_outlined,
    'expense': Icons.payments_outlined, 'offline': Icons.wifi_off_rounded,
  };

  List<Widget> _activity() {
    final a = _act;
    final items = ((a?['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final counts = ((a?['counts'] as Map?) ?? const {}).cast<String, dynamic>();
    final kinds = ((a?['kinds'] as Map?) ?? const {}).cast<String, dynamic>();
    final shown = _kind.isEmpty ? items : items.where((i) => i['kind'] == _kind).toList();
    return [
      sHeading(tr('Nani alifanya nini'),
          trailing: TextButton.icon(onPressed: _pickDay, icon: const Icon(Icons.calendar_today_rounded, size: 16), label: Text('${_day.day}/${_day.month}/${_day.year}'))),
      if (a == null)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
      else ...[
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _chip('', '${tr('Zote')} ${items.length}'),
            for (final k in kinds.keys) if (asInt(counts[k]) > 0) _chip(k, '${kinds[k]} ${asInt(counts[k])}'),
          ]),
        ),
        const SizedBox(height: 8),
        sCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            if (shown.isEmpty) Padding(padding: const EdgeInsets.all(14), child: Text(tr('Hakuna shughuli siku hii.'), style: const TextStyle(color: sMuted))),
            for (final i in shown)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF3F1)))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 44,
                    child: Text(_time(i['at']), style: const TextStyle(fontSize: 12, color: sMuted, fontFeatures: [FontFeature.tabularFigures()])),
                  ),
                  Icon(_icons[i['kind']] ?? Icons.circle_outlined, size: 18,
                      color: i['tone'] == 'bad' ? sBad : (i['tone'] == 'warn' ? sWarn : sDeep)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(TextSpan(style: const TextStyle(fontSize: 13, color: sInk, height: 1.3), children: [
                      TextSpan(text: '${i['who'] ?? '—'} ', style: const TextStyle(fontWeight: FontWeight.w800)),
                      TextSpan(text: '${i['text']}'),
                    ])),
                  ),
                  if (i['amount'] != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text(groupDigits(asInt(i['amount'])), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                ]),
              ),
          ]),
        ),
      ],
    ];
  }

  Widget _chip(String kind, String label) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label),
          selected: _kind == kind,
          showCheckmark: false,
          onSelected: (_) => setState(() => _kind = kind),
        ),
      );

  String _time(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    return d == null ? '' : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}
