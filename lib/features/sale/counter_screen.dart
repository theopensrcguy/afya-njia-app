import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dose_calc.dart';
import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../../core/units.dart';
import '../../models/product.dart';
import 'dose.dart';
import 'cart.dart';
import 'parked.dart';
import '../stock/stock_look.dart';
import '../../core/product_photo.dart';
import 'checkout_screen.dart';
import 'quantity_dialog.dart';
import 'scan_screen.dart';
import 'sell_unit.dart';
import '../../core/i18n.dart';
import '../../core/net_image.dart';
import '../../core/offline_sales.dart';
import '../../core/offline_banner.dart';

/// Screen 2 of the mockups: search and add to the basket.
///
/// v0.45.3: one scroll. Aina chips, the Haraka tiles and the products scroll
/// together, so the tiles never hold half the screen; once they scroll out of
/// sight a slim Haraka strip appears under the search, and its ↑ brings the
/// tiles back. The tiles can also be folded away (remembered). The basket
/// floats at the bottom; tapping it opens the checkout as a sheet over this
/// screen, which slides down again ("Endelea kuchagua") to keep adding.
class CounterScreen extends StatefulWidget {
  const CounterScreen({super.key, required this.session, this.start});

  final Session session;

  /// v0.66 from Kikokotoo cha dozi: this product in the basket, with the dose worked out.
  final ({Product product, Dose dose})? start;

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen> {
  final _cart = Cart();
  final _searchController = TextEditingController();
  Timer? _debounce;

  /// v0.66.11 saved baskets: put aside, and the one left on the screen last time.
  ParkedStore? _parked;

  /// The basket left last time, offered back by "Mauzo uliyoyaacha" until answered.
  ParkedCart? _offered;
  Timer? _saveLater;

  List<Product> _results = [];
  bool _searching = false;
  String? _searchError;

  /// The Haraka tiles: (product, the unit it usually sells in).
  List<(Product, String?)> _haraka = [];

  /// Aina (shelves): Dawa, Mama na mtoto, Vipodozi… With the search box empty,
  /// tapping one lists that shelf's products. null = Haraka + everything.
  List<Map<String, dynamic>> _shelves = [];
  int _unsorted = 0;
  String? _shelf;
  String? _part; // asubuhi | mchana | jioni

  final _scroll = ScrollController();
  final _harakaKey = GlobalKey();
  bool _strip = false; // the tiles have scrolled away: show the slim strip
  bool _harakaOpen = UiMemory.get('counter.haraka', true);

  /// v0.49: products as a list with photos (default) or as a photo grid; remembered.
  bool _grid = UiMemory.get('counter.grid', false);

  /// Photos taken right here at the counter, until the next search brings them.
  final Map<int, String?> _photos = {};

  String? _photoOf(Product p) => _photos.containsKey(p.id) ? _photos[p.id] : p.photoUrl;

  /// The same people who may photograph a product elsewhere (server: ProductPhotoController::MAY).
  bool get _mayPhoto {
    final u = widget.session.user!;
    return u.can(Perm.editPrices) || u.can(Perm.createProducts) || u.can(Perm.receive) || u.can(Perm.countStock);
  }

  Future<void> _takePhoto(Product p) async {
    final r = await editProductPhoto(context, api: widget.session.api, productId: p.id, current: _photoOf(p));
    if (r != null && mounted) setState(() => _photos[p.id] = r.isEmpty ? null : r);
  }

  /// The product's photo, or its pack drawn in its form. With no photo yet, a
  /// small camera mark: tap it and photograph the box while selling.
  Widget _thumb(Product p, double size, {double radius = 12, bool out = false}) {
    final url = _photoOf(p);
    final none = url == null || url.isEmpty;
    return ProductThumb(
      url: url,
      size: size,
      radius: radius,
      badge: none && _mayPhoto,
      onTap: none && _mayPhoto ? () => _takePhoto(p) : null,
      fallback: Container(
        decoration: BoxDecoration(
          color: out ? Colors.white : const Color(0xFFEFF4F2),
          border: out ? Border.all(color: const Color(0xFFB8C4C0)) : null,
          borderRadius: BorderRadius.circular(radius),
        ),
        alignment: Alignment.center,
        child: PackIcon(form: p.form, color: out ? const Color(0xFFB8C4C0) : const Color(0xFF0E3B31), size: size * .42, empty: out),
      ),
    );
  }

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    // Deni (credit) is a way to pay only for someone allowed to sell on credit.
    _cart.creditAllowed = widget.session.user!.can(Perm.sellOnCredit);
    // Show the catalog straight away. Wait for the first frame: setState()
    // is not allowed while the screen is still being created.
    _cart.addListener(_cartChanged);
    ParkedStore.open(widget.session.user!.id).then((store) {
      if (!mounted) return;
      setState(() {
        _parked = store;
        // Left with a basket last time, and nothing in this one yet: offer it back.
        if (_cart.isEmpty) _offered = store.left;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _search('');
      _loadHaraka();
      _loadShelves();
      DoseRules.load(_api);   // v0.66 dose by weight, also without network
      final s = widget.start;
      if (s != null && _cart.add(s.product)) {
        final m = _cart.medOf(s.product);
        if (m != null) {
          m.dose = s.dose;
          m.auto = false;
          _cart.medChanged();
        }
        _openCheckout();
      }
    });
  }

  /// What sells most at this time of day. Optional: without it the counter
  /// works as before (an older server, no sales yet, no network).
  Future<void> _loadHaraka() async {
    try {
      final res = await _api.get('products/haraka') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _part = res['part'] as String?;
        _haraka = [
          for (final e in ((res['products'] as List?) ?? const []).cast<Map<String, dynamic>>())
            (Product.fromJson(e), e['usual_unit'] as String?),
        ];
      });
    } on ApiException {
      // no tiles, nothing lost
    }
  }

