import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/product.dart';
import 'api_client.dart';

/// v0.56 Selling with no network.
///
/// Why: a shop that loses sales whenever the network drops goes back to the
/// notebook. So the phone keeps the shop's products (prices, units, barcodes,
/// the stock it last knew) and, when a sale can't reach the server, keeps the
/// sale in a queue and sends it when the network is back.
///
/// The rules that keep the books right:
///  * Each sale keeps its own id (client_uuid). If a send was cut off after the
///    server saved it, sending again returns the same sale: never counted twice.
///  * A sale is sent under the person who made it, and only while they are
///    signed in here: on a counter phone, Asha's sales never go out as Juma's.
///  * It carries when it happened (sold_at) and the price the customer paid.
///    The server records it even if stock or price changed meanwhile, and
///    flags that for the owner (offline-issues).
///  * Limits: 3 days or 300 unsent sales. Past that, prices and stock may be
///    too far off: the till asks for the network first.
///  * Credit (Deni) never goes offline: its limit and approval need the server.
///
/// Kept as two small JSON files per shop in the app's private folder.
class OfflineSales extends ChangeNotifier {
  OfflineSales._();
  static final OfflineSales instance = OfflineSales._();

  static const maxAge = Duration(days: 3);
  static const maxQueue = 300;

  int? _shop;
  List<Map<String, dynamic>> _catalogue = const [];
  DateTime? catalogueAt;
  List<Map<String, dynamic>> _queue = [];
  int _counter = 0;
  bool _sending = false;
  Timer? _timer;

  /// The last answer of a send that the server refused (shown on the queue).
  List<Map<String, dynamic>> get queue => List.unmodifiable(_queue);
  bool get hasCatalogue => _catalogue.isNotEmpty;
  bool get sending => _sending;

  int pendingFor(int userId) => _queue.where((e) => e['user_id'] == userId).length;

  int get pendingTotal => _queue.fold<int>(0, (s, e) => s + ((e['total'] as num?)?.toInt() ?? 0));

  /// Why selling offline isn't possible now, or null when it is.
  String? get blockedReason {
    if (!hasCatalogue) return 'no_catalogue';
    if (_queue.length >= maxQueue) return 'too_many';
    final oldest = _queue.isEmpty ? null : DateTime.tryParse('${_queue.first['sold_at']}');
    if (oldest != null && DateTime.now().difference(oldest) > maxAge) return 'too_old';
    if (catalogueAt != null && DateTime.now().difference(catalogueAt!) > maxAge && _queue.isEmpty) return 'too_old';
    return null;
  }

  // ------------------------------------------------------------ storage

