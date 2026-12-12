import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/loader.dart';
import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/format.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/session.dart';
import '../../core/units.dart';
import 'deletions_screen.dart';
import '../../models/product.dart';
import 'units_editor_screen.dart';
import '../../core/i18n.dart';
import '../../core/product_photo.dart';
import '../../core/barcode_tools.dart';
import '../../core/net_image.dart';
import 'shop_labels.dart';
import 'stores_screen.dart';

/// One product: what's on the shelf, how it's sold, its batches, and every
/// change to its stock (who, when, why). Owner only.
///
/// The history answers "where did the 20 tablets go?": it is read from the
/// stock ledger, which can only be added to, never edited.
class ProductStockScreen extends StatefulWidget {
  const ProductStockScreen({super.key, required this.session, required this.productId, required this.name});

  final Session session;
  final int productId;
  final String name;

  @override
  State<ProductStockScreen> createState() => _ProductStockScreenState();
}

class _ProductStockScreenState extends State<ProductStockScreen> {
  Map<String, dynamic>? _p;
  String? _error;
  Map<String, dynamic>? _codes; // v0.48.5: its barcodes, and the ones removed

  ApiClient get _api => widget.session.api;
  bool _can(String p) => widget.session.user!.can(p);

  List<ProductUnit> get _units =>
      (((_p ?? const {})['units'] as List?) ?? const []).cast<Map<String, dynamic>>().map(ProductUnit.fromJson).toList();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final p = await _api.get('stock/${widget.productId}') as Map<String, dynamic>;
      if (_categories.isEmpty) {
        try {
          _categories = ((await _api.get('product-categories') as Map<String, dynamic>)['categories'] as List).cast<Map<String, dynamic>>();
        } on ApiException {
          // The name just shows "…".
        }
      }
      if (mounted) setState(() => _p = p);
      _loadCodes();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _loadCodes() async {
    try {
      final c = await _api.get('products/${widget.productId}/barcodes') as Map<String, dynamic>;
      if (mounted) setState(() => _codes = c);
    } on ApiException {
      // An older server: the card just doesn't show.
    }
  }

