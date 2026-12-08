import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/location_picker.dart';
import '../../core/session.dart';
import 'saola_parts.dart';
import 'saola_shops.dart';

/// v0.59.17 Saola → Ramani in the app: every shop on the map, grouped into
/// numbered clusters that split as you zoom (as on the web), dashed-looking
/// circles where a region has no shop yet, and the shops still without a place.
class SaolaMapScreen extends StatefulWidget {
  const SaolaMapScreen({super.key, required this.session});

  final Session session;

  @override
  State<SaolaMapScreen> createState() => _SaolaMapScreenState();
}

class _Cluster {
  _Cluster(this.point, this.shops);
  final LatLng point;
  final List<Map<String, dynamic>> shops;
}

class _SaolaMapScreenState extends State<SaolaMapScreen> {
  final _map = MapController();
  Map<String, dynamic>? _d;
  String? _error;
  double _zoom = 5.6;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.get('saola/map') as Map<String, dynamic>;
      if (mounted) setState(() => (_d = d, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<Map<String, dynamic>> get _pins => ((_d?['pins'] as List?) ?? const []).cast<Map<String, dynamic>>();

  /// Pins closer than ~56 px at this zoom share one bubble (a simple grid, like the web's).
  List<_Cluster> _clusters() {
    final cell = 360 / math.pow(2, _zoom) * (56 / 256);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final p in _pins) {
      final lat = (p['lat'] as num).toDouble(), lng = (p['lng'] as num).toDouble();
      groups.putIfAbsent('${(lat / cell).floor()}:${(lng / cell).floor()}', () => []).add(p);
    }
    return [
      for (final g in groups.values)
        _Cluster(
          LatLng(g.map((p) => (p['lat'] as num).toDouble()).reduce((a, b) => a + b) / g.length,
              g.map((p) => (p['lng'] as num).toDouble()).reduce((a, b) => a + b) / g.length),
          g,
        ),
    ];
  }

  Color _billColor(String b) => switch (b) {
        'grace' || 'expired' => sWarn,
        'trial' => const Color(0xFF2F5FC4),
        _ => sGood,
      };

  void _open(Map<String, dynamic> p) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SaolaShopScreen(session: widget.session, id: (p['id'] as num).toInt(), name: '${p['name']}')))
      .then((_) => _load());

  void _tapCluster(_Cluster c) {
    if (c.shops.length == 1) return _open(c.shops.first);
    _map.move(c.point, math.min(_zoom + 2.5, 17));
  }

  Widget _bubble(_Cluster c) {
    final n = c.shops.length;
    // The colour most shops inside share (paid green, trial blue, to pay amber).
    final counts = <String, int>{};
    for (final s in c.shops) {
      counts.update('${s['billing']}', (v) => v + 1, ifAbsent: () => 1);
    }
    final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    final size = n == 1 ? 18.0 : (n < 10 ? 32.0 : 40.0);
    return GestureDetector(
      onTap: () => _tapCluster(c),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _billColor(top), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)]),
        child: n == 1 ? null : Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final counts = (d?['counts'] as Map?) ?? const {};
    final regions = ((d?['regions'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final missing = ((d?['missing'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final clusters = _clusters();
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: Text(tr('Ramani'))),
      body: d == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : Column(children: [
              Expanded(
                child: FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: const LatLng(-6.37, 34.89),
                    initialZoom: 5.6,
                    minZoom: 4,
                    maxZoom: 18,
                    onPositionChanged: (camera, _) {
                      if ((camera.zoom - _zoom).abs() > .2) setState(() => _zoom = camera.zoom);
                    },
                  ),
                  children: [
                    osmTiles(),
                    // Regions with no shop yet: where to grow next.
                    CircleLayer(circles: [
                      for (final r in regions)
                        if (r['shops'] == 0)
                          CircleMarker(
                            point: LatLng((r['lat'] as num).toDouble(), (r['lng'] as num).toDouble()),
                            radius: 38000,
                            useRadiusInMeter: true,
                            color: const Color(0x14888780),
                            borderColor: const Color(0xFF888780),
                            borderStrokeWidth: 1.2,
                          ),
                    ]),
                    MarkerLayer(markers: [
                      for (final c in clusters)
                        Marker(point: c.point, width: 44, height: 44, child: Center(child: _bubble(c))),
                    ]),
                    osmCredit(),
                  ],
                ),
              ),
              Material(
                color: Colors.white,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        pill(tr('Maduka :n', {'n': counts['shops'] ?? 0}), sGood, const Color(0xFFE7F6EF)),
                        pill(tr('Mikoa yenye duka :n', {'n': counts['regions_covered'] ?? 0}), sDeep, const Color(0xFFEEF3F1)),
                        pill(tr('Mikoa bila duka :n', {'n': counts['regions_empty'] ?? 0}), sMuted, const Color(0xFFEEF3F1)),
                        if (missing.isNotEmpty) pill(tr('Bila mahali :n', {'n': missing.length}), sWarn, const Color(0xFFFFF4DC)),
                      ]),
                      const SizedBox(height: 6),
                      Text(tr('Gusa kundi kukuza · gusa duka kulifungua'), style: const TextStyle(fontSize: 12, color: sMuted)),
                      if (missing.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => _missingSheet(missing),
                            icon: const Icon(Icons.wrong_location_outlined, size: 18),
                            label: Text(tr('Maduka bila mahali (:n)', {'n': missing.length})),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ]),
    );
  }

  void _missingSheet(List<Map<String, dynamic>> missing) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * .7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 0, 8, 12), children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: T('Maduka bila mahali', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            for (final m in missing)
              ListTile(
                leading: const Icon(Icons.storefront_outlined, color: sMuted),
                title: Text('${m['name']}'),
                subtitle: Text([m['place'], m['region']].where((x) => (x ?? '').toString().isNotEmpty).join(' · ')),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(sheet).pop();
                  _open(m);
                },
              ),
          ]),
        ),
      ),
    );
  }
}
