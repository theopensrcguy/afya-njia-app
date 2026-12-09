import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/barcode_tools.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/loader.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../../core/units.dart';
import '../../models/product.dart';

/// v0.61 Namba za duka: a product that came with no barcode (pamba, glovu,
/// paracetamol repacked in envelopes) gets the shop's next number, "N-17", and a
/// real EAN-13 in the range every scanner knows is a shop's own ("20…").
/// Print stickers, stick one on each pack, and it scans like anything else;
/// at Uza, typing 17 finds it too.
///
/// Labels are a page on the server (A4 sticker sheets or a 50 × 30 label
/// printer) that opens in the phone's browser: Print, or Save as PDF and
/// send it on WhatsApp. No PDF package on the phone.

/// Give a product its shop code ([unit]: the pack the sticker goes on). Returns {id, code, number, label, unit_name}.
Future<Map<String, dynamic>?> makeShopCode(BuildContext context, {required ApiClient api, required int productId, String? unit}) async {
  try {
    return (await api.post('products/$productId/shop-code', {'unit_name': ?unit}) as Map).cast<String, dynamic>();
  } on ApiException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  }
}

/// Which pack the sticker goes on, when the product has more than one unit.
Future<String?> pickLabelUnit(BuildContext context, List<ProductUnit> units, String productName) async {
  if (units.length <= 1) return units.isEmpty ? '' : units.first.name;
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(tr('Lebo ya :name itabandikwa kwenye nini?', {'name': productName}), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: T('Ikiskaniwa, inauza kipimo hicho kwa bei yake.', style: TextStyle(fontSize: 13, color: mutedText)),
        ),
        for (final u in units)
          ListTile(
            leading: const Icon(Icons.inventory_2_outlined),
            title: Text(unitLabel(u.name)),
            subtitle: u.baseQuantity > 1 ? Text('${u.baseQuantity} · TSh ${groupDigits(u.price)}') : Text('TSh ${groupDigits(u.price)}'),
            onTap: () => Navigator.of(sheet).pop(u.name),
          ),
      ]),
    ),
  );
}

/// How many, which paper, price or not, then open the sheet in the browser.
Future<void> printShopLabels(BuildContext context, {required ApiClient api, required List<Map<String, dynamic>> items, String? title}) async {
  final r = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _PrintSheet(items: items, title: title),
  );
  if (r == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final res = (await api.post('shop-codes/print', r) as Map).cast<String, dynamic>();
    final ok = await launchUrl(Uri.parse('${res['url']}'), mode: LaunchMode.externalApplication);
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(tr('Haikufunguka kwenye simu hii.'))));
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

class _PrintSheet extends StatefulWidget {
  const _PrintSheet({required this.items, this.title});

  final List<Map<String, dynamic>> items;
  final String? title;

  @override
  State<_PrintSheet> createState() => _PrintSheetState();
}

class _PrintSheetState extends State<_PrintSheet> {
  String _size = UiMemory.get('labels.size', 'a4-3x8');
  bool _price = true;
  late final List<int> _counts = [for (final i in widget.items) asInt(i['count']).clamp(1, 500)];

  static const _per = {'a4-3x8': 24, 'a4-4x10': 40, 'roll-50x30': 0};

  int get _total => _counts.fold(0, (a, b) => a + b);