  Future<File> _file(String name) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/offline_${_shop}_$name.json');
  }

  /// For this shop (after sign-in, a restore or a shop switch).
  Future<void> open(int? pharmacyId) async {
    if (pharmacyId == null || pharmacyId == _shop) return;
    _shop = pharmacyId;
    _catalogue = const [];
    catalogueAt = null;
    _queue = [];
    _counter = 0;
    try {
      final c = await _file('catalogue');
      if (await c.exists()) {
        final d = jsonDecode(await c.readAsString()) as Map<String, dynamic>;
        _catalogue = ((d['products'] as List?) ?? const []).cast<Map<String, dynamic>>();
        catalogueAt = DateTime.tryParse('${d['at']}');
      }
      final q = await _file('queue');
      if (await q.exists()) {
        final d = jsonDecode(await q.readAsString()) as Map<String, dynamic>;
        _queue = ((d['sales'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
        _counter = (d['counter'] as num?)?.toInt() ?? 0;
      }
    } catch (e) {
      debugPrint('Afya offline: could not read the saved files: $e');
    }
    notifyListeners();
  }

  Future<void> _saveQueue() async {
    if (_shop == null) return;
    final f = await _file('queue');
    await f.writeAsString(jsonEncode({'counter': _counter, 'sales': _queue}), flush: true);
  }

  /// The whole product list, kept for when the network goes. Quiet on failure.
  Future<void> refreshCatalogue(ApiClient api) async {
    if (_shop == null) return;
    try {
      final list = (await api.get('products', query: {'all': '1'}) as List).cast<Map<String, dynamic>>();
      _catalogue = list;
      catalogueAt = DateTime.now();
      final f = await _file('catalogue');
      await f.writeAsString(jsonEncode({'at': catalogueAt!.toIso8601String(), 'products': list}));
      notifyListeners();
    } on ApiException {
      // keep the old copy
    } catch (e) {
      debugPrint('Afya offline: could not save the product list: $e');
    }
  }

  // ------------------------------------------------------------ the shelf, from the phone

  /// Base units this phone sold offline after the list was saved (not yet sent).
  Map<int, int> get _taken {
    final out = <int, int>{};
    for (final e in _queue) {
      final at = DateTime.tryParse('${e['sold_at']}');
      if (catalogueAt != null && at != null && at.isBefore(catalogueAt!)) continue;
      for (final l in (e['lines'] as List? ?? const []).cast<Map>()) {
        final id = (l['product_id'] as num).toInt();
        out[id] = (out[id] ?? 0) + (l['base'] as num).toInt();
      }
    }
    return out;
  }

  Product _product(Map<String, dynamic> j, Map<int, int> taken) {
    final id = (j['id'] as num).toInt();
    final left = ((j['on_hand'] as num?)?.toInt() ?? 0) - (taken[id] ?? 0);
    return Product.fromJson({...j, 'on_hand': left < 0 ? 0 : left});
  }

  /// Search like the server: name, brand, ingredient, or a barcode exactly.
  List<Product> search(String q, {int limit = 30}) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return const [];
    final code = t.replaceAll(RegExp(r'[^0-9a-z]'), '');
    // v0.61 "17" or "N-17": the shop's own number, first in the list.
    final number = int.tryParse(RegExp(r'^\s*(?:n\s*-?\s*)?(\d{1,5})\s*$', caseSensitive: false).firstMatch(t)?.group(1) ?? '');
    final taken = _taken;
    final hits = <Product>[];
    for (final j in _catalogue) {
      final list = ((j['barcodes'] as List?) ?? const []).cast<Map>();
      final codes = list.map((b) => '${b['code']}'.toLowerCase());
      final numbered = number != null && list.any((b) => (b['number'] as num?)?.toInt() == number);
      final match = numbered ||
          '${j['name']}'.toLowerCase().contains(t) ||
          '${j['brand_name'] ?? ''}'.toLowerCase().contains(t) ||
          '${j['generic_name'] ?? ''}'.toLowerCase().contains(t) ||
          (code.length >= 4 && codes.contains(code));
      if (match) numbered ? hits.insert(0, _product(j, taken)) : hits.add(_product(j, taken));
      if (hits.length >= limit) break;
    }
    return hits;
  }

  /// A scanned code → the product and the unit the code is printed on.
  (Product, String?)? byBarcode(String raw) {
    final code = raw.replaceAll(RegExp(r'[^0-9A-Za-z]'), '');
    for (final j in _catalogue) {
      for (final b in ((j['barcodes'] as List?) ?? const []).cast<Map>()) {
        if ('${b['code']}' == code) return (_product(j, _taken), b['unit'] as String?);
      }
    }
    return null;
  }

  /// One category's products (the till's shelves), every product, or ([unsorted]) those with no category.
  List<Product> shelf(int? categoryId, {bool unsorted = false}) {
    final taken = _taken;
    return [
      for (final j in _catalogue)
        if (unsorted ? j['category_id'] == null : (categoryId == null || (j['category_id'] as num?)?.toInt() == categoryId)) _product(j, taken),
    ];
  }

  // ------------------------------------------------------------ the queue

  /// Keep a sale that couldn't reach the server. [body] is the normal POST
  /// sales body (with its client_uuid); [lines] says what left the shelf.
  /// Returns the phone's own number for the receipt: M-0007.
  Future<Map<String, dynamic>> keep({
    required Map<String, dynamic> body,
    required List<Map<String, dynamic>> lines,
    required int total,
    required int userId,
    required String userName,
  }) async {
    final uuid = '${body['client_uuid']}';
    final existing = _queue.where((e) => e['uuid'] == uuid).firstOrNull;
    if (existing != null) return existing;   // pressed twice: the same sale
    _counter++;
    final ref = 'M-${_counter.toString().padLeft(4, '0')}';
    final at = DateTime.now();
    final entry = <String, dynamic>{
      'uuid': uuid,
      'ref': ref,
      'user_id': userId,
      'user_name': userName,
      'sold_at': at.toIso8601String(),
      'total': total,
      'lines': lines,
      'body': {...body, 'offline': true, 'sold_at': at.toUtc().toIso8601String(), 'offline_ref': ref},
      'status': 'pending',
    };
    _queue.add(entry);
    await _saveQueue();
    notifyListeners();
    return entry;
  }

  /// Send what this person sold, oldest first. Stops at the first network
  /// failure (the rest wait); a clear "no" from the server is kept with its
  /// reason for the person to see. Returns how many went through.
  Future<int> sync(ApiClient api, int userId) async {
    if (_sending) return 0;
    _sending = true;
    notifyListeners();
    var sent = 0;
    try {
      for (final e in _queue.where((e) => e['user_id'] == userId && e['status'] != 'refused').toList()) {
        try {
          await api.post('sales', (e['body'] as Map).cast<String, dynamic>());
          _queue.remove(e);
          sent++;
          await _saveQueue();
        } on ApiException catch (x) {
          if (x.code == 'offline' || x.code == 'timeout' || (x.status != null && x.status! >= 500)) break;
          e['status'] = 'refused';
          e['error'] = x.message;
          await _saveQueue();
        }
      }
    } finally {
      _sending = false;
      notifyListeners();
    }
    if (sent > 0) unawaited(refreshCatalogue(api));
    return sent;
  }

  /// A sale the server refused, taken off the phone (after the person has seen why).
  Future<void> discard(String uuid) async {
    _queue.removeWhere((e) => e['uuid'] == uuid);
    await _saveQueue();
    notifyListeners();
  }

  /// Every 30 seconds while something waits, try to send it.
  void startAutoSync(ApiClient api, int Function() currentUser) {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      final u = currentUser();
      if (u != 0 && pendingFor(u) > 0) {
        unawaited(sync(api, u));
      } else if (!apiOnline.value && u != 0) {
        // v0.59.15: nothing to send, but the phone is offline: a light check, so the
        // screens waiting for the network (home cards) notice it's back by themselves.
        unawaited(api.get('me').then((_) {}, onError: (_) {}));
      }
    });
  }
}