  /// Scan a box: which pack is the code printed on, then link (or move it here).
  Future<void> _addCode() async {
    final code = await scanOneCode(context, title: tr('Skani barcode ya :name', {'name': widget.name}));
    if (code == null || !mounted) return;
    final units = _units;
    String? unit;
    if (units.length > 1) {
      unit = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(tr('Barcode :c imechapishwa kwenye nini?', {'c': code}), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            for (final u in units)
              ListTile(leading: const Icon(Icons.inventory_2_outlined), title: Text(unitLabel(u.name)), onTap: () => Navigator.of(sheet).pop(u.name)),
            ListTile(leading: const Icon(Icons.help_outline_rounded), title: const T('Sijui'), onTap: () => Navigator.of(sheet).pop('')),
          ]),
        ),
      );
      if (unit == null || !mounted) return;
    }
    final ok = await linkOrMoveBarcode(context,
        api: _api, code: code, productId: widget.productId, productName: widget.name, unitName: unit == null || unit.isEmpty ? null : unit);
    if (ok) _loadCodes();
  }

  /// v0.61 No barcode from the factory: the shop's own number, then stickers.
  Future<void> _makeShopCode() async {
    final units = _units..sort((a, b) => a.baseQuantity.compareTo(b.baseQuantity));
    final unit = await pickLabelUnit(context, units, widget.name);
    if (unit == null || !mounted) return;
    final c = await makeShopCode(context, api: _api, productId: widget.productId, unit: unit.isEmpty ? null : unit);
    if (c == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Namba ya duka: :n. Andika :d kwenye Uza, au skani lebo.', {'n': c['label'], 'd': c['number']}))));
    _loadCodes();
    await _printLabels(c['unit_name'] as String?);
  }

  Future<void> _printLabels(String? unit) async {
    final units = _units;
    final onHand = asInt((_p ?? const {})['on_hand']);
    final pack = units.where((u) => u.name == unit).map((u) => u.baseQuantity).firstOrNull ?? 1;
    await printShopLabels(context, api: _api, title: tr('Lebo za :name', {'name': widget.name}), items: [
      {'product_id': widget.productId, 'name': widget.name, 'unit_name': unit, 'show_unit': units.length > 1, 'count': (onHand / (pack < 1 ? 1 : pack)).ceil().clamp(1, 48)},
    ]);
    _loadCodes();
  }

  Future<void> _removeCode(Map<String, dynamic> b) async {
    final reason = await askText(context,
        title: tr('Ondoa barcode :c?', {'c': '${b['code']}'}),
        message: tr('Ikiskaniwa tena, app itauliza ni bidhaa gani. Itabaki kwenye kumbukumbu.'),
        label: tr('Sababu (si lazima)'),
        danger: true,
        confirm: tr('Ondoa'));
    if (reason == null) return;
    try {
      final r = await _api.delete('products/${widget.productId}/barcodes/${b['id']}', {if (reason.trim().isNotEmpty) 'reason': reason.trim()}) as Map<String, dynamic>;
      _toast('${r['message'] ?? tr('Imeondolewa.')}');
      _loadCodes();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  void _toast(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? dangerRed : null));
  }

  // ------------------------------------------------------------------ edits

  /// Aina: which shelf the product sits on (the till's shelves, the report's categories).
  List<Map<String, dynamic>> _categories = [];

  Future<void> _editCategory() async {
    if (_categories.isEmpty) {
      try {
        final r = await _api.get('product-categories') as Map<String, dynamic>;
        _categories = (r['categories'] as List).cast<Map<String, dynamic>>();
      } on ApiException catch (e) {
        return _toast(e.message, error: true);
      }
    }
    if (!mounted) return;
    final current = _p!['category_id'];
    final picked = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: T('Aina ya bidhaa', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          for (final c in _categories)
            ListTile(
              title: Text('${c['name']}'),
              trailing: current == c['id'] ? const Icon(Icons.check_circle, color: brandGreen) : null,
              onTap: () => Navigator.of(sheet).pop(c['id']),
            ),
          ListTile(
            title: const T('Haijapangwa'),
            trailing: current == null ? const Icon(Icons.check_circle, color: brandGreen) : null,
            onTap: () => Navigator.of(sheet).pop(0),
          ),
        ]),
      ),
    );
    if (picked == null) return;
    try {
      await _api.patch('products/${widget.productId}', {'category_id': picked == 0 ? null : picked});
      _toast(tr('Aina imewekwa.'));
      _load();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  /// v0.57.4 Directions at the till: the shop's rules, or always / never for this product.
  Future<void> _editDose() async {
    final current = _p?['dose_mode'] as String?;
    final auto = _p?['takes_dose'] == true;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: T('Maelekezo ya matumizi kaunta', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: T('Kawaida: dawa (kwa Aina, aina ya dawa au vipimo kama kidonge, chupa, ml, tone) zinaonyesha "Jinsi ya kutumia". Badilisha hapa kwa bidhaa ambayo kanuni zimeikosea.',
                style: const TextStyle(fontSize: 12.5, color: mutedText)),
          ),
          for (final (v, label) in [
            ('', tr('Kawaida (:a)', {'a': auto && current == null ? tr('inaonyesha') : (current == null ? tr('haionyeshi') : tr('kanuni za duka'))})),
            ('yes', tr('Onyesha daima')),
            ('no', tr('Usionyeshe')),
          ])
            ListTile(
              title: Text(label),
              trailing: (current ?? '') == v ? const Icon(Icons.check_circle, color: brandGreen) : null,
              onTap: () => Navigator.of(sheet).pop(v),
            ),
        ]),
      ),
    );
    if (picked == null) return;
    try {
      await _api.patch('products/${widget.productId}', {'dose_mode': picked.isEmpty ? null : picked});
      _toast(tr('Imehifadhiwa.'));
      _load();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  static String _rxName(String c) => switch (c) {
        'prescription' => tr('Inahitaji cheti'),
        'controlled' => tr('Inadhibitiwa (lazima)'),
        _ => tr('Haihitaji'),
      };

  /// v0.57 none / prescription / controlled: what the till asks for when it's sold.
  Future<void> _editRx() async {
    final current = '${_p?['rx_class'] ?? 'none'}';
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: T('Cheti cha daktari', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: T('Inahitaji cheti: kaunta inauliza cheti, au sababu ya kuuza bila. Inadhibitiwa: haiuzwi bila daktari na namba ya cheti.',
                style: const TextStyle(fontSize: 12.5, color: mutedText)),
          ),
          for (final c in const ['none', 'prescription', 'controlled'])
            ListTile(
              title: Text(_rxName(c)),
              trailing: current == c && _p?['rx_guessed'] != true ? const Icon(Icons.check_circle, color: brandGreen) : null,
              onTap: () => Navigator.of(sheet).pop(c),
            ),
        ]),
      ),
    );
    if (picked == null) return;
    try {
      await _api.patch('products/${widget.productId}', {'rx_class': picked});
      _toast(tr('Imehifadhiwa.'));
      _load();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  String get _categoryName {
    final id = _p?['category_id'];
    final c = _categories.where((c) => c['id'] == id);
    return c.isNotEmpty ? '${c.first['name']}' : (id == null ? tr('Haijapangwa') : '…');
  }

  Future<void> _editReorderLevel() async {
    final units = _units;
    final base = units.isEmpty ? '' : unitLabel(units.first.name, 2);
    final answer = await askText(
      context,
      title: tr('Kiwango cha kuagiza'),
      message: tr('Hisa ikifika hapa au chini, bidhaa itaonekana kwenye "za kuagiza".'),
      label: tr('Idadi (:base)', {'base': base}),
      helper: units.length > 1 ? '${unitLabel(units[1].name)} 1 = ${units[1].baseQuantity} $base' : null,
      initial: '${asInt(_p!['reorder_level'])}',
      digitsOnly: true,
      required: true,
    );
    if (answer == null) return;
    try {
      await _api.patch('products/${widget.productId}', {'reorder_level': int.parse(answer)});
      _load();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  Future<void> _editUnits() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => UnitsEditorScreen(api: _api, productId: widget.productId, name: widget.name, units: _units),
    ));
    if (saved == true) _load();
  }

  /// Remove stock that isn't on the shelf any more: damaged, lost, expired,
  /// returned. Always with a reason; the owner sees it in the history.
  /// Futa: the product (all its stock) or one batch. Deleted at once by
  /// someone allowed to approve; anyone else's request waits for approval.
  Future<void> _delete({Map<String, dynamic>? batch}) async {
    final done = await askDeleteStock(
      context,
      api: _api,
      canApprove: _can(Perm.approveDeletions),
      productId: widget.productId,
      productName: widget.name,
      batch: batch,
      quantityText: batch == null ? null : describeStock(asInt(batch['quantity']), _units),
    );
    if (!done || !mounted) return;
    if (batch == null && _can(Perm.approveDeletions)) {
      Navigator.of(context).pop(true); // the product is gone from the list
    } else {
      _load();
    }
  }

  Future<void> _adjust({Map<String, dynamic>? expiredBatch}) async {
    final batches = ((_p!['batches'] as List?) ?? const []).cast<Map<String, dynamic>>();
    if (batches.isEmpty) {
      _toast(tr('Hakuna batch yenye hisa ya kurekebisha.'));
      return;
    }
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      builder: (_) => _AdjustSheet(api: _api, batches: batches, units: _units, expiredBatch: expiredBatch),
    );
    if (done == true) {
      _toast(expiredBatch != null ? tr('Imeandikwa kama hasara.') : tr('Hisa imerekebishwa.'));
      _load();
    }
  }

  // ----------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name), backgroundColor: pageBackground),
      body: _p == null
          ? Center(
              child: _error != null
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, style: const TextStyle(color: dangerRed)),
                      TextButton(onPressed: _load, child: const T('Jaribu tena')),
                    ])
                  : const AfyaLoader(),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                children: [
                  _photoCard(),
                  const SizedBox(height: 14),
                  _onHandCard(),
                  const SizedBox(height: 14),
                  _unitsCard(),
                  const SizedBox(height: 14),
                  if (_codes != null) ...[_codesCard(), const SizedBox(height: 14)],
                  _priceHistoryCard(),
                  const SizedBox(height: 14),
                  _batchesCard(),
                  const SizedBox(height: 14),
                  _historyCard(),
                  const SizedBox(height: 16),
                  if (_can(Perm.adjustStock))
                  OutlinedButton.icon(
                    onPressed: _adjust,
                    icon: const Icon(Icons.tune),
                    label: const T('Rekebisha hisa (imeharibika, imepotea…)'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: cardColor),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () => _delete(),
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: T(_can(Perm.approveDeletions) ? 'Futa bidhaa hii' : 'Omba kufuta bidhaa hii'),
                    style: TextButton.styleFrom(foregroundColor: dangerRed),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _card({required List<Widget> children}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: softCard(radius: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  /// The product's photo: tap to take or change it (v0.46.1).
  Widget _photoCard() {
    final url = _p!['photo_url'] as String?;
    final has = url != null && url.isNotEmpty;
    Future<void> edit() async {
      final r = await editProductPhoto(context, api: _api, productId: widget.productId, current: url);
      if (r != null && mounted) setState(() => _p!['photo_url'] = r.isEmpty ? null : r);
    }

    return GestureDetector(
      onTap: edit,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: has ? 200 : 92,
          color: const Color(0xFFEFF4F2),
          child: has
              ? Stack(fit: StackFit.expand, children: [
                  NetImage(url, fallback: const Center(child: Icon(Icons.broken_image_outlined))),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.photo_camera_outlined, size: 15, color: Colors.white),
                        const SizedBox(width: 5),
                        Text(tr('Badilisha'), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ])
              : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.add_a_photo_outlined, color: Color(0xFF0E3B31)),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(tr('Weka picha ya bidhaa: inaitambua haraka, na tayari kwa kuuza mtandaoni'),
                        style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF0E3B31))),
                  ),
                ]),
        ),
      ),
    );
  }

  /// Barcodes (v0.48.5): the codes that open this product at a scan. A wrong one
  /// sells the wrong medicine, so each can be removed (by whoever may).
  Widget _codesCard() {
    final list = ((_codes!['barcodes'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final removed = ((_codes!['removed'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final canAdd = _can(Perm.sell) || _can(Perm.receive);
    return _card(children: [
      Row(children: [
        const Icon(Icons.qr_code_scanner_rounded, size: 20, color: Color(0xFF0E3B31)),
        const SizedBox(width: 8),
        Expanded(child: Text(tr('Barcode · :n', {'n': list.length}), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        if (canAdd)
          TextButton.icon(onPressed: _addCode, icon: const Icon(Icons.add_rounded, size: 18), label: const T('Skani')),
      ]),
      if (list.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: T('Hakuna bado. Skani boksi lake: ikiskaniwa kaunta, bidhaa hii inafunguka yenyewe.', style: TextStyle(color: mutedText, fontSize: 13)),
        ),
      // v0.61 No barcode on the pack: the shop makes one.
      if (_codes!['can_make_code'] == true && !list.any((b) => b['number'] != null))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: OutlinedButton.icon(
            onPressed: _makeShopCode,
            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
            label: const T('Haina barcode? Tengeneza namba ya duka'),
          ),
        ),
      for (final b in list)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          decoration: BoxDecoration(color: const Color(0xFFF4F8F6), borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (b['number'] != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      decoration: BoxDecoration(color: infoSoft, borderRadius: BorderRadius.circular(99)),
                      child: Text('N-${b['number']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: infoBlue)),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text('${b['code']}',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: .5)),
                  ),
                  if (b['unit_name'] != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                      child: Text(unitLabel('${b['unit_name']}'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: brandGreen)),
                    ),
                  ],
                ]),
                Text(
                  [
                    if (b['added_by'] != null) tr('na :a', {'a': '${b['added_by']}'}),
                    if (DateTime.tryParse('${b['added_at']}') case final at?) timeAgo(at),
                  ].join(' · '),
                  style: const TextStyle(fontSize: 11.5, color: mutedText),
                ),
              ]),
            ),
            if (b['number'] != null)
              IconButton(tooltip: tr('Chapisha lebo'), onPressed: () => _printLabels(b['unit_name'] as String?), icon: const Icon(Icons.print_rounded, color: brandGreen)),
            if (b['can_remove'] == true)
              IconButton(
                tooltip: tr('Ondoa'),
                onPressed: () => _removeCode(b),
                icon: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(color: Color(0xFFFBE9E5), shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 16, color: dangerRed),
                ),
              ),
          ]),
        ),
      if (removed.isNotEmpty)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            dense: true,
            title: Text(tr('Zilizoondolewa · :n', {'n': removed.length}), style: const TextStyle(fontSize: 13, color: mutedText, fontWeight: FontWeight.w700)),
            children: [
              for (final r in removed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    const Icon(Icons.remove_circle_outline_rounded, size: 16, color: mutedText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [
                          '${r['code']}',
                          if (r['moved_to'] != null) tr('→ :p', {'p': '${r['moved_to']}'}),
                          if (r['by'] != null) '${r['by']}',
                          if (r['reason'] != null) '"${r['reason']}"',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12, color: mutedText),
                      ),
                    ),
                  ]),
                ),
            ],
          ),
        ),
    ]);
  }

  Widget _onHandCard() {
    final p = _p!;
    final units = _units;
    final onHand = asInt(p['on_hand']);
    final reorder = asInt(p['reorder_level']);
    final low = onHand <= reorder;
    final progress = reorder == 0 ? 1.0 : (onHand / (reorder * 2)).clamp(0.0, 1.0);

    return _card(children: [
      Row(children: [
        const Expanded(child: T('Iliyopo sasa', style: TextStyle(color: mutedText))),
        if (onHand == 0)
          _badge(tr('Hazipo'), dangerRed, const Color(0xFFFDE7E4))
        else if (low)
          _badge(tr('Chache · agiza'), warnAmber, const Color(0xFFFBEFD6)),
      ]),
      const SizedBox(height: 4),
      Text(describeStock(onHand, units), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
      Text('${tr('Jumla :a :on_hand', {'a': unitLabel(units.isEmpty ? '' : units.first.name, 2), 'on_hand': onHand})}'
          '${_can(Perm.viewCosts) ? tr(' · thamani :a', {'a': formatTsh(asInt(p['value_at_cost']))}) : ''}',
          style: const TextStyle(color: mutedText, fontSize: 13)),
      const SizedBox(height: 12),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: progress,
          minHeight: 8,
          backgroundColor: mintSoft,
          color: low ? const Color(0xFFE0A93B) : mintAccent,
        ),
      ),
      const SizedBox(height: 6),
      InkWell(
        onTap: _can(Perm.editPrices) ? _editReorderLevel : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(
              child: Text(tr('Kiwango cha kuagiza: :a', {'a': describeStock(reorder, units)}),
                  style: const TextStyle(fontSize: 13, color: mutedText)),
            ),
            if (_can(Perm.editPrices)) const Icon(Icons.edit_outlined, size: 18, color: mutedText),
          ]),
        ),
      ),
      InkWell(
        onTap: _can(Perm.editPrices) ? _editCategory : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(tr('Aina: :a', {'a': _categoryName}), style: const TextStyle(fontSize: 13, color: mutedText))),
            if (_can(Perm.editPrices)) const Icon(Icons.edit_outlined, size: 18, color: mutedText),
          ]),
        ),
      ),
      // v0.57 does it need a doctor's prescription?
      InkWell(
        onTap: _can(Perm.editPrices) ? _editRx : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(
              child: Text(
                '${tr('Cheti cha daktari: :a', {'a': _rxName('${_p?['rx_class'] ?? 'none'}')})}${_p?['rx_guessed'] == true ? ' · ${tr('kisio, thibitisha')}' : ''}',
                style: TextStyle(fontSize: 13, color: _p?['rx_guessed'] == true ? warnAmber : mutedText),
              ),
            ),
            if (_can(Perm.editPrices)) const Icon(Icons.edit_outlined, size: 18, color: mutedText),
          ]),
        ),
      ),
      // v0.57.4 does the till offer directions for it?
      if (_p?['takes_dose'] != null)
        InkWell(
          onTap: _can(Perm.editPrices) ? _editDose : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(
                child: Text(
                  tr('Jinsi ya kutumia kaunta: :a', {'a': _p?['takes_dose'] == true ? tr('inaonyesha') : tr('haionyeshi')}) +
                      (_p?['dose_mode'] != null ? ' · ${tr('umechagua')}' : ''),
                  style: const TextStyle(fontSize: 13, color: mutedText),
                ),
              ),
              if (_can(Perm.editPrices)) const Icon(Icons.edit_outlined, size: 18, color: mutedText),
            ]),
          ),
        ),
    ]);
  }

  Widget _badge(String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w800)),
      );

  Widget _unitsCard() {
    final units = _units;
    final lastCost = _p!['last_unit_cost'];
    return _card(children: [
      Row(children: [
        const Expanded(child: T('Vipimo na bei', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
        if (_can(Perm.editPrices))
          TextButton.icon(onPressed: _editUnits, icon: const Icon(Icons.edit_outlined, size: 18), label: const T('Badilisha')),
      ]),
      // Selling price against buying price, per unit. The cost is the last
      // delivery's cost × the unit's size; a red margin means selling at a loss.
      for (final raw in ((_p!['units'] as List?) ?? const []).cast<Map<String, dynamic>>())
        Builder(builder: (_) {
          final u = ProductUnit.fromJson(raw);
          final margin = raw['margin_percent'] as int?;
          final losing = margin != null && margin <= 0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(
                child: Text(
                  u.baseQuantity == 1
                      ? unitLabel(u.name)
                      : '${unitLabel(u.name)} (${unitLabel(units.first.name, u.baseQuantity)} ${u.baseQuantity})',
                  style: const TextStyle(color: mutedText),
                ),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(formatTsh(u.price), style: const TextStyle(fontWeight: FontWeight.w800)),
                if (margin != null)
                  Text(
                    losing ? tr('Hasara! gharama :a', {'a': formatCost(asCost(raw['cost']))}) : tr('Faida :margin% · gharama :a', {'margin': margin, 'a': formatCost(asCost(raw['cost']))}),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: losing ? dangerRed : brandGreen),
                  ),
              ]),
            ]),
          );
        }),
      if (lastCost != null) ...[
        const Divider(height: 20),
        Row(children: [
          const Expanded(child: T('Bei ya kununua (mwisho)', style: TextStyle(color: mutedText))),
          Text('${formatTsh(asInt(lastCost))} / ${unitLabel(units.isEmpty ? '' : units.first.name)}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
      ],
    ]);
  }

  /// Every selling-price change, newest first: when, by whom, from what to what.
  Widget _priceHistoryCard() {
    final history = ((_p!['price_history'] as List?) ?? const []).cast<Map<String, dynamic>>();
    if (history.isEmpty) return const SizedBox.shrink();
    return _card(children: [
      const T('Historia ya bei', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      for (final h in history.take(8))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(unitLabel('${h['unit']}'), style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(_whenWho(h), style: const TextStyle(fontSize: 12, color: mutedText)),
              ]),
            ),
            Text(_priceChange(h), style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        ),
    ]);
  }

  String _whenWho(Map<String, dynamic> h) {
    final at = parseDate(h['at']);
    final when = at == null ? '' : swahiliDate(at.toLocal());
    return h['user'] == null ? tr(':when · bei ya kuanzia', {'when': when}) : '$when · ${h['user']}';
  }

  String _priceChange(Map<String, dynamic> h) {
    final old = h['old_price'];
    final now = h['new_price'];
    if (old == null) return formatTsh(asInt(now));
    if (now == null) return tr('kimeondolewa');
    final diff = asInt(now) - asInt(old);
    final pct = asInt(old) == 0 ? 0 : (diff * 100 / asInt(old)).round();
    return '${formatTsh(asInt(old))} → ${formatTsh(asInt(now))} (${pct >= 0 ? '+' : ''}$pct%)';
  }

  Widget _batchesCard() {
    final units = _units;
    final batches = ((_p!['batches'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return _card(children: [
      const T('Batch', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      const T('Inayoisha kwanza inauzwa kwanza', style: TextStyle(fontSize: 12, color: mutedText)),
      // v0.63 a branch with stores: how much is where (the counter sells first).
      if (batches.any((b) => b['store_name'] != null)) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in _byStore(batches).entries)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: const Color(0xFFEEF5F1), borderRadius: BorderRadius.circular(99)),
              child: Text('${e.key}: ${describeStock(e.value, units)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: brandGreen)),
            ),
        ]),
        // v0.63.1 Hamisha: between the stores of this branch (whoever receives or counts).
        if (_can(Perm.receive) || _can(Perm.adjustStock) || _can(Perm.countStock))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                final ok = await moveBetweenStores(context, api: widget.session.api, productId: widget.productId, name: '${_p!['name']}', units: units);
                if (ok && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Imehamishwa.'))));
                  _load();
                }
              },
              icon: const Icon(Icons.swap_horiz_rounded),
              label: Text(tr('Hamisha')),
            ),
          ),
      ],
      if (batches.isEmpty)
        const Padding(padding: EdgeInsets.only(top: 12), child: T('Hakuna batch yenye hisa.', style: TextStyle(color: mutedText))),
      for (var i = 0; i < batches.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
              border: i == batches.length - 1 ? null : const Border(bottom: BorderSide(color: Color(0xFFE3EDE8)))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('${batches[i]['batch_number']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  if (batches[i]['selling_now'] == true) ...[
                    const SizedBox(width: 6),
                    _badge(tr('inauzwa sasa'), brandGreen, const Color(0xFFDDF3EA)),
                  ],
                ]),
                Text([_expiryText(batches[i]), if (batches[i]['store_name'] != null) '${batches[i]['store_name']}'].join(' · '),
                    style: TextStyle(fontSize: 12, color: batches[i]['is_expired'] == true ? dangerRed : mutedText)),
                // Expired: one tap to write it off, everything filled in.
                if (batches[i]['is_expired'] == true && _can(Perm.adjustStock))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(
                      onPressed: () => _adjust(expiredBatch: batches[i]),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const T('Andika kama hasara'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: dangerRed,
                        side: const BorderSide(color: dangerRed),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
              ]),
            ),
            Text(describeStock(asInt(batches[i]['quantity']), units),
                style: TextStyle(fontWeight: FontWeight.w800, color: batches[i]['is_expired'] == true ? dangerRed : null)),
            // A batch recorded by mistake: deleted with approval.
            IconButton(
              tooltip: tr('Futa batch hii'),
              onPressed: () => _delete(batch: batches[i]),
              icon: const Icon(Icons.delete_outline, color: mutedText),
            ),
          ]),
        ),
    ]);
  }

  /// Sellable stock per store name, in the order the stores come.
  Map<String, int> _byStore(List<Map<String, dynamic>> batches) {
    final out = <String, int>{};
    for (final b in batches) {
      if (b['is_expired'] == true) continue;
      final name = '${b['store_name'] ?? tr('Kaunta')}';
      out[name] = (out[name] ?? 0) + asInt(b['quantity']);
    }
    return out;
  }

  String _expiryText(Map<String, dynamic> b) {
    final d = parseDate(b['expiry_date']);
    final days = asInt(b['days_left']);
    final date = d == null ? '' : '${d.month.toString().padLeft(2, '0')}/${d.year}';
    if (b['is_expired'] == true) return tr('Imeisha muda :date · haiuzwi', {'date': date});
    return days <= 90 ? tr('Inaisha :date · siku :days', {'date': date, 'days': days}) : tr('Inaisha :date', {'date': date});
  }

  static const _types = {
    'purchase': ('Mzigo umepokelewa', '+'),
    'sale': ('Mauzo', '−'),
    'void': ('Mauzo yamefutwa (yamerudi)', '+'),
    'adjustment': ('Marekebisho', '!'),
    'expired': ('Imeisha muda', '!'),
    'return_to_supplier': ('Imerudishwa kwa msambazaji', '!'),
    'deleted': ('Imefutwa', '!'),
    'transfer_out': ('Imehamishiwa duka jingine', '−'),
    'transfer_in': ('Imetoka duka jingine', '+'),
    'transfer_return': ('Uhamisho umerudi', '+'),
  };

  Widget _historyCard() {
    final units = _units;
    final history = ((_p!['history'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return _card(children: [
      const T('Historia', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      if (history.isEmpty)
        const Padding(padding: EdgeInsets.only(top: 12), child: T('Bado hakuna mabadiliko.', style: TextStyle(color: mutedText))),
      for (var i = 0; i < history.length; i++) _historyRow(history[i], units, last: i == history.length - 1),
    ]);
  }

  Widget _historyRow(Map<String, dynamic> h, List<ProductUnit> units, {required bool last}) {
    final (label, sign) = _types[h['type']] ?? ('${h['type']}', '!');
    final qty = asInt(h['quantity']);
    final at = parseDate(h['at']);
    final (Color ink, Color tint) = sign == '+'
        ? (brandGreen, const Color(0xFFDDF3EA))
        : sign == '−'
            ? (dangerRed, const Color(0xFFFDE7E4))
            : (warnAmber, const Color(0xFFFBEFD6));
    final note = '${h['note'] ?? ''}'.trim();
    final when = at == null ? '' : '${swahiliDate(at.toLocal())} ${formatTime(at)}';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0xFFE3EDE8)))),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
          child: Text(sign, style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(note.isEmpty ? tr(label) : '${tr(label)}: $note',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text('$when · ${h['user'] ?? ''}${h['batch_number'] != null ? ' · ${h['batch_number']}' : ''}',
                style: const TextStyle(fontSize: 12, color: mutedText)),
          ]),
        ),
        Text('${qty > 0 ? '+' : '−'}${describeStock(qty.abs(), units)}',
            style: TextStyle(fontWeight: FontWeight.w800, color: ink)),
      ]),
    );
  }
}