  @override
  Widget build(BuildContext context) {
    final pages = _per[_size]! > 0 ? (_total / _per[_size]!).ceil() : 0;
    Widget size(String v, String label, String sub) {
      final on = _size == v;
      return Pressable(
        onTap: () {
          setState(() => _size = v);
          UiMemory.set('labels.size', v);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: on ? primarySoft : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? brandGreen : const Color(0xFFDCE6E1), width: on ? 1.6 : 1),
          ),
          child: Row(children: [
            Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: on ? brandGreen : mutedText, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(sub, style: const TextStyle(fontSize: 12, color: mutedText)),
              ]),
            ),
          ]),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD5DFDA), borderRadius: BorderRadius.circular(99)))),
            const SizedBox(height: 14),
            Text(widget.title ?? tr('Chapisha lebo'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            for (var i = 0; i < widget.items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      '${widget.items[i]['name'] ?? ''}${widget.items[i]['unit_name'] != null && widget.items[i]['show_unit'] == true ? ' · ${unitLabel('${widget.items[i]['unit_name']}')}' : ''}',
                      maxLines: 2,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                  _Stepper(
                    value: _counts[i],
                    onChanged: (v) => setState(() => _counts[i] = v),
                  ),
                ]),
              ),
            const SizedBox(height: 6),
            size('a4-3x8', 'A4 · 3 × 8', tr('stika 70 × 37 mm, kawaida madukani')),
            size('a4-4x10', 'A4 · 4 × 10', tr('stika ndogo 52 × 30 mm')),
            size('roll-50x30', tr('Printa ya lebo'), tr('roli 50 × 30 mm, moja moja')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _price,
              onChanged: (v) => setState(() => _price = v),
              title: const T('Onyesha bei kwenye lebo'),
              subtitle: const T('Bei ikibadilika, chapisha lebo mpya'),
            ),
            const SizedBox(height: 6),
            Text(
              [tr('Lebo :n', {'n': groupDigits(_total)}), if (pages > 0) tr('kurasa :n', {'n': pages})].join(' · '),
              textAlign: TextAlign.center,
              style: const TextStyle(color: mutedText, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () => Navigator.of(context).pop({
                'items': [
                  for (var i = 0; i < widget.items.length; i++)
                    {'product_id': widget.items[i]['product_id'], 'unit_name': widget.items[i]['unit_name'], 'count': _counts[i]},
                ],
                'size': _size,
                'price': _price,
                'shop': true,
              }),
              icon: const Icon(Icons.print_rounded),
              label: const T('Fungua lebo (chapisha / PDF)'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget b(IconData i, int d) => SizedBox(
          width: 36,
          height: 36,
          child: IconButton.filledTonal(
            padding: EdgeInsets.zero,
            onPressed: (value + d) < 1 || (value + d) > 500
                ? null
                : () {
                    tick();
                    onChanged(value + d);
                  },
            icon: Icon(i, size: 18),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      b(Icons.remove_rounded, value > 24 ? -12 : -1),
      SizedBox(width: 44, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
      b(Icons.add_rounded, value >= 24 ? 12 : 1),
    ]);
  }
}

/// Hisa → Lebo: every product with no factory barcode, its shop numbers, and
/// stickers for the ones ticked (the web's Hisa → Lebo, on the phone).
class ShopLabelsScreen extends StatefulWidget {
  const ShopLabelsScreen({super.key, required this.session});

  final Session session;

  @override
  State<ShopLabelsScreen> createState() => _ShopLabelsScreenState();
}

class _ShopLabelsScreenState extends State<ShopLabelsScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  String _q = '';
  final _picked = <int>{};

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = (await _api.get('shop-codes') as Map).cast<String, dynamic>();
      if (mounted) setState(() => _rows = ((r['products'] as List?) ?? const []).cast<Map<String, dynamic>>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<ProductUnit> _units(Map p) =>
      ((p['units'] as List?) ?? const []).map((u) => ProductUnit.fromJson((u as Map).cast<String, dynamic>())).toList()
        ..sort((a, b) => a.baseQuantity.compareTo(b.baseQuantity));

  /// The server's guess for that pack: one sticker per pack on the shelf (at most 48);
  /// loose tablets or drops get 1, for the jar or the shelf.
  int _guess(Map p, String? unit) {
    final s = (p['suggest'] as Map?) ?? const {};
    return asInt(s[unit] ?? 1).clamp(1, 500);
  }

  /// The box has a factory barcode after all: scan it, link it, and the product leaves this list.
  Future<void> _link(Map<String, dynamic> p) async {
    final code = await scanOneCode(context, title: tr('Skani barcode ya :name', {'name': '${p['name']}'}));
    if (code == null || !mounted) return;
    final units = _units(p);
    String? unit;
    if (units.length > 1) {
      unit = await pickLabelUnit(context, units, '${p['name']}');
      if (unit == null || !mounted) return;
    }
    final ok = await linkOrMoveBarcode(context, api: _api, code: code, productId: asInt(p['id']), productName: '${p['name']}', unitName: unit);
    if (ok) _load();
  }

  Future<void> _print() async {
    final rows = _rows!.where((p) => _picked.contains(asInt(p['id']))).toList();
    final items = <Map<String, dynamic>>[];
    for (final p in rows) {
      final codes = ((p['codes'] as List?) ?? const []).cast<Map>();
      final units = _units(p);
      String? unit = codes.isNotEmpty ? codes.first['unit_name'] as String? : p['label_unit'] as String?;
      if (unit == null && units.length > 1) {
        unit = await pickLabelUnit(context, units, '${p['name']}');
        if (unit == null || !mounted) return;
      }
      items.add({'product_id': p['id'], 'name': p['name'], 'unit_name': unit, 'show_unit': units.length > 1, 'count': _guess(p, unit)});
    }
    if (!mounted) return;
    await printShopLabels(context, api: _api, items: items, title: tr('Lebo za bidhaa :n', {'n': items.length}));
    if (mounted) {
      setState(_picked.clear);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = (_rows ?? const <Map<String, dynamic>>[]).where((p) => _q.isEmpty || '${p['name']}'.toLowerCase().contains(_q)).toList();
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(backgroundColor: pageBackground, title: const T('Lebo za bidhaa', style: TextStyle(fontWeight: FontWeight.w800))),
      bottomNavigationBar: _picked.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _print,
                  icon: const Icon(Icons.print_rounded),
                  label: Text(tr('Chapisha lebo za bidhaa :n', {'n': _picked.length})),
                ),
              ),
            ),
      body: _rows == null
          ? Center(child: _error != null ? Text(_error!, style: const TextStyle(color: dangerRed)) : const AfyaLoader())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                const T('Bidhaa zisizo na barcode ya kiwanda. Zipe namba ya duka, chapisha lebo, bandika: kisha zinaskaniwa, au unaandika namba kwenye Uza.',
                    style: TextStyle(color: mutedText, height: 1.4)),
                const SizedBox(height: 10),
                // v0.61.2 most medicines do have a factory barcode: link it first.
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: warnSoft, borderRadius: BorderRadius.circular(14)),
                  child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.lightbulb_outline_rounded, size: 18, color: warnAmber),
                    SizedBox(width: 8),
                    Expanded(
                      child: T('Kwanza angalia boksi: dawa nyingi zina barcode ya kiwanda ambayo bado haijaunganishwa. Gusa skana kwenye mstari wake na uiskani. Namba ya duka ni kwa zisizo na barcode kabisa.',
                          style: TextStyle(fontSize: 12.5, color: warnAmber, height: 1.4)),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: InputDecoration(
                    hintText: tr('Tafuta'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 10),
                if (rows.isEmpty)
                  const Padding(padding: EdgeInsets.all(20), child: T('Kila bidhaa ina barcode yake. Hakuna cha kufanya hapa.', textAlign: TextAlign.center, style: TextStyle(color: mutedText))),
                for (final p in rows) _row(p),
              ]),
            ),
    );
  }

  Widget _row(Map<String, dynamic> p) {
    final id = asInt(p['id']);
    final on = _picked.contains(id);
    final codes = ((p['codes'] as List?) ?? const []).cast<Map>();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? brandGreen : Colors.transparent, width: 1.5)),
      child: CheckboxListTile(
        value: on,
        onChanged: (v) => setState(() => v == true ? _picked.add(id) : _picked.remove(id)),
        controlAffinity: ListTileControlAffinity.leading,
        secondary: codes.isEmpty
            ? IconButton(tooltip: tr('Ina barcode? Iskani'), onPressed: () => _link(p), icon: const Icon(Icons.qr_code_scanner_rounded, color: brandGreen))
            : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('${p['on_hand_text']}', style: const TextStyle(fontSize: 12.5, color: mutedText)),
            if (codes.isEmpty)
              const T('Haina barcode', style: TextStyle(fontSize: 12.5, color: warnAmber, fontWeight: FontWeight.w700))
            else
              for (final c in codes)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: infoSoft, borderRadius: BorderRadius.circular(99)),
                  child: Text('${c['label'] ?? c['code']}${_units(p).length > 1 && c['unit_name'] != null ? ' · ${unitLabel('${c['unit_name']}')}' : ''}',
                      style: const TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.w700, color: infoBlue)),
                ),
          ]),
        ),
      ),
    );
  }
}
