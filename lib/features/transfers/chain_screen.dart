import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../../core/units.dart';
import '../../models/product.dart';
import '../insights/insight_parts.dart';

/// v0.60 "Maduka yote": every shop an owner owns, side by side.
///
/// A one-shop owner asks "how did I do today?"; an owner of branches asks
/// "which branch needs me now?". So: everything added up first, then a card
/// per branch with what is wrong there (an amber edge when it has gone quiet),
/// then where one branch can feed another instead of ordering from a supplier.
/// The giving branch is only asked for what it holds beyond a month of its own
/// sales, so nobody is left short. The receiving branch still confirms it
/// arrived, as in Uhamisho.
class ChainScreen extends StatefulWidget {
  const ChainScreen({super.key, required this.session});

  final Session session;

  @override
  State<ChainScreen> createState() => _ChainScreenState();
}

/// One colour per branch, the same everywhere on the screen (and on the web).
const branchColors = [Color(0xFF1B7F64), Color(0xFF7FC8A9), Color(0xFF3B6E8F), Color(0xFFC9A227), Color(0xFF8E6CC9), Color(0xFFC2412D)];

class _ChainScreenState extends State<ChainScreen> {
  String _period = UiMemory.get('chain.period', 'leo');
  int _tick = 0;
  bool _busy = false;

  ApiClient get _api => widget.session.api;

  String get _than => switch (_period) {
        'wiki' => tr('kuliko wiki iliyopita'),
        'mwezi' => tr('kuliko mwezi uliopita'),
        _ => tr('kuliko jana muda huu'),
      };

  Map<int, Color> _colors(List branches) => {
        for (var i = 0; i < branches.length; i++) asInt((branches[i] as Map)['pharmacy_id']): branchColors[i % branchColors.length],
      };