/// Change one batch's stock, with a reason: remove (damaged, lost, expired,
/// returned) or, v0.66.8, add (found more when counting, a count that was wrong),
/// the same as the web's + / −.
class _AdjustSheet extends StatefulWidget {
  const _AdjustSheet({required this.api, required this.batches, required this.units, this.expiredBatch});

  final ApiClient api;
  final List<Map<String, dynamic>> batches;
  final List<ProductUnit> units;

  /// "Andika kama hasara": open on this batch, reason "Imeisha muda",
  /// the whole quantity filled in. The person only checks and saves.
  final Map<String, dynamic>? expiredBatch;

  @override
  State<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends State<_AdjustSheet> {
  static const _reasons = [
    ('adjustment', 'Imeharibika'),
    ('adjustment', 'Imepotea'),
    ('expired', 'Imeisha muda'),
    ('return_to_supplier', 'Imerudishwa kwa msambazaji'),
  ];
  static const _addReasons = [
    ('adjustment', 'Nimekuta zaidi nilipohesabu'),
    ('adjustment', 'Hesabu ya awali ilikosewa'),
  ];

  /// v0.66.8 false = remove (−), true = add (+).
  bool _add = false;
  int _addReason = 0;

  late Map<String, dynamic> _batch = widget.batches.firstWhere(
    (b) => b['id'] == widget.expiredBatch?['id'],
    orElse: () => widget.batches.first,
  );
  late int _reason = widget.expiredBatch != null ? 2 : 0;
  late final _qty = TextEditingController(
    text: widget.expiredBatch != null ? '${asInt(widget.expiredBatch!['quantity'])}' : '',
  );
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final n = int.tryParse(_qty.text.trim()) ?? 0;
    if (n <= 0) {
      setState(() => _error = _add ? tr('Weka idadi ya kuongeza.') : tr('Weka idadi ya kuondoa.'));
      return;
    }
    if (!_add && n > asInt(_batch['quantity'])) {
      setState(() => _error = tr('Batch hii ina :a tu.', {'a': asInt(_batch['quantity'])}));
      return;
    }
    final (type, label) = _add ? _addReasons[_addReason] : _reasons[_reason];
    final extra = _note.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.post('batches/${_batch['id']}/adjust', {
        'delta': _add ? n : -n,
        'type': type,
        'note': extra.isEmpty ? label : '$label: $extra',
      });
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.units.isEmpty ? '' : unitLabel(widget.units.first.name, 2);
    return Padding(
      // Lift the sheet above the keyboard.
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.expiredBatch != null ? tr('Andika kama hasara') : tr('Rekebisha hisa'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          if (widget.expiredBatch != null)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: T('Dawa iliyoisha muda haiuzwi. Ukihifadhi, inatoka kwenye hisa na kuonekana kama hasara kwenye historia.',
                  style: TextStyle(fontSize: 13, color: mutedText)),
            ),
          const SizedBox(height: 12),
          const T('Batch', style: TextStyle(color: mutedText, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final b in widget.batches)
              ChoiceChip(
                label: Text('${b['batch_number']} · ${describeStock(asInt(b['quantity']), widget.units)}'),
                selected: identical(b, _batch),
                showCheckmark: false,
                onSelected: (_) => setState(() => _batch = b),
              ),
          ]),
          const SizedBox(height: 12),
          // v0.66.8 − or +, like the web. A batch that expired can only go out.
          if (widget.expiredBatch == null) ...[
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, icon: const Icon(Icons.remove_rounded), label: Text(tr('Punguza'))),
                ButtonSegment(value: true, icon: const Icon(Icons.add_rounded), label: Text(tr('Ongeza'))),
              ],
              selected: {_add},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() {
                _add = v.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (_add)
              for (var i = 0; i < _addReasons.length; i++)
                ChoiceChip(
                  label: Text(tr(_addReasons[i].$2)),
                  selected: _addReason == i,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _addReason = i),
                )
            else
              for (var i = 0; i < _reasons.length; i++)
                ChoiceChip(
                  label: Text(tr(_reasons[i].$2)),
                  selected: _reason == i,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _reason = i),
                ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _qty,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: _add ? tr('Idadi ya kuongeza (:base)', {'base': base}) : tr('Idadi ya kuondoa (:base)', {'base': base}),
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          TextField(controller: _note, decoration: InputDecoration(labelText: tr('Maelezo zaidi (si lazima)'))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(_saving ? tr('Inahifadhi…') : (_add ? tr('Ongeza kwenye hisa') : tr('Ondoa kwenye hisa'))),
          ),
        ],
      ),
    );
  }
}
