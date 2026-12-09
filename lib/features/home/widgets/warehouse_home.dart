import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../../../core/brand.dart';
import '../../../core/format.dart';
import '../../../core/i18n.dart';
import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../../core/session.dart';
import '../../../core/smooth.dart';
import '../../purchases/receive_screen.dart';
import '../../transfers/transfers_screen.dart';

/// v0.63.1 Home for the business ghala: no Uza, no sales or profit. What a
/// warehouse does is receive deliveries, answer the branches and send.
class WarehouseHome extends StatefulWidget {
  const WarehouseHome({super.key, required this.session, required this.refreshTick, required this.onOpen, this.hidden = false});

  final Session session;
  final int refreshTick;
  final bool hidden;
  final Future<void> Function(Widget screen) onOpen;

  @override
  State<WarehouseHome> createState() => _WarehouseHomeState();
}

class _WarehouseHomeState extends State<WarehouseHome> {
  Map<String, dynamic>? _d;
  String? _error;

  ApiClient get _api => widget.session.api;
  bool _can(String p) => widget.session.user!.can(p);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(WarehouseHome old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  Future<void> _load() async {
    try {
      final d = (await _api.get('warehouse') as Map).cast<String, dynamic>();
      if (mounted) setState(() => (_d = d, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  String _tsh(int n) => widget.hidden ? tr('TSh ••••••') : formatTsh(n);

  Widget _tile(String value, String label) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 12.5, color: mutedText)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!, textAlign: TextAlign.center)),
      );
    }
    final asks = ((d['requests'] as List?) ?? const []).cast<Map>();
    final costs = _can(Perm.viewCosts);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: const Color(0xFF5B4A2E), borderRadius: BorderRadius.circular(26)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tr('Hisa ghalani'), style: const TextStyle(fontSize: 13, color: Color(0xFFE6D8BE)))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(99)),
              child: Text(tr('ghala · haliuzi'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(costs ? _tsh(asInt(d['stock_value'])) : tr('bidhaa :n', {'n': asInt(d['products'])}),
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Color(0xFFFBF6EC))),
          const SizedBox(height: 6),
          Text(tr('bidhaa :n · :e zinakaribia muda', {'n': asInt(d['products']), 'e': asInt(d['expiring'])}),
              style: const TextStyle(fontSize: 12.5, color: Color(0xFFE6D8BE))),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: asks.isEmpty ? Colors.transparent : const Color(0xFFE9C46A), width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(tr('Matawi yanaomba'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
            if (asks.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: warnSoft, borderRadius: BorderRadius.circular(99)),
                child: Text('${asks.length}', style: const TextStyle(color: warnAmber, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
          ]),
          const SizedBox(height: 6),
          if (asks.isEmpty) T('Hakuna ombi linalosubiri.', style: const TextStyle(fontSize: 13, color: mutedText)),
          for (final r in asks.take(4))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '${r['shop']} · ', style: const TextStyle(fontWeight: FontWeight.w800)),
                TextSpan(text: ((r['lines'] as List?) ?? const []).join(', ')),
              ]), style: const TextStyle(fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          if (asks.isNotEmpty) ...[
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => widget.onOpen(TransfersScreen(session: widget.session)),
              child: Text(tr('Angalia na tuma')),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          _tile('${asInt(d['in_transit'])}', tr('Zinasafiri kwenda matawi')),
          if (costs) _tile(_tsh(asInt(d['out_this_month'])), tr('Imetoka mwezi huu')),
          _tile('${asInt(d['pending_deliveries'])}', tr('Mzigo unasubiri kuthibitishwa')),
          _tile('${asInt(d['expiring'])}', tr('Zinaisha ndani ya siku 90')),
        ],
      ),
      const SizedBox(height: 14),
      Row(children: [
        if (_can(Perm.receive))
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () {
                tick();
                widget.onOpen(ReceiveScreen(session: widget.session));
              },
              icon: const Icon(Icons.local_shipping_outlined),
              label: Text(tr('Pokea mzigo')),
            ),
          ),
        if (_can(Perm.receive)) const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => widget.onOpen(TransfersScreen(session: widget.session)),
            icon: const Icon(Icons.swap_horiz_rounded),
            label: Text(tr('Tuma kwa tawi')),
          ),
        ),
      ]),
    ]);
  }
}
