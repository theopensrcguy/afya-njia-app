import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/loader.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';

/// v0.63 Stoo: the places stock sits inside this branch.
///
/// A shop starts with one, its counter ("Kaunta"). A branch with a back room
/// or an upstairs store adds it here; then receiving asks where the goods
/// went, counting goes one store at a time, and "Jaza kaunta" lists what the
/// counter is low on while a back store has it.
///
/// Selling takes from the counter first and only then from a reserve, so a
/// sale is never refused for stock the branch has. The licence belongs to the
/// branch, never to a store.
class StoresScreen extends StatefulWidget {
  const StoresScreen({super.key, required this.session});

  final Session session;

  @override
  State<StoresScreen> createState() => _StoresScreenState();
}

class _StoresScreenState extends State<StoresScreen> {
  Map<String, dynamic>? _d;
  String? _error;
  final _skip = <int>{};
  final _qty = <int, int>{};
  bool _moving = false;

  ApiClient get _api => widget.session.api;
  bool get _costs => widget.session.user!.can(Perm.viewCosts);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = (await _api.get('stores') as Map).cast<String, dynamic>();
      if (mounted) {
        setState(() {
          _d = r;
          _error = null;
          _skip.clear();
          _qty.clear();
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _say(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? dangerRed : null));
  }

  List<Map<String, dynamic>> get _stores => ((_d?['stores'] as List?) ?? const []).map((s) => (s as Map).cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get _refill => ((_d?['refill'] as List?) ?? const []).map((s) => (s as Map).cast<String, dynamic>()).toList();

  Future<String?> _pickKind(String current) => pickOne<String>(context,
      title: tr('Aina'),
      selected: current,
      options: [
        PickOption('reserve', tr('Akiba (haiuzi, inahifadhi)')),
        PickOption('sell', tr('Inauzwa (kaunta nyingine)')),
      ]);

  Future<void> _add() async {
    final name = await askText(context,
        title: tr('Ongeza stoo'),
        message: tr('Chumba cha nyuma, juu au ghorofa: mahali hisa ya tawi hili inakaa. Leseni inabaki ya tawi.'),
        label: tr('Jina'),
        initial: tr('Stoo ya nyuma'),
        confirm: tr('Endelea'),
        required: true);
    if (name == null || name.isEmpty || !mounted) return;
    final kind = await _pickKind('reserve');
    if (kind == null) return;
    try {
      await _api.post('stores', {'name': name, 'kind': kind});
      tick();
      _say(tr('Stoo imeongezwa. Ukiingiza mzigo, utachagua umeingia wapi.'));
      _load();
    } on ApiException catch (e) {
      _say(e.message, error: true);
    }
  }

  Future<void> _edit(Map<String, dynamic> s) async {
    final what = await pickOne<String>(context, title: '${s['name']}', selected: '', options: [
      PickOption('name', tr('Badili jina')),
      PickOption('kind', tr('Badili aina')),
      PickOption('remove', tr('Ondoa stoo'), sub: tr('Inawezekana ikiwa tupu tu. Historia yake inabaki.')),
    ]);
    if (what == null || !mounted) return;
    try {
      if (what == 'name') {
        final name = await askText(context, title: tr('Badili jina'), label: tr('Jina'), initial: '${s['name']}', confirm: tr('Hifadhi'), required: true);
        if (name == null || name.isEmpty) return;
        await _api.patch('stores/${s['id']}', {'name': name});
      } else if (what == 'kind') {
        final kind = await _pickKind('${s['kind']}');
        if (kind == null) return;
        await _api.patch('stores/${s['id']}', {'kind': kind});
      } else {
        final ok = await confirmDialog(context,
            title: tr('Ondoa :name?', {'name': '${s['name']}'}), message: tr('Historia yake inabaki.'), confirm: tr('Ondoa'), danger: true);
        if (ok != true) return;
        await _api.delete('stores/${s['id']}');
      }
      tick();
      _load();
    } on ApiException catch (e) {
      _say(e.message, error: true);
    }
  }

  Future<void> _changeQty(Map<String, dynamic> r) async {
    final id = asInt(r['product_id']);
    final v = await askText(context,
        title: '${r['name']}',
        message: tr(':store ina :q', {'store': '${r['from_name']}', 'q': '${r['reserve_text']}'}),
        label: tr('Leta (vipimo vidogo)'),
        initial: '${_qty[id] ?? asInt(r['quantity'])}',
        digitsOnly: true,
        confirm: tr('Sawa'),
        required: true);
    final n = int.tryParse(v ?? '');
    if (n == null || n < 1) return;
    setState(() => _qty[id] = n.clamp(1, asInt(r['reserve'])));
  }

  Future<void> _moveAll() async {
    final byFrom = <String, List<Map<String, int>>>{};
    for (final r in _refill) {
      final id = asInt(r['product_id']);
      if (_skip.contains(id)) continue;
      byFrom.putIfAbsent('${r['from_key']}', () => []).add({'product_id': id, 'quantity': _qty[id] ?? asInt(r['quantity'])});
    }
    if (byFrom.isEmpty) return;
    setState(() => _moving = true);
    try {
      for (final e in byFrom.entries) {
        await _api.post('stores/move', {'from': e.key, 'to': 'default', 'items': e.value});
      }
      tick();
      _say(tr('Imehamishwa kwenda kaunta.'));
      await _load();
    } on ApiException catch (e) {
      _say(e.message, error: true);
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final has = d?['has_stores'] == true;
    final refill = _refill;
    final picked = refill.where((r) => !_skip.contains(asInt(r['product_id']))).length;
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(
        backgroundColor: pageBackground,
        title: const T('Stoo za tawi hili', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (d?['can_manage'] == true && d?['warehouse'] != true)
            TextButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: Text(tr('Stoo'))),
        ],
      ),
      bottomNavigationBar: picked == 0 || d?['can_move'] != true
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _moving ? null : _moveAll,
                  icon: _moving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.move_down_rounded),
                  label: Text(tr('Hamisha kwenda kaunta (:n)', {'n': picked})),
                ),
              ),
            ),
      body: d == null
          ? Center(child: _error != null ? Text(_error!, style: const TextStyle(color: dangerRed)) : const AfyaLoader())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                T(
                    has
                        ? 'Kaunta ndiyo inauza. Stoo ya akiba inahifadhi; ikiisha kaunta, mauzo yanachukua akiba pia. Leseni ni ya tawi, si ya stoo.'
                        : 'Duka lako lina sehemu moja: kaunta. Ukiwa na chumba cha nyuma au juu, kiongeze hapa ili ujue kilicho wapi.',
                    style: const TextStyle(color: mutedText, height: 1.4)),
                const SizedBox(height: 12),
                for (final s in _stores) _storeCard(s),
                if (has && d['can_move'] == true) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    const T('Jaza kaunta', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 8),
                    if (refill.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: warnSoft, borderRadius: BorderRadius.circular(99)),
                        child: Text('${refill.length}', style: const TextStyle(color: warnAmber, fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                  ]),
                  const SizedBox(height: 4),
                  T(refill.isEmpty ? 'Kaunta iko sawa. Hakuna cha kuleta sasa.' : 'Kaunta imepungua, stoo ya akiba inazo. Gusa idadi kuibadili.',
                      style: const TextStyle(color: mutedText, fontSize: 13)),
                  const SizedBox(height: 8),
                  for (final r in refill) _refillRow(r),
                ],
              ]),
            ),
    );
  }

  Widget _storeCard(Map<String, dynamic> s) {
    final sells = s['kind'] == 'sell';
    final mine = s['default'] != true && _d?['can_manage'] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: sells ? Colors.white : const Color(0xFFFBF8F1), borderRadius: BorderRadius.circular(18)),
      child: ListTile(
        onTap: mine ? () => _edit(s) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: CircleAvatar(
          backgroundColor: sells ? const Color(0xFFE6F2EC) : const Color(0xFFF1E8D6),
          child: Icon(sells ? Icons.storefront_rounded : Icons.inventory_2_rounded, color: sells ? brandGreen : const Color(0xFF6B5428)),
        ),
        title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
          [sells ? tr('inauzwa') : tr('akiba'), tr('bidhaa :n', {'n': asInt(s['products'])}), if (_costs) formatTsh(asInt(s['value']))].join(' · '),
          style: const TextStyle(fontSize: 12.5, color: mutedText),
        ),
        trailing: mine ? const Icon(Icons.more_horiz_rounded, color: mutedText) : null,
      ),
    );
  }

  Widget _refillRow(Map<String, dynamic> r) {
    final id = asInt(r['product_id']);
    final on = !_skip.contains(id);
    final q = _qty[id] ?? asInt(r['quantity']);
    final counter = r['counter_text'];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? brandGreen : Colors.transparent, width: 1.5)),
      child: CheckboxListTile(
        value: on,
        onChanged: (v) => setState(() => v == true ? _skip.remove(id) : _skip.add(id)),
        controlAffinity: ListTileControlAffinity.leading,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
          '${counter == null ? tr('Kaunta: imeisha') : tr('Kaunta: :q', {'q': '$counter'})} · ${tr(':store ina :q', {'store': '${r['from_name']}', 'q': '${r['reserve_text']}'})}',
          style: const TextStyle(fontSize: 12.5, color: mutedText),
        ),
        secondary: Pressable(
          onTap: () => _changeQty(r),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFEEF5F1), borderRadius: BorderRadius.circular(12)),
            child: Text(groupDigits(q), style: const TextStyle(fontWeight: FontWeight.w800, color: brandGreen)),
          ),
        ),
      ),
    );
  }
}