  void _tapTile(Product p, String? usual) {
    if (!_cart.canEdit) {
      _showMessage(tr('Tuma mauzo yaliyopita kwanza ("Tuma tena").'), isError: true);
      return;
    }
    // Same unit as already in the basket, or the usual one.
    final unit = _cart.unitOf(p.id) ?? pickSellUnit(p, usual: usual);
    if (_cart.addIn(p, unit)) {
      HapticFeedback.selectionClick();
    } else {
      _showMessage(tr('Hisa haitoshi: :name (zilizopo :a).', {'name': p.name, 'a': describeStock(p.onHand, p.units)}), isError: true);
    }
  }

  Future<void> _openScanner() async {
    FocusScope.of(context).unfocus();
    if (!_cart.canEdit) {
      _showMessage(tr('Tuma mauzo yaliyopita kwanza ("Tuma tena").'), isError: true);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ScanScreen(api: _api, cart: _cart)));
  }

  @override
  void dispose() {
    // Anything that keeps running (timers, controllers, notifiers) must be
    // stopped when the screen closes, or it leaks memory.
    _debounce?.cancel();
    _saveLater?.cancel();
    _keepLeft();
    _cart.removeListener(_cartChanged);
    _scroll.dispose();
    _searchController.dispose();
    _cart.dispose();
    super.dispose();
  }

  /// Debounce: wait until typing pauses for 300 ms before calling the server.
  /// Typing "amoxicillin" would otherwise send 11 requests.
  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(text));
  }

  Future<void> _loadShelves() async {
    try {
      final r = await _api.get('product-categories') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _shelves = (r['categories'] as List).cast<Map<String, dynamic>>().where((c) => ((c['products'] as num?) ?? 0) > 0).toList();
        _unsorted = (r['unsorted'] as num?)?.toInt() ?? 0;
      });
    } on ApiException {
      // No shelves: the counter works as before.
    }
  }

  /// Tapping the chosen shelf again goes back to everything.
  void _pickShelf(String? id) {
    tick();
    setState(() => _shelf = _shelf == id ? null : id);
    _search('');
  }

  bool get _showHaraka => _searchController.text.trim().isEmpty && _shelf == null && _haraka.isNotEmpty;

  /// Shows the slim strip once the tiles are out of sight.
  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    final box = _harakaKey.currentContext?.findRenderObject() as RenderBox?;
    final h = (box?.hasSize ?? false) ? box!.size.height : 0.0;
    final show = _showHaraka && _harakaOpen && h > 0 && n.metrics.pixels > h + 30;
    if (show != _strip) setState(() => _strip = show);
    return false;
  }

  Widget _buildShelves() {
    final chips = <(String?, String)>[
      (null, tr('Zote')),
      for (final c in _shelves) ('${c['id']}', '${c['name']}'),
      if (_unsorted > 0) ('none', tr('Haijapangwa')),
    ];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        children: [
          for (final (id, label) in chips)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChipX(label: label, selected: _shelf == id, onTap: () => _pickShelf(id)),
            ),
        ],
      ),
    );
  }

  Future<void> _search(String query) async {
    setState(() {
      _searching = true;
      _searchError = null;
    });
    // v0.56: no network: search the phone's own copy of the shop straight away.
    if (!apiOnline.value && OfflineSales.instance.hasCatalogue) {
      _searchOffline(query);
      return;
    }
    try {
      final data = await _api.get('products', query: {
        'q': query.trim(),
        // A shelf only while the box is empty: typing searches everything.
        if (query.trim().isEmpty && _shelf != null) 'category': _shelf!,
      }) as List<dynamic>;
      if (!mounted) return;
      // Ignore late answers for an old query (the user kept typing).
      if (query != _searchController.text) return;
      setState(() => _results = data.map((e) => Product.fromJson(e as Map<String, dynamic>)).toList());
    } on ApiException catch (e) {
      if ((e.code == 'offline' || e.code == 'timeout') && OfflineSales.instance.hasCatalogue) {
        _searchOffline(query);
        return;
      }
      if (mounted) setState(() => _searchError = e.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// The phone's copy: stock is what it last knew, less what it sold offline since.
  void _searchOffline(String query) {
    if (!mounted || query != _searchController.text) return;
    final q = query.trim();
    final List<Product> found;
    if (q.isNotEmpty) {
      found = OfflineSales.instance.search(q);
    } else if (_shelf == 'none') {
      found = OfflineSales.instance.shelf(null, unsorted: true);
    } else {
      found = OfflineSales.instance.shelf(_shelf == null ? null : int.tryParse(_shelf!)).take(300).toList();
    }
    setState(() {
      _results = found;
      _searchError = null;
      _searching = false;
    });
  }

  void _addToCart(Product product) {
    if (!_cart.canEdit) {
      _showMessage(tr('Tuma mauzo yaliyopita kwanza ("Tuma tena").'), isError: true);
      return;
    }
    if (_cart.add(product)) {
      HapticFeedback.selectionClick(); // feel the tap without looking up
    } else {
      _showMessage(tr('Hisa haitoshi: :name (zilizopo :a).', {'name': product.name, 'a': describeStock(product.onHand, product.units)}), isError: true);
    }
  }

  /// Wanaouliza (v0.48): a customer asked and we had none. One tap; a phone
  /// number only if they want a call when it comes. Agiza shows it.
  Future<void> _asked({Product? product, String? name}) async {
    final what = product?.name ?? name ?? '';
    if (what.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final phone = TextEditingController();
    final who = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheet) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(sheet).bottom),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Mteja ameulizia :a', {'a': what}), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const T('Itaonekana kwenye Agiza → Wanaouliza. Akitaka apigiwe ikifika, weka namba yake.', style: TextStyle(fontSize: 13, color: mutedText)),
            const SizedBox(height: 14),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: tr('Simu ya mteja (si lazima)'), prefixIcon: const Icon(Icons.call_outlined)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: who,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: tr('Jina (si lazima)'), prefixIcon: const Icon(Icons.person_outline)),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.of(sheet).pop(true),
              icon: const Icon(Icons.campaign_outlined),
              label: const T('Andika'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            ),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final r = await _api.post('product-requests', {
        if (product != null) 'product_id': product.id else 'name': what.trim(),
        if (phone.text.trim().isNotEmpty) 'customer_phone': phone.text.trim(),
        if (who.text.trim().isNotEmpty) 'customer_name': who.text.trim(),
      }) as Map<String, dynamic>;
      if (!mounted) return;
      HapticFeedback.selectionClick();
      _showMessage(asIntOr(r['asked']) > 1
          ? tr('Imeandikwa. Wateja :n wameulizia :a.', {'n': r['asked'], 'a': what})
          : tr('Imeandikwa: :a. Itaonekana kwenye Agiza.', {'a': what}));
    } on ApiException catch (e) {
      if (mounted) _showMessage(e.message, isError: true);
    }
  }

  static int asIntOr(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  /// "Haipo? Mteja ameulizia": under results that aren't what was asked for.
  Widget _askedButton(String typed) => TextButton.icon(
        onPressed: () => _asked(name: typed),
        icon: const Icon(Icons.campaign_outlined, size: 18),
        label: Text(tr('Mteja ameulizia ":a"', {'a': typed}), maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  void _changeUnit(Product p, ProductUnit unit) {
    if (!_cart.setUnit(p.id, unit)) {
      _showMessage(tr('Hakuna :a nzima ya :name (zilizopo :b).', {'a': unitLabel(unit.name), 'name': p.name, 'b': describeStock(p.onHand, p.units)}), isError: true);
    }
  }

  Future<void> _openCheckout() async {
    FocusScope.of(context).unfocus(); // close the keyboard first
    final completed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FractionallySizedBox(
        heightFactor: .94,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          child: CheckoutScreen(api: _api, cart: _cart, canApproveCredit: widget.session.user!.can(Perm.manageCredit), asSheet: true, seller: widget.session.user),
        ),
      ),
    );
    if (!mounted) return;
    // Stock changed after a sale (or a stock error at checkout): refresh the numbers.
    if (completed == true) _searchController.clear();
    _search(_searchController.text);
    _loadHaraka(); // stock changed; tiles skip what's run out
  }

  // ------------------------------------------------------------ v0.66.11 saved baskets

  /// The basket changed: keep it on the phone (in a moment, not on every tap).
  /// Starting a new basket while last time's is still offered puts that one
  /// aside first, so nothing is ever lost without a choice.
  void _cartChanged() {
    final store = _parked;
    if (store == null) return;
    if (!_cart.isEmpty && _offered != null) {
      final old = _offered!;
      _offered = null;
      if (!store.full) store.park(old.named(store.nextName(tr('Mteja'))));
      if (mounted) setState(() {});
    }
    _saveLater?.cancel();
    _saveLater = Timer(const Duration(milliseconds: 700), _keepLeft);
  }

  void _keepLeft() {
    final store = _parked;
    if (store == null) return;
    // A sale sent with no answer back stays frozen on screen ("Tuma tena"), never saved aside.
    if (_cart.isEmpty || _cart.uncertain) {
      store.setLeft(_offered);
    } else {
      store.setLeft(ParkedStore.make('', _cart.toSaved(), _cart.total, _cart.itemCount));
    }
  }

  /// "Weka kando": this customer's basket waits; a fresh one for the next.
  Future<void> _parkCart() async {
    final store = _parked;
    if (store == null || _cart.isEmpty || _cart.uncertain) return;
    if (store.full) {
      _showMessage(tr('Yanayosubiri ni :n tayari. Maliza au futa moja kwanza.', {'n': ParkedStore.max}), isError: true);
      return;
    }
    final name = await askText(context,
        title: tr('Weka kando'),
        message: tr('Mteja akirudi, gusa jina lake juu kuendelea.'),
        label: tr('Jina la mteja (si lazima)'),
        initial: store.nextName(tr('Mteja')),
        confirm: tr('Weka kando'));
    if (name == null || !mounted) return;
    final label = name.trim().isEmpty ? store.nextName(tr('Mteja')) : name.trim();
    store.park(ParkedStore.make(label, _cart.toSaved(), _cart.total, _cart.itemCount));
    _cart.clear();
    setState(() {});
    HapticFeedback.selectionClick();
    _showMessage(tr('Imewekwa kando: :name', {'name': label}));
  }

  /// Back to a saved basket. The one on screen (if any) is put aside first.
  /// Prices and stock are checked again: what changed is shown before charging.
  Future<void> _resume(ParkedCart p, {bool offered = false}) async {
    final store = _parked;
    if (store == null) return;
    if (_cart.uncertain) {
      _showMessage(tr('Tuma mauzo yaliyopita kwanza ("Tuma tena").'), isError: true);
      return;
    }
    if (offered) {
      _offered = null;
    } else {
      store.take(p.id);
    }
    if (!_cart.isEmpty) store.park(ParkedStore.make(store.nextName(tr('Mteja')), _cart.toSaved(), _cart.total, _cart.itemCount));
    final ids = [for (final l in ((p.data['lines'] as List?) ?? const [])) ((l as Map)['product'] as Map)['id']];
    Map<int, Product>? now;
    var offline = false;
    try {
      final list = (await _api.get('products', query: {'ids': ids.join(',')}) as List).cast<Map<String, dynamic>>();
      now = {for (final j in list) (j['id'] as num).toInt(): Product.fromJson(j)};
    } catch (_) {
      offline = true; // no network: as it was saved
    }
    if (!mounted) return;
    final changes = _cart.restoreSaved(p.data, now);
    setState(() {});
    if (offline) changes.insert(0, tr('Hakuna mtandao: bei na hisa hazijakaguliwa upya.'));
    if (changes.isEmpty) {
      HapticFeedback.selectionClick();   // the basket filling is the message
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.info_outline_rounded, color: warnAmber),
        title: const T('Kumebadilika tangu uliyaweka'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final c in changes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 6, right: 8), child: Icon(Icons.circle, size: 6, color: warnAmber)),
                Expanded(child: Text(c, style: const TextStyle(fontSize: 14, height: 1.35))),
              ]),
            ),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const T('Sawa, nimeona'))],
      ),
    );
  }

  void _dropOffered() {
    final was = _offered;
    setState(() => _offered = null);
    _parked?.setLeft(null);
    if (was == null) return;
    _snack(const T('Kikapu kimefutwa.'), action: SnackBarAction(label: tr('Rudisha'), onPressed: () {
      if (mounted) setState(() => _offered = was);
      _parked?.setLeft(was);
    }));
  }

  void _dropParked(ParkedCart p) {
    final store = _parked;
    if (store == null) return;
    store.take(p.id);
    setState(() {});
    _snack(Text(tr('Kikapu cha :name kimefutwa.', {'name': p.name})), action: SnackBarAction(label: tr('Rudisha'), onPressed: () {
      if (!store.full) store.park(p);
      if (mounted) setState(() {});
    }));
  }

  /// A sale sent with no answer is the one case where leaving must wait.
  Future<void> _uncertainLeave() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const T('Mauzo hayajathibitishwa'),
        content: const T('Hatujui kama yalifika. Bonyeza "Tuma tena" kwanza: hayatahesabiwa mara mbili, wala hayatapotea.'),
        actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const T('Sawa'))],
      ),
    );
  }

  /// "Mauzo uliyoyaacha" and the baskets put aside, under the search box.
  Widget _parkedArea() {
    final store = _parked;
    final off = _offered;
    final items = store?.items ?? const <ParkedCart>[];
    if (off == null && items.isEmpty) return const SizedBox(width: double.infinity);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (off != null)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(color: primarySoft, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              const Icon(Icons.shopping_basket_outlined, color: primaryStrong),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const T('Mauzo uliyoyaacha', style: TextStyle(fontWeight: FontWeight.w700, color: primaryStrong)),
                  Text(tr('Bidhaa :n · :total · :ago', {'n': off.count, 'total': formatTsh(off.total), 'ago': _ago(off.at)}),
                      style: const TextStyle(fontSize: 12.5, color: primaryStrong)),
                ]),
              ),
              TextButton(onPressed: _dropOffered, child: const T('Futa')),
              FilledButton(onPressed: () => _resume(off, offered: true), style: FilledButton.styleFrom(visualDensity: VisualDensity.compact), child: const T('Endelea')),
            ]),
          ),
        if (items.isNotEmpty) ...[
          if (off != null) const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              Padding(padding: const EdgeInsets.only(right: 8), child: Text(tr('Yanayosubiri'), style: const TextStyle(fontSize: 12.5, color: mutedText))),
              for (final p in items)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InputChip(
                    avatar: const Icon(Icons.pause_circle_outline_rounded, size: 18, color: primaryStrong),
                    label: Text('${p.name} · ${groupDigits(p.total)}'),
                    backgroundColor: primarySoft,
                    side: BorderSide.none,
                    labelStyle: const TextStyle(color: primaryStrong, fontWeight: FontWeight.w600),
                    onPressed: () => _resume(p),
                    onDeleted: () => _dropParked(p),
                    deleteIconColor: primaryStrong,
                    deleteButtonTooltipMessage: tr('Futa'),
                  ),
                ),
            ]),
          ),
        ],
      ]),
    );
  }

  String _ago(DateTime at) {
    final m = DateTime.now().difference(at).inMinutes;
    if (m < 1) return tr('sasa hivi');
    if (m < 60) return tr('dakika :n zilizopita', {'n': m});
    return tr('saa :n zilizopita', {'n': m ~/ 60});
  }

  void _showMessage(String text, {bool isError = false}) => _snack(Text(text), isError: isError);

  /// v0.66.13 Messages here float ABOVE the cart bar (never over "Lipa") and go
  /// quickly: 1.5 s, a mistake 3 s, one with "Rudisha" 4 s.
  void _snack(Widget content, {bool isError = false, SnackBarAction? action}) {
    if (!mounted) return;
    final bar = _cart.isEmpty ? 12.0 : 96.0;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: content,
        action: action,
        backgroundColor: isError ? dangerRed : null,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(16, 0, 16, bar + MediaQuery.paddingOf(context).bottom),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: Duration(milliseconds: action != null ? 4000 : isError ? 3000 : 1500),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user!;

    return ListenableBuilder(
      listenable: _cart,
      // v0.66.11 leaving keeps the basket (saved on the phone); only an unconfirmed sale waits.
      builder: (context, child) => PopScope(
        canPop: !_cart.uncertain,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            _saveLater?.cancel();
            _keepLeft();
          } else {
            _uncertainLeave();
          }
        },
        child: child!,
      ),
      // The Scaffold is passed as `child`, so it is NOT rebuilt when the cart
      // changes; only the small PopScope wrapper is.
      child: _buildScaffold(user.name),
    );
  }

  Widget _buildScaffold(String userName) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const T('Mauzo mapya', style: TextStyle(fontWeight: FontWeight.w700)),
            Text(tr('Mhudumu: :user_name', {'user_name': userName}), style: const TextStyle(fontSize: 12, color: mutedText)),
          ],
        ),
      ),
      body: Stack(children: [
        Column(children: [
          // v0.56: no network, or sales waiting to be sent.
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: OfflineBanner(api: _api, userId: widget.session.user!.id, margin: const EdgeInsets.symmetric(horizontal: 16)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: tr('Tafuta dawa'),
                hintText: tr('Andika jina au barcode'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : _searchController.text.isEmpty
                        ? IconButton(
                            tooltip: tr('Skani barcode'),
                            icon: const Icon(Icons.qr_code_scanner, color: brandGreen),
                            onPressed: _openScanner,
                          )
                        : IconButton(
                            tooltip: tr('Futa'),
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _searchController.clear();
                              _search('');
                            },
                          ),
              ),
            ),
          ),
          // v0.66.11 last time's basket, and those put aside
          AnimatedSize(
            duration: Motion.of(context, Motion.base),
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: _parkedArea(),
          ),
          // Tiles scrolled away: the same products as one slim strip.
          ListenableBuilder(
            listenable: _cart,
            builder: (context, _) => AnimatedSize(
              duration: Motion.of(context, Motion.base),
              curve: Motion.curve,
              alignment: Alignment.topCenter,
              child: _strip && _showHaraka ? _harakaStrip() : const SizedBox(width: double.infinity),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _cart,
              builder: (context, _) => NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: CustomScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    if (_searchController.text.trim().isEmpty && _shelves.isNotEmpty) SliverToBoxAdapter(child: _buildShelves()),
                    if (_showHaraka) SliverToBoxAdapter(child: KeyedSubtree(key: _harakaKey, child: _buildHaraka())),
                    if (_results.isNotEmpty && _searchError == null) SliverToBoxAdapter(child: _listHeader()),
                    ..._buildResults(),
                    // Room under the last product for the floating basket.
                    const SliverToBoxAdapter(child: SizedBox(height: 110)),
                  ],
                ),
              ),
            ),
          ),
        ]),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ListenableBuilder(listenable: _cart, builder: (context, _) => _buildCartBar()),
        ),
      ]),
    );
  }

  /// "Bidhaa 124 · ☰|▦": where the list starts, the count and the list/grid switch (v0.49.2).
  Widget _listHeader() {
    final typed = _searchController.text.trim().isNotEmpty;
    final suggesting = _results.every((p) => p.suggested);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 16, 8),
      child: Row(children: [
        Expanded(
          child: Text(
            suggesting ? '' : (typed ? tr('Imepatikana :n', {'n': _results.length}) : tr('Bidhaa :n', {'n': _results.length})),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ),
        if (!suggesting) _viewSwitch(),
      ]),
    );
  }

  Widget _viewSwitch() => Container(
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFFDCE5E1))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (grid, icon, tip) in [(false, Icons.view_agenda_outlined, 'Orodha'), (true, Icons.grid_view_rounded, 'Picha')])
            Tooltip(
              message: tr(tip),
              child: GestureDetector(
                onTap: () {
                  if (_grid == grid) return;
                  tick();
                  setState(() => _grid = grid);
                  UiMemory.set('counter.grid', grid);
                },
                child: AnimatedContainer(
                  duration: Motion.of(context, Motion.fast),
                  width: 40,
                  height: double.infinity,
                  decoration: BoxDecoration(color: _grid == grid ? const Color(0xFFE3F4EC) : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                  child: Icon(icon, size: 17, color: _grid == grid ? brandGreen : mutedText),
                ),
              ),
            ),
        ]),
      );

  /// Grid view (v0.49): two photo cards a row, + adds one, the count and
  /// "×n in the basket" on the photo. Out of stock: tap = "mteja ameulizia".
  Widget _gridCard(Product p) {
    final out = p.onHand == 0;
    final n = _cart.quantityOf(p.id);
    final unit = _cart.unitOf(p.id) ?? p.defaultUnit;
    final left = Cart.maxOf(p, unit);
    final url = _photoOf(p);
    final none = url == null || url.isEmpty;
    return Opacity(
      opacity: out ? .6 : 1,
      child: Material(
        // shape only (it has the corners): a Material given both shape and borderRadius asserts.
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: p.suggested ? const BorderSide(color: warnAmber) : (n > 0 ? const BorderSide(color: brandGreen, width: 1.6) : BorderSide.none),
        ),
        child: InkWell(
          onTap: out ? () => _asked(product: p) : () => _addToCart(p),
          onLongPress: out || n == 0 ? null : () => _typeQuantity(p, n),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                if (!none)
                  NetImage(url)
                else
                  GestureDetector(
                    onTap: _mayPhoto ? () => _takePhoto(p) : null,
                    child: Container(
                      color: out ? const Color(0xFFF4F6F5) : const Color(0xFFEFF4F2),
                      alignment: Alignment.center,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        PackIcon(form: p.form, color: out ? const Color(0xFFB8C4C0) : const Color(0xFF0E3B31), size: 34, empty: out),
                        if (_mayPhoto) ...[
                          const SizedBox(height: 6),
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.photo_camera_outlined, size: 13, color: mutedText),
                            const SizedBox(width: 4),
                            Text(tr('Weka picha'), style: const TextStyle(fontSize: 11, color: mutedText, fontWeight: FontWeight.w600)),
                          ]),
                        ],
                      ]),
                    ),
                  ),
                if (!out)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: _badge(
                      left <= 2 ? tr(':n tu', {'n': left}) : '${p.onHand ~/ unit.baseQuantity}',
                      left <= 2 ? const Color(0xFF8A5300) : inkColor,
                      left <= 2 ? const Color(0xFFFFF4DC) : Colors.white.withValues(alpha: .92),
                    ),
                  ),
                if (n > 0) Positioned(right: 8, top: 8, child: _badge('×$n', Colors.white, brandGreen)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, height: 1.2)),
                    const SizedBox(height: 2),
                    out
                        ? Text(tr('Imeisha · ameulizia?'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: dangerRed, fontWeight: FontWeight.w600))
                        : Text.rich(
                            TextSpan(children: [
                              TextSpan(text: groupDigits(unit.price), style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w800)),
                              TextSpan(text: ' / ${unitLabel(unit.name)}', style: const TextStyle(color: mutedText, fontSize: 11)),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                  ]),
                ),
                if (!out)
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: n > 0 ? brandGreen : const Color(0xFFE3F4EC), shape: BoxShape.circle),
                    child: Icon(Icons.add_rounded, size: 19, color: n > 0 ? Colors.white : brandGreen),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _badge(String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
      );

  List<Widget> _buildResults() {
    if (_searchError != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_searchError!, textAlign: TextAlign.center),
                TextButton(onPressed: () => _search(_searchController.text), child: const T('Jaribu tena')),
              ],
            ),
          ),
        ),
      ];
    }
    if (_results.isEmpty && !_searching) {
      final typed = _searchController.text.trim();
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const T('Hakuna bidhaa iliyopatikana.'),
              if (typed.isNotEmpty) ...[const SizedBox(height: 6), _askedButton(typed)],
            ]),
          ),
        ),
      ];
    }

    // The server sends only suggestions, or only real matches, never a mix.
    // Suggestions get a heading so the helper knows the spelling didn't match
    // and checks the name before tapping. (Look-alike medicines exist:
    // tapping must be a conscious choice, never automatic.)
    final suggesting = _results.isNotEmpty && _results.every((p) => p.suggested);
    final offset = suggesting ? 1 : 0;

    if (_grid && !suggesting) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: MediaQuery.sizeOf(context).width >= 700 ? 4 : 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 110 + MediaQuery.textScalerOf(context).scale(66),
            ),
            delegate: SliverChildBuilderDelegate((context, i) => Appear(index: i.clamp(0, 6), child: _gridCard(_results[i])), childCount: _results.length),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.separated(
      itemCount: _results.length + offset + (suggesting ? 1 : 0),
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (suggesting && i == 0) {
          return Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: tr('Hakuna ":a". ', {'a': _searchController.text.trim()})),
                TextSpan(text: tr('Je, ulimaanisha…?'), style: TextStyle(fontWeight: FontWeight.w700)),
              ]),
              style: const TextStyle(color: warnAmber, fontSize: 14),
            ),
          );
        }
        if (suggesting && i == _results.length + offset) {
          return Align(alignment: Alignment.centerLeft, child: _askedButton(_searchController.text.trim()));
        }
        final p = _results[i - offset];
        final outOfStock = p.onHand == 0;
        final stockText = outOfStock
            ? tr('Zimeisha · gusa: mteja ameulizia')
            : '${tr('Hisa: :a:b', {'a': describeStock(p.onHand, p.units), 'b': p.lowStock ? tr(' · chini') : ''})}'
                '${p.nextExpiry != null ? tr(' · inaisha :a', {'a': _monthYear(p.nextExpiry!)}) : ''}';

        final inBasket = _cart.quantityOf(p.id);
        // The price shown is for the unit being sold (or the one a tap would add).
        final unit = _cart.unitOf(p.id) ?? p.defaultUnit;

        return Material(
          color: Colors.white,
          // A thin amber border marks a suggestion, so it never looks like an exact match.
          // A green border marks an item already in the basket.
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: p.suggested
                ? const BorderSide(color: warnAmber)
                : inBasket > 0
                    ? const BorderSide(color: brandGreen)
                    : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            // Out: one tap writes down that a customer asked (Wanaouliza).
            onTap: outOfStock ? () => _asked(product: p) : () => _addToCart(p),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // v0.49: the box's photo, or its pack drawn.
                _thumb(p, 52, out: outOfStock),
                const SizedBox(width: 12),
                Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // v0.50: the name gets the whole width (two lines at most), so a long
                  // name no longer stacks into five lines beside the price.
                  Text(p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, height: 1.25, color: outOfStock ? mutedText : inkColor)),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          stockText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: outOfStock ? dangerRed : (p.lowStock ? warnAmber : mutedText)),
                        ),
                      ),
                      if (inBasket == 0)
                        Text.rich(TextSpan(children: [
                          TextSpan(text: formatTsh(unit.price), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: brandGreen)),
                          TextSpan(text: ' / ${unitLabel(unit.name)}', style: const TextStyle(fontSize: 12, color: mutedText)),
                        ])),
                      // In the basket: change the amount right here. The list
                      // never re-orders, so the next tap always lands on the
                      // same medicine.
                      if (inBasket > 0) _stepper(p, inBasket),
                    ],
                  ),
                  // In the basket and sold in more than one way: pick kidonge / kadi / boksi.
                  if (inBasket > 0 && p.units.length > 1) _unitChips(p, unit),
                ],
              )),
              ]),
            ),
          ),
        );
      },
        ),
      ),
    ];
  }

  static const _parts = {'asubuhi': 'asubuhi', 'mchana': 'mchana', 'jioni': 'jioni'};

  /// Up to 9 one-tap tiles: one tap = one of the usual unit. Hold for an exact number.
  Widget _buildHaraka() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // The header folds the tiles away (and back); remembered while the app is open.
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            tick();
            setState(() => _harakaOpen = !_harakaOpen);
            UiMemory.set('counter.haraka', _harakaOpen);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              const T('Haraka', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tr('zinazouzwa sana :a', {'a': tr(_parts[_part] ?? 'sasa')}),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: mutedText)),
              ),
              Text(_harakaOpen ? tr('Ficha') : tr('Onyesha'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: brandGreen)),
              AnimatedRotation(
                turns: _harakaOpen ? .5 : 0,
                duration: Motion.of(context, Motion.fast),
                child: const Icon(Icons.expand_more_rounded, size: 20, color: brandGreen),
              ),
            ]),
          ),
        ),
        AnimatedSize(
          duration: Motion.of(context, Motion.base),
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: !_harakaOpen
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // A fixed height that grows with the phone's text size (Settings ›
          // Display › Text Size), instead of a width:height ratio: with bigger
          // text, a ratio left the price no room ("overflowed by 1.8 pixels").
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            mainAxisExtent: 58 + MediaQuery.textScalerOf(context).scale(80),
          ),
          children: [
            for (final (p, usual) in _haraka)
              Builder(builder: (context) {
                final unit = _cart.unitOf(p.id) ?? pickSellUnit(p, usual: usual);
                final n = _cart.quantityOf(p.id);
                return Material(
                  color: n > 0 ? const Color(0xFFDDF3EA) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _tapTile(p, usual),
                    onLongPress: () async {
                      if (n == 0) _tapTile(p, usual);
                      if (_cart.quantityOf(p.id) > 0) await _typeQuantity(p, _cart.quantityOf(p.id));
                    },
                    child: Stack(children: [
                      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        // v0.49: the photo on top (or the pack drawn).
                        SizedBox(
                          height: 58,
                          child: ClipRRect(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                            child: Builder(builder: (context) {
                              final url = _photoOf(p);
                              return url != null && url.isNotEmpty
                                  ? NetImage(url)
                                  : Container(
                                      color: n > 0 ? const Color(0xFFCDEBDD) : const Color(0xFFEFF4F2),
                                      alignment: Alignment.center,
                                      child: PackIcon(form: p.form, color: const Color(0xFF0E3B31), size: 24),
                                    );
                            }),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(9, 6, 9, 8),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, height: 1.2)),
                              const Spacer(),
                              Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: groupDigits(unit.price), style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w800)),
                                  TextSpan(text: ' / ${unitLabel(unit.name)}', style: const TextStyle(color: mutedText, fontSize: 10.5, fontWeight: FontWeight.w600)),
                                ]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ]),
                          ),
                        ),
                      ]),
                      if (n > 0)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 24),
                            height: 24,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(color: brandGreen, borderRadius: BorderRadius.circular(12)),
                            child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                        ),
                    ]),
                  ),
                );
              }),
          ],
        ),
                ),
        ),
      ]),
    );
  }

  /// The tiles as one slim row while they're scrolled out of sight. ↑ goes back to them.
  Widget _harakaStrip() {
    return Container(
      height: 46,
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE3EAE7)))),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        children: [
          IconButton(
            tooltip: tr('Rudi juu'),
            visualDensity: VisualDensity.compact,
            onPressed: () => _scroll.animateTo(0, duration: Motion.of(context, Motion.base), curve: Motion.curve),
            icon: const Icon(Icons.keyboard_arrow_up_rounded, color: brandGreen),
          ),
          for (final (p, usual) in _haraka)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Builder(builder: (context) {
                final n = _cart.quantityOf(p.id);
                return Pressable(
                  onTap: () => _tapTile(p, usual),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(color: n > 0 ? const Color(0xFFDDF3EA) : Colors.white, borderRadius: BorderRadius.circular(99)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                      if (n > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: brandGreen, borderRadius: BorderRadius.circular(99)),
                          child: Text('$n', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                      ],
                    ]),
                  ),
                );
              }),
            ),
        ],
      ),
    );
  }

  /// [Kidonge 50] [Kadi 500] [Boksi 4,500]: each unit with its own price.
  Widget _unitChips(Product p, ProductUnit current) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, right: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final u in p.units)
            ChoiceChip(
              label: Text('${unitLabel(u.name)} · ${formatTsh(u.price)}'),
              selected: u.sameAs(current),
              selectedColor: mintSoft,
              showCheckmark: false,
              labelStyle: TextStyle(fontWeight: u.sameAs(current) ? FontWeight.w800 : FontWeight.w500),
              onSelected: _cart.canEdit ? (_) => _changeUnit(p, u) : null,
            ),
        ],
      ),
    );
  }

  /// − [21] +   The number opens a keypad to type an exact amount.
  Widget _stepper(Product p, int quantity) {
    const box = BoxConstraints.tightFor(width: 40, height: 40); // big enough for a thumb
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: quantity == 1 ? tr('Ondoa') : tr('Punguza'),
          constraints: box,
          padding: EdgeInsets.zero,
          onPressed: _cart.canEdit ? () => _cart.setQuantity(p.id, quantity - 1) : null,
          icon: Icon(quantity == 1 ? Icons.delete_outline : Icons.remove_circle_outline, color: brandGreen),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _cart.canEdit ? () => _typeQuantity(p, quantity) : null,
          child: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: const Color(0xFFE7F1EC), borderRadius: BorderRadius.circular(8)),
            child: Text('$quantity', style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ),
        IconButton(
          tooltip: tr('Ongeza'),
          constraints: box,
          padding: EdgeInsets.zero,
          onPressed: _cart.canEdit ? () => _addToCart(p) : null,
          icon: const Icon(Icons.add_circle_outline, color: brandGreen),
        ),
      ],
    );
  }

  Future<void> _typeQuantity(Product p, int current) async {
    final value = await askQuantity(context, p, current, unit: _cart.unitOf(p.id));
    if (value == null || !mounted) return;
    if (!_cart.setQuantity(p.id, value)) {
      _showMessage(tr('Hisa haitoshi: :name (zilizopo :a).', {'name': p.name, 'a': describeStock(p.onHand, p.units)}), isError: true);
    }
  }

  /// The basket floats over the list: a dark pill with the count, the total
  /// and "Lipa". It slides in with the first item.
  Widget _buildCartBar() {
    final empty = _cart.isEmpty;
    return IgnorePointer(
      ignoring: empty,
      child: AnimatedSlide(
        offset: empty ? const Offset(0, 1.4) : Offset.zero,
        duration: Motion.of(context, Motion.base),
        curve: Motion.curve,
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Material(
            color: const Color(0xFF14211D),
            borderRadius: BorderRadius.circular(24),
            elevation: 10,
            shadowColor: const Color(0x55142A23),
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: empty ? null : _openCheckout,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                child: Row(children: [
                  Badge(
                    label: Text('${_cart.itemCount}'),
                    backgroundColor: const Color(0xFF3DDC97),
                    textColor: const Color(0xFF0E3B31),
                    child: const Icon(Icons.shopping_basket_outlined, color: Colors.white),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Kikapu · :item_count bidhaa', {'item_count': _cart.itemCount}), style: const TextStyle(fontSize: 12, color: Color(0xFFB7C7C1))),
                      CountUp(value: _cart.total, format: formatTsh, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                    ]),
                  ),
                  if (!_cart.uncertain)
                    IconButton(
                      tooltip: tr('Weka kando'),
                      onPressed: empty ? null : _parkCart,
                      icon: const Icon(Icons.pause_circle_outline_rounded, color: Color(0xFFB7C7C1)),
                    ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: empty ? null : _openCheckout,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF3DDC97),
                      foregroundColor: const Color(0xFF0E3B31),
                      minimumSize: const Size(104, 46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_cart.uncertain ? tr('Tuma tena') : tr('Lipa'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const Icon(Icons.chevron_right),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _months = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ago', 'Sep', 'Okt', 'Nov', 'Des'];
  String _monthYear(DateTime d) => '${tr(_months[d.month - 1])} ${d.year}';
}
