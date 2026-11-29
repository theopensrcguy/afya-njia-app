import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/money.dart';
import '../../core/units.dart';
import '../../models/product.dart';
import 'cart.dart';
import 'sell_unit.dart';
import '../../core/i18n.dart';
import '../../core/barcode_tools.dart';
import '../../core/offline_sales.dart';

/// Scan at the counter, with the phone's own camera.
///
/// It stays open: scan, pick the unit (already chosen for you), add, scan the
/// next. The basket total shows at the top; "Maliza" goes back to pay.
///
/// An unknown code is asked about ONCE ("Ni bidhaa gani?") and then every
/// phone in the shop knows it. Nobody ever sits down to "enter barcodes".
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.api, required this.cart});

  final ApiClient api;
  final Cart cart;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController(formats: const [
    BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE,
    BarcodeFormat.code128, BarcodeFormat.code39, BarcodeFormat.dataMatrix, BarcodeFormat.qrCode,
  ]);

  bool _busy = false; // a sheet is open or a lookup is running: ignore the camera
  String? _lastCode;
  DateTime _lastAt = DateTime(2000);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy || capture.barcodes.isEmpty) return;
    final code = capture.barcodes.first.rawValue?.trim();
    if (code == null || code.isEmpty) return;
    // The camera sees the same box many times a second: once per 2 seconds.
    if (code == _lastCode && DateTime.now().difference(_lastAt) < const Duration(seconds: 2)) return;
    _lastCode = code;
    _lastAt = DateTime.now();
    _busy = true;
    HapticFeedback.mediumImpact();
    try {
      final res = await widget.api.get('products/barcode/$code') as Map<String, dynamic>;
      if (!mounted) return;
      await _sellSheet(Product.fromJson(res), printedOn: res['barcode_unit'] as String?, usual: res['usual_unit'] as String?, code: code);
    } on ApiException catch (e) {
      if (!mounted) return;
      // v0.56: no network: the phone's own copy of the shop's barcodes.
      final local = (e.code == 'offline' || e.code == 'timeout') ? OfflineSales.instance.byBarcode(code) : null;
      if (local != null) {
        await _sellSheet(local.$1, printedOn: local.$2, code: code);
      } else if (e.code == 'unknown_barcode') {
        await _teach(code);
      } else {
        _toast(e.message, error: true);
      }
    } finally {
      _lastAt = DateTime.now(); // don't re-read the same box right after the sheet closes
      _busy = false;
    }
  }

  /// Known product: the unit is pre-chosen, the count is 1. Usually one tap.
  Future<void> _sellSheet(Product p, {String? printedOn, String? usual, String? code}) async {
    var unit = pickSellUnit(p, usual: usual, printedOn: printedOn);
    var qty = 1;
    var wrong = false; // "Si bidhaa hii?": the code was linked to the wrong product
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final max = Cart.maxOf(p, unit);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                Text(tr('Iliyopo: :a', {'a': describeStock(p.onHand, p.units)}), style: const TextStyle(color: mutedText)),
                const SizedBox(height: 14),
                if (p.units.length > 1) ...[
                  const T('Unauza nini?', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    for (final u in p.units)
                      ChoiceChip(
                        label: Text('${unitLabel(u.name)} · ${formatTsh(u.price)}'),
                        selected: u.sameAs(unit),
                        showCheckmark: false,
                        selectedColor: brandGreen,
                        labelStyle: TextStyle(color: u.sameAs(unit) ? Colors.white : inkColor, fontWeight: FontWeight.w700),
                        onSelected: (_) => setSheet(() {
                          unit = u;
                          qty = qty.clamp(1, Cart.maxOf(p, u).clamp(1, 1 << 30));
                        }),
                      ),
                  ]),
                  const SizedBox(height: 12),
                ],
                Row(children: [
                  const Expanded(child: T('Idadi', style: TextStyle(fontWeight: FontWeight.w800))),
                  IconButton.filledTonal(onPressed: qty > 1 ? () => setSheet(() => qty--) : null, icon: const Icon(Icons.remove)),
                  SizedBox(width: 48, child: Text('$qty', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                  IconButton.filled(onPressed: qty < max ? () => setSheet(() => qty++) : null, icon: const Icon(Icons.add)),
                ]),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: max < 1
                      ? null
                      : () => Navigator.of(sheet).pop(widget.cart.addIn(p, unit, qty)),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  child: Text(max < 1
                      ? tr('Hisa haitoshi')
                      : tr('Ongeza :qty :a · :b', {'qty': qty, 'a': unitLabel(unit.name, qty), 'b': formatTsh(qty * unit.price)})),
                ),
                // A wrong link sells the wrong medicine at every scan: fix it right here (v0.48.5).
                if (code != null)
                  TextButton.icon(
                    onPressed: () {
                      wrong = true;
                      Navigator.of(sheet).pop();
                    },
                    icon: const Icon(Icons.report_gmailerrorred_rounded, size: 18),
                    label: const T('Si bidhaa hii? Rekebisha barcode'),
                    style: TextButton.styleFrom(foregroundColor: dangerRed),
                  ),
              ]),
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    if (wrong && code != null) return _fixWrong(code, p);
    if (added == true) {
      _toast('✓ ${p.name}: $qty ${unitLabel(unit.name, qty)}');
    } else if (added == false) {
      _toast(tr('Hisa haitoshi: :name.', {'name': p.name}), error: true);
    }
  }

  /// The code opened the wrong product: pick the right one, and the code moves there.
  Future<void> _fixWrong(String code, Product wrongOne) async {
    final picked = await showModalBottomSheet<(Product, String?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      builder: (_) => _TeachSheet(api: widget.api, code: code, wrongName: wrongOne.name),
    );
    if (picked == null || !mounted) return;
    final (product, printedOn) = picked;
    if (product.id == wrongOne.id) return;
    try {
      await widget.api.post('barcodes/move', {'code': code, 'product_id': product.id, 'unit_name': ?printedOn});
      if (!mounted) return;
      _toast(tr('Barcode sasa ni ya :name.', {'name': product.name}));
      await _sellSheet(product, printedOn: printedOn, code: code);
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  /// Unknown code: which product is it? Asked once, remembered for every phone.
  Future<void> _teach(String code) async {
    final picked = await showModalBottomSheet<(Product, String?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      builder: (_) => _TeachSheet(api: widget.api, code: code),
    );
    if (picked == null || !mounted) return;
    final (product, printedOn) = picked;
    // Another phone may have linked it meanwhile: linkOrMoveBarcode says whose, and offers to move it.
    final ok = await linkOrMoveBarcode(context, api: widget.api, code: code, productId: product.id, productName: product.name, unitName: printedOn);
    if (ok && mounted) await _sellSheet(product, printedOn: printedOn, code: code);
  }

  void _toast(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        backgroundColor: error ? dangerRed : null,
        duration: const Duration(milliseconds: 1600),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: ListenableBuilder(
          listenable: widget.cart,
          builder: (context, _) => Text(
            widget.cart.isEmpty ? tr('Skani barcode') : tr('Kikapu · :item_count · :a', {'item_count': widget.cart.itemCount, 'a': formatTsh(widget.cart.total)}),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        actions: [
          IconButton(tooltip: tr('Tochi'), onPressed: () => _controller.toggleTorch(), icon: const Icon(Icons.flashlight_on_outlined)),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const T('Maliza', style: TextStyle(color: Colors.white))),
        ],
      ),
      body: Stack(children: [
        MobileScanner(controller: _controller, onDetect: _onDetect),
        // The aiming frame.
        Center(
          child: Container(
            width: 280,
            height: 170,
            decoration: BoxDecoration(border: Border.all(color: mintAccent, width: 3), borderRadius: BorderRadius.circular(22)),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 40,
          child: Text(
            tr('Elekeza kwenye barcode: inasoma yenyewe.\nSkrini nyeusi? Ruhusu kamera: Settings › Afya Njia.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
        ),
      ]),
    );
  }
}

/// "Ni bidhaa gani?": search the shop's products, pick one, and say what the
/// code is printed on (the box, the strip...). Returns (product, unit name).
class _TeachSheet extends StatefulWidget {
  const _TeachSheet({required this.api, required this.code, this.wrongName});

  final ApiClient api;
  final String code;

  /// Fixing a wrong link (v0.48.5): the product it opened by mistake.
  final String? wrongName;

  @override
  State<_TeachSheet> createState() => _TeachSheetState();
}

class _TeachSheetState extends State<_TeachSheet> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Product> _results = [];
  Product? _product;
  String? _printedOn;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _search(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (q.trim().length < 2) return;
      try {
        final data = await widget.api.get('products', query: {'q': q.trim()}) as List;
        if (mounted && q == _q.text) setState(() => _results = data.map((e) => Product.fromJson(e as Map<String, dynamic>)).toList());
      } on ApiException {
        // keep the old list
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _product;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          T(widget.wrongName == null ? 'BARCODE MPYA' : 'REKEBISHA BARCODE',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: warnAmber, letterSpacing: 0.4)),
          T(widget.wrongName == null ? 'Ni bidhaa gani?' : 'Ni bidhaa gani hasa?', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(
            widget.wrongName == null
                ? tr('Chagua mara moja tu. Ukiiskani tena itajulikana yenyewe.')
                : tr('Imefungua :a kimakosa. Chagua sahihi: barcode itahamia huko.', {'a': widget.wrongName}),
            style: const TextStyle(color: mutedText),
          ),
          const SizedBox(height: 12),
          if (p == null) ...[
            TextField(
              controller: _q,
              autofocus: true,
              onChanged: _search,
              decoration: InputDecoration(labelText: tr('Tafuta dawa'), prefixIcon: Icon(Icons.search)),
            ),
            const SizedBox(height: 8),
            for (final r in _results.take(6))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(tr('Iliyopo: :a', {'a': describeStock(r.onHand, r.units)})),
                trailing: const T('Unganisha', style: TextStyle(color: brandGreen, fontWeight: FontWeight.w800)),
                onTap: () => setState(() {
                  _product = r;
                  // Barcodes are mostly on the outer pack.
                  _printedOn = r.units.length > 1 ? r.units.last.name : r.units.first.name;
                }),
              ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: T('Haipo kabisa? Iongeze kwanza kupitia Pokea mzigo.', style: TextStyle(fontSize: 12, color: mutedText)),
            ),
          ] else ...[
            Text(p.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            const T('Barcode iko kwenye nini?', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final u in p.units)
                ChoiceChip(
                  label: Text(unitLabel(u.name)),
                  selected: _printedOn == u.name,
                  showCheckmark: false,
                  selectedColor: brandGreen,
                  labelStyle: TextStyle(color: _printedOn == u.name ? Colors.white : inkColor, fontWeight: FontWeight.w700),
                  onSelected: (_) => setState(() => _printedOn = u.name),
                ),
            ]),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => Navigator.of(context).pop((p, _printedOn)),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              child: const T('Unganisha'),
            ),
            TextButton(onPressed: () => setState(() => _product = null), child: const T('Si hii, rudi')),
          ],
        ]),
      ),
    );
  }
}