  Future<void> _open(Map b) async {
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.session.switchShop(asInt(b['user_id']));
      nav.popUntil((r) => r.isFirst);
      messenger.showSnackBar(SnackBar(content: Text(tr('Sasa uko :shop.', {'shop': b['name']}))));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _transfer(Map s) async {
    final units = ((s['units'] as List?) ?? const []).map((u) => ProductUnit.fromJson((u as Map).cast<String, dynamic>())).toList()
      ..sort((a, b) => a.baseQuantity.compareTo(b.baseQuantity));
    final qty = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _TransferSheet(suggestion: s, units: units),
    );
    if (qty == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await _api.post('chain/transfers', {
        'from_pharmacy_id': s['from_pharmacy_id'],
        'to_pharmacy_id': s['to_pharmacy_id'],
        'product_id': s['from_product_id'],
        'quantity': qty,
      });
      messenger.showSnackBar(SnackBar(content: Text(tr('Uhamisho umetumwa. :to watathibitisha wakiupokea.', {'to': s['to_name']}))));
      if (mounted) setState(() => _tick++);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(backgroundColor: kBg, title: const T('Maduka yote', style: TextStyle(fontWeight: FontWeight.w800))),
      body: CachedJson(
        api: _api,
        path: 'chain',
        query: {'kipindi': _period},
        refreshTick: _tick,
        skeleton: ListView(padding: const EdgeInsets.all(16), children: const [CardSkeleton(height: 220), SizedBox(height: 12), CardSkeleton(), SizedBox(height: 12), CardSkeleton()]),
        builder: (context, d, reload) {
          final branches = (d['branches'] as List?) ?? const [];
          final colors = _colors(branches);
          final t = (d['totals'] as Map?) ?? const {};
          final sugg = (d['suggestions'] as List?) ?? const [];
          final top = (d['top'] as List?) ?? const [];
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
              Text(tr('Matawi :n · wewe ni mmiliki', {'n': asInt(t['branches'])}), style: const TextStyle(color: kMuted, fontSize: 13)),
              const SizedBox(height: 10),
              SlidingSegments<String>(
                values: const ['leo', 'wiki', 'mwezi'],
                labels: [tr('Leo'), tr('Wiki hii'), tr('Mwezi huu')],
                selected: _period,
                height: 40,
                fontSize: 13,
                onChanged: (v) {
                  setState(() => _period = v);
                  UiMemory.set('chain.period', v);
                },
              ),
              const SizedBox(height: 12),
              Appear(child: _hero(t, branches, colors)),
              const SizedBox(height: 18),
              const T('Kila tawi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk)),
              const SizedBox(height: 8),
              for (final b in branches) _branch((b as Map), colors[asInt(b['pharmacy_id'])]!),
              const SizedBox(height: 8),
              _suggestions(sugg),
              const SizedBox(height: 12),
              _tiles(t),
              const SizedBox(height: 12),
              if (top.isNotEmpty) _top(top, branches, colors),
            ]),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------ hero

  Widget _hero(Map t, List branches, Map<int, Color> colors) {
    final total = asInt(t['sales']);
    final title = switch (_period) { 'wiki' => tr('Mauzo ya wiki hii'), 'mwezi' => tr('Mauzo ya mwezi huu'), _ => tr('Mauzo ya leo') };
    Widget stat(String label, int v) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: Color(0xFFB7D3C9))),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(groupDigits(v), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: kDeep, borderRadius: BorderRadius.circular(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$title · ${tr('maduka yote')}', style: const TextStyle(fontSize: 13, color: Color(0xFFB7D3C9))),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: CountUp(value: total, format: formatTsh, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -0.5)),
        ),
        const SizedBox(height: 6),
        Align(alignment: Alignment.centerLeft, child: DeltaBadge(delta: t['delta'] as num?, than: _than, onDark: true)),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 10,
            child: total == 0
                ? Container(color: Colors.white.withValues(alpha: .12))
                : Row(children: [
                    for (final b in branches)
                      if (asInt((b as Map)['sales']) > 0)
                        Expanded(flex: asInt(b['sales']), child: Container(margin: const EdgeInsets.only(right: 2), color: colors[asInt(b['pharmacy_id'])])),
                  ]),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 14, runSpacing: 6, children: [
          for (final b in branches)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(color: colors[asInt((b as Map)['pharmacy_id'])], borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 6),
              Text('${b['name']} ', style: const TextStyle(fontSize: 12, color: Color(0xFFB7D3C9))),
              Text('${_pct(b['share'])}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
            ]),
        ]),
        const SizedBox(height: 16),
        Container(height: 1, color: Colors.white.withValues(alpha: .1)),
        const SizedBox(height: 14),
        Row(children: [
          stat(tr('Faida'), asInt(t['profit'])),
          stat(tr('Idadi ya mauzo'), asInt(t['count'])),
          stat(tr('Matumizi'), asInt(t['expenses'])),
        ]),
      ]),
    );
  }

  static String _pct(dynamic v) {
    final n = (v as num?) ?? 0;
    return n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);
  }

  // ------------------------------------------------------------ branches

  String _lastSale(Map b) {
    final h = b['hours_since_sale'] as num?;
    if (h == null) return tr('Hakuna mauzo bado');
    if (h < 1) return tr('Mauzo ya mwisho: sasa hivi');
    if (h < 24) return tr('Mauzo ya mwisho: saa :n zilizopita', {'n': h.toInt()});
    return tr('Mauzo ya mwisho: siku :n zilizopita', {'n': h.toInt() ~/ 24});
  }

  Widget _chip(String text, Color bg, Color fg, [IconData? icon]) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
        ]),
      );

  Widget _branch(Map b, Color color) {
    final quiet = b['quiet'] == true;
    final current = b['current'] == true;
    final chips = <Widget>[
      if (asInt(b['out']) > 0) _chip(tr('Zimeisha :n', {'n': asInt(b['out'])}), dangerSoft, dangerRed, Icons.remove_shopping_cart_outlined),
      if (asInt(b['expiring']) > 0) _chip(tr('Muda :n', {'n': asInt(b['expiring'])}), warnSoft, warnAmber, Icons.hourglass_bottom_rounded),
      if (asInt(b['debts']) > 0) _chip(tr('Madeni :a', {'a': groupDigits(asInt(b['debts']))}), infoSoft, infoBlue, Icons.account_balance_wallet_outlined),
      if (asInt(b['offline_waiting']) > 0) _chip(tr('Bila mtandao :n', {'n': asInt(b['offline_waiting'])}), warnSoft, warnAmber, Icons.cloud_off_rounded),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: quiet ? const Color(0xFFE3A841) : Colors.transparent, width: 1.5),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${b['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk)),
              if ((b['location'] ?? '').toString().isNotEmpty)
                Text('${b['location']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kMuted)),
            ]),
          ),
          if (current) T('uko hapa', style: const TextStyle(fontSize: 12, color: brandGreen, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(formatTsh(asInt(b['sales'])), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: kInk)),
              ),
              const SizedBox(height: 4),
              DeltaBadge(delta: b['delta'] as num?),
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            T('Faida', style: const TextStyle(fontSize: 11.5, color: kMuted)),
            Text(groupDigits(asInt(b['profit'])), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kInk)),
          ]),
        ]),
        if (chips.isNotEmpty) ...[const SizedBox(height: 10), Wrap(spacing: 6, runSpacing: 6, children: chips)],
        const SizedBox(height: 10),
        Row(children: [
          Icon(quiet ? Icons.schedule_rounded : Icons.check_circle_outline_rounded, size: 15, color: quiet ? warnAmber : kMuted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(_lastSale(b), maxLines: 2, style: TextStyle(fontSize: 12, color: quiet ? warnAmber : kMuted, fontWeight: quiet ? FontWeight.w600 : FontWeight.w400)),
          ),
          if (!current)
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: _busy ? null : () => _open(b),
              child: const T('Fungua duka hili'),
            ),
        ]),
      ]),
    );
  }

  // ------------------------------------------------------------ transfers

  Widget _suggestions(List sugg) {
    return InsightCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.swap_horiz_rounded, color: brandGreen),
          const SizedBox(width: 8),
          const Expanded(child: T('Hamisha badala ya kuagiza', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk))),
        ]),
        const SizedBox(height: 4),
        const T('Tawi moja limeisha, jingine lina ziada. Tawi linalotoa linabaki na mauzo yake ya mwezi mzima.', style: TextStyle(fontSize: 12.5, color: kMuted, height: 1.4)),
        const SizedBox(height: 6),
        if (sugg.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: T('Hakuna kwa sasa: kila tawi lina kinachouzika, au hakuna tawi lenye ziada.', style: TextStyle(fontSize: 13, color: kMuted)),
          ),
        for (final raw in sugg) _suggestion((raw as Map)),
      ]),
    );
  }

  Widget _suggestion(Map s) {
    final out = s['to_out'] == true;
    final days = s['from_days'] as num?;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE6EEEA)))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s['name']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kInk)),
            const SizedBox(height: 2),
            Text(
              out ? tr(':shop imeisha', {'shop': s['to_name']}) : tr(':shop imebaki :q', {'shop': s['to_name'], 'q': s['to_on_hand_text']}),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: out ? dangerRed : warnAmber),
            ),
            Text(
              days != null
                  ? tr(':shop ina :q (siku :d za mauzo)', {'shop': s['from_name'], 'q': s['from_on_hand_text'], 'd': days.toInt()})
                  : tr(':shop ina :q', {'shop': s['from_name'], 'q': s['from_on_hand_text']}),
              style: const TextStyle(fontSize: 12, color: kMuted),
            ),
          ]),
        ),
        const SizedBox(width: 10),
        FilledButton(
          style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 14)),
          onPressed: _busy ? null : () => _transfer(s),
          child: const T('Hamisha'),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------ tiles, top

  Widget _tiles(Map t) {
    Widget tile(IconData icon, String label, int value, String? sub, Color tint) => Expanded(
          child: InsightCard(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 96),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, size: 20, color: tint),
                const SizedBox(height: 8),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kMuted)),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(tshShort(value), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: kInk))),
                if (sub != null) Text(sub, maxLines: 2, style: TextStyle(fontSize: 11.5, color: tint, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        );
    final risk = asInt(t['expiring_value']);
    final debtors = asInt(t['debtors']);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        tile(Icons.inventory_2_outlined, tr('Thamani ya hisa'), asInt(t['stock_value']), risk > 0 ? tr('Hatarini (muda): :a', {'a': groupDigits(risk)}) : null, risk > 0 ? warnAmber : brandGreen),
        const SizedBox(width: 10),
        tile(Icons.account_balance_wallet_outlined, tr('Madeni ya wateja'), asInt(t['debts']), debtors > 0 ? tr('wateja :n', {'n': debtors}) : null, infoBlue),
      ]),
    );
  }

  Widget _top(List top, List branches, Map<int, Color> colors) {
    return InsightCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(tr('Zinazouzika zaidi, maduka yote')),
        const SizedBox(height: 6),
        for (final raw in top)
          Builder(builder: (_) {
            final p = raw as Map;
            final by = (p['by'] as Map?) ?? const {};
            final width = ((p['width'] as num?) ?? 0).toDouble().clamp(4, 100) / 100;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '${p['name']}', style: const TextStyle(fontWeight: FontWeight.w600, color: kInk)),
                        TextSpan(text: ' · ${asInt(p['qty'])} ${unitLabel('${p['unit'] ?? ''}', asInt(p['qty']))}', style: const TextStyle(fontSize: 12, color: kMuted)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Text(groupDigits(asInt(p['total'])), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kInk)),
                ]),
                const SizedBox(height: 6),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: width,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: SizedBox(
                      height: 5,
                      child: Row(children: [
                        for (final b in branches)
                          if (asInt(by['${(b as Map)['pharmacy_id']}']) > 0)
                            Expanded(flex: asInt(by['${b['pharmacy_id']}']), child: Container(color: colors[asInt(b['pharmacy_id'])])),
                      ]),
                    ),
                  ),
                ),
              ]),
            );
          }),
      ]),
    );
  }
}

