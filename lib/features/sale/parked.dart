import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/ids.dart';

/// v0.66.11 One basket put aside: "Mama Neema · 6,100".
class ParkedCart {
  ParkedCart({required this.id, required this.name, required this.at, required this.total, required this.count, required this.data});

  final String id;
  final String name;
  final DateTime at;
  final int total;
  final int count;
  final Map<String, dynamic> data; // Cart.toSaved()

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'at': at.toIso8601String(), 'total': total, 'count': count, 'data': data};

  static ParkedCart? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final at = DateTime.tryParse('${j['at']}');
    if (at == null || j['data'] is! Map) return null;
    return ParkedCart(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      at: at,
      total: (j['total'] as num?)?.toInt() ?? 0,
      count: (j['count'] as num?)?.toInt() ?? 0,
      data: (j['data'] as Map).cast<String, dynamic>(),
    );
  }

  ParkedCart named(String n) => ParkedCart(id: id, name: n, at: at, total: total, count: count, data: data);
}

/// v0.66.11 The baskets this person put aside, and the one they left the
/// screen with, kept on this phone (a file per person, so on a shared counter
/// phone Asha's never show under Juma). Nothing here is a sale: stock and the
/// day's report move only at "Lipa". Each basket lasts until midnight, so
/// yesterday's never turns into a wrong sale today.
///
/// Why a file and not memory: the phone rings, the app is closed, the phone
/// restarts. The basket has to survive all of that.
class ParkedStore extends ChangeNotifier {
  ParkedStore._(this._userId);

  static const max = 5;

  final int _userId;

  /// Put aside with "Weka kando", oldest first.
  final List<ParkedCart> items = [];

  /// The basket on screen, kept as it changes: what "Mauzo uliyoyaacha" offers back.
  ParkedCart? left;

  static Future<ParkedStore> open(int userId) async {
    final s = ParkedStore._(userId);
    try {
      final f = await s._file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        s.left = ParkedCart.fromJson(j['left']);
        s.items.addAll(((j['items'] as List?) ?? const []).map(ParkedCart.fromJson).whereType<ParkedCart>());
        s._dropOld();
      }
    } catch (e) {
      debugPrint('Afya parked: could not read: $e');
    }
    return s;
  }

  static bool _today(DateTime d) {
    final n = DateTime.now();
    final l = d.toLocal();
    return l.year == n.year && l.month == n.month && l.day == n.day;
  }

  void _dropOld() {
    items.removeWhere((p) => !_today(p.at));
    if (left != null && !_today(left!.at)) left = null;
  }

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/parked_$_userId.json');
  }

  Future<void> save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({'left': left?.toJson(), 'items': [for (final p in items) p.toJson()]}), flush: true);
    } catch (e) {
      debugPrint('Afya parked: could not save: $e');
    }
  }

  static ParkedCart make(String name, Map<String, dynamic> data, int total, int count) =>
      ParkedCart(id: randomId(), name: name, at: DateTime.now(), total: total, count: count, data: data);

  /// "Mteja 2", "Mteja 3"… the next free one.
  String nextName(String word) {
    var n = items.length + 1;
    while (items.any((p) => p.name == '$word $n')) {
      n++;
    }
    return '$word $n';
  }

  bool get full => items.length >= max;

  void park(ParkedCart p) {
    items.add(p);
    notifyListeners();
    save();
  }

  ParkedCart? take(String id) {
    final i = items.indexWhere((p) => p.id == id);
    if (i < 0) return null;
    final p = items.removeAt(i);
    notifyListeners();
    save();
    return p;
  }

  void setLeft(ParkedCart? p) {
    left = p;
    save();
  }
}