/// How much to move: the suggestion, or less (never more than the giver can spare).
class _TransferSheet extends StatefulWidget {
  const _TransferSheet({required this.suggestion, required this.units});

  final Map suggestion;
  final List<ProductUnit> units;

  @override
  State<_TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<_TransferSheet> {
  late final int _max = asInt(widget.suggestion['quantity']);
  late int _qty = _max;

  /// Steps in the first pack bigger than one (kadi), else one by one.
  int get _step {
    final packs = widget.units.where((u) => u.baseQuantity > 1).toList();
    return packs.isEmpty ? 1 : packs.first.baseQuantity;
  }

  void _by(int d) {
    tick();
    setState(() => _qty = (_qty + d).clamp(1, _max));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.suggestion;
    final text = widget.units.isEmpty ? '$_qty' : describeStock(_qty, widget.units);
    Widget round(IconData i, VoidCallback? f) => IconButton.filledTonal(onPressed: f, icon: Icon(i));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD5DFDA), borderRadius: BorderRadius.circular(99)))),
          const SizedBox(height: 16),
          Text('${s['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: kInk)),
          const SizedBox(height: 4),
          Row(children: [
            Flexible(child: Text('${s['from_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontWeight: FontWeight.w600))),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward_rounded, size: 16, color: brandGreen)),
            Flexible(child: Text('${s['to_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kInk, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 22),
          Row(children: [
            round(Icons.remove_rounded, _qty > 1 ? () => _by(-_step) : null),
            Expanded(
              child: Column(children: [
                Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kInk)),
                if (_qty < _max) Text(tr('Iliyopendekezwa: :q', {'q': '${s['quantity_text']}'}), style: const TextStyle(fontSize: 12, color: kMuted)),
              ]),
            ),
            round(Icons.add_rounded, _qty < _max ? () => _by(_step) : null),
          ]),
          const SizedBox(height: 18),
          Text(tr(':to watathibitisha wakizipokea. Zinahamishwa kwa bei ya kununua.', {'to': s['to_name']}), style: const TextStyle(fontSize: 12.5, color: kMuted, height: 1.4)),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.of(context).pop(_qty),
            child: Text(tr('Hamisha :q', {'q': text})),
          ),
        ]),
      ),
    );
  }
}
