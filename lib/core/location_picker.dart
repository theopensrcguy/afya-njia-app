import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';
import 'i18n.dart';

/// v0.59.17 Where a shop is: the phone's GPS and an OpenStreetMap map (the same
/// maps as the web). Used by Saola (Duka jipya, a shop's page) and by owners
/// (Maduka yangu). The phone reads its place only when someone taps for it,
/// standing in the shop; nothing tracks anyone.

/// Tanzania's 31 regions, as on the server (App\Support\Regions).
const tzRegions = [
  'Arusha', 'Dar es Salaam', 'Dodoma', 'Geita', 'Iringa', 'Kagera', 'Katavi', 'Kigoma', 'Kilimanjaro', 'Lindi', 'Manyara',
  'Mara', 'Mbeya', 'Morogoro', 'Mtwara', 'Mwanza', 'Njombe', 'Pwani', 'Rukwa', 'Ruvuma', 'Shinyanga', 'Simiyu', 'Singida',
  'Songwe', 'Tabora', 'Tanga', 'Kaskazini Pemba', 'Kusini Pemba', 'Kaskazini Unguja', 'Kusini Unguja', 'Mjini Magharibi',
];

const _deep = Color(0xFF0E3B31);
const _muted = Color(0xFF5B6F69);
const _amber = Color(0xFF8A5300);
const _tanzania = LatLng(-6.37, 34.89);

/// The tile layer every map uses: OpenStreetMap, named as its policy asks.
TileLayer osmTiles() => TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'tz.co.saola.afyanjia');

/// OpenStreetMap's credit, required on every map that shows its tiles.
/// v0.59.19 our own small label (flutter_map 8.3 deprecated RichAttributionWidget),
/// so a future flutter_map release can't take it away.
Widget osmCredit() => Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: const Color(0xE6FFFFFF),
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text('© OpenStreetMap', style: TextStyle(fontSize: 10.5, color: _muted)),
            ),
          ),
        ),
      ),
    );

class ShopPlace {
  const ShopPlace({this.lat, this.lng, this.accuracy, this.region, this.place});

  final double? lat;
  final double? lng;
  final int? accuracy;
  final String? region;
  final String? place;

  bool get hasPoint => lat != null && lng != null;

  factory ShopPlace.fromJson(Map<String, dynamic>? j) => ShopPlace(
        lat: (j?['latitude'] as num?)?.toDouble(),
        lng: (j?['longitude'] as num?)?.toDouble(),
        accuracy: (j?['accuracy'] as num?)?.toInt(),
        region: j?['region'] as String?,
        place: j?['place'] as String?,
      );

  /// What the server's location routes take.
  Map<String, dynamic> toBody() => {
        if (hasPoint) 'latitude': lat,
        if (hasPoint) 'longitude': lng,
        if (accuracy != null) 'accuracy': accuracy,
        if ((region ?? '').isNotEmpty) 'region': region,
        if ((place ?? '').trim().isNotEmpty) 'location': place!.trim(),
      };

  String summary() => [
        if ((place ?? '').isNotEmpty) place!,
        if ((region ?? '').isNotEmpty && !(place ?? '').contains(region!)) region!,
        if (accuracy != null) '±$accuracy m',
      ].join(' · ');
}

/// The phone's position, asking for permission first. Null with a message when it can't.
Future<Position?> readPhonePosition(BuildContext context) async {
  void say(String m) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      say(tr('Washa Location (mahali) kwenye simu, kisha jaribu tena.'));
      return null;
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
      say(tr('Afya Njia haina ruhusa ya mahali. Iruhusu kwenye Settings, au buruta ramani mwenyewe.'));
      if (p == LocationPermission.deniedForever) await Geolocator.openAppSettings();
      return null;
    }
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 25)),
    );
  } on TimeoutException {
    say(tr('Simu haijapata mahali kwa sasa. Simama nje kidogo, kisha jaribu tena.'));
  } catch (_) {
    say(tr('Simu haijapata mahali kwa sasa. Simama nje kidogo, kisha jaribu tena.'));
  }
  return null;
}

/// A small map with the shop's pin (cards); a calm placeholder when there's no point yet.
class ShopMapPreview extends StatelessWidget {
  const ShopMapPreview({super.key, required this.place, this.height = 120, this.onTap});

  final ShopPlace place;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = place;
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: height,
          child: !p.hasPoint
              ? Container(
                  color: const Color(0xFFE6EFEA),
                  alignment: Alignment.center,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.add_location_alt_outlined, color: _deep),
                    const SizedBox(height: 4),
                    T('Weka mahali pa duka', style: const TextStyle(color: _deep, fontWeight: FontWeight.w700, fontSize: 13)),
                  ]),
                )
              : AbsorbPointer(
                  child: FlutterMap(
                    options: MapOptions(
                      initialCenter: LatLng(p.lat!, p.lng!),
                      initialZoom: 15.5,
                      interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                    ),
                    children: [
                      osmTiles(),
                      MarkerLayer(markers: [
                        Marker(point: LatLng(p.lat!, p.lng!), width: 36, height: 36, alignment: Alignment.topCenter,
                            child: const Icon(Icons.location_on_rounded, color: Color(0xFFC0392B), size: 36)),
                      ]),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// The full-screen picker. Returns the chosen place, or null when left without saving.
Future<ShopPlace?> pickShopPlace(BuildContext context, {required ApiClient api, ShopPlace? initial, String? title}) =>
    Navigator.of(context).push<ShopPlace>(MaterialPageRoute(builder: (_) => _PlacePicker(api: api, initial: initial ?? const ShopPlace(), title: title)));

class _PlacePicker extends StatefulWidget {
  const _PlacePicker({required this.api, required this.initial, this.title});

  final ApiClient api;
  final ShopPlace initial;
  final String? title;

  @override
  State<_PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<_PlacePicker> {
  final _map = MapController();
  late final _place = TextEditingController(text: widget.initial.place ?? '');
  late String? _region = widget.initial.region;
  LatLng? _gps; // where the phone said it is
  int? _accuracy;
  late LatLng _center = widget.initial.hasPoint ? LatLng(widget.initial.lat!, widget.initial.lng!) : _tanzania;
  late bool _hasPoint = widget.initial.hasPoint;
  bool _reading = false;
  bool _placeTyped = false; // the person changed the name themselves: don't overwrite it
  Timer? _lookup;

  @override
  void initState() {
    super.initState();
    _accuracy = widget.initial.accuracy;
    // No point yet: ask the phone straight away (that's why the screen was opened).
    if (!widget.initial.hasPoint) WidgetsBinding.instance.addPostFrameCallback((_) => _here());
  }

  @override
  void dispose() {
    _lookup?.cancel();
    _place.dispose();
    super.dispose();
  }

  Future<void> _here() async {
    setState(() => _reading = true);
    final pos = await readPhonePosition(context);
    if (!mounted) return;
    setState(() => _reading = false);
    if (pos == null) return;
    final at = LatLng(pos.latitude, pos.longitude);
    setState(() {
      _gps = at;
      _accuracy = pos.accuracy.round();
      _center = at;
      _hasPoint = true;
    });
    _map.move(at, 17.5);
    _name(at);
  }

  /// The place in words for this point (the server asks OpenStreetMap).
  void _name(LatLng at) {
    _lookup?.cancel();
    _lookup = Timer(const Duration(milliseconds: 700), () async {
      try {
        final r = await widget.api.get('geo/place', query: {'lat': '${at.latitude}', 'lng': '${at.longitude}'}) as Map<String, dynamic>;
        if (!mounted) return;
        setState(() {
          if (!_placeTyped && (r['place'] ?? '').toString().isNotEmpty) _place.text = '${r['place']}';
          if (r['region'] != null) _region = '${r['region']}';
        });
      } on ApiException {
        // No name: the person types it.
      }
    });
  }

  void _moved(MapCamera camera, bool byHand) {
    if (!byHand) return;
    _center = camera.center;
    if (!_hasPoint) setState(() => _hasPoint = true);
    // Placed by hand: the GPS accuracy no longer describes this point.
    final gps = _gps;
    if (gps != null && const Distance()(gps, camera.center) > (_accuracy ?? 30)) {
      if (_accuracy != null) setState(() => _accuracy = null);
    }
    _name(camera.center);
  }

  void _save() {
    if (!_hasPoint && (_region ?? '').isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Gusa "Nilipo" ukiwa dukani, au buruta ramani, au chagua mkoa.'))));
      return;
    }
    Navigator.of(context).pop(ShopPlace(
      lat: _hasPoint ? _center.latitude : null,
      lng: _hasPoint ? _center.longitude : null,
      accuracy: _hasPoint ? _accuracy : null,
      region: _region,
      place: _place.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final rough = (_accuracy ?? 0) > 200;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title ?? tr('Mahali pa duka'))),
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _center,
                initialZoom: widget.initial.hasPoint ? 17 : 6,
                onPositionChanged: _moved,
              ),
              children: [
                osmTiles(),
                if (_gps != null && _accuracy != null)
                  CircleLayer(circles: [
                    CircleMarker(
                      point: _gps!,
                      radius: _accuracy!.toDouble(),
                      useRadiusInMeter: true,
                      color: const Color(0x2E1B7F64),
                      borderColor: const Color(0xFF1B7F64),
                      borderStrokeWidth: 1.5,
                    ),
                  ]),
                osmCredit(),
              ],
            ),
            // The pin stays in the middle; the map moves under it.
            if (_hasPoint)
              const IgnorePointer(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 40),
                    child: Icon(Icons.location_on_rounded, color: Color(0xFFC0392B), size: 44),
                  ),
                ),
              ),
            Positioned(
              right: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6)]),
                child: T('Buruta ramani', style: const TextStyle(fontSize: 12, color: _muted)),
              ),
            ),
            if (_reading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 3)),
          ]),
        ),
        Material(
          color: Colors.white,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                if (rough)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(tr('Mahali si sahihi sana (±:m m). Simama nje au subiri kidogo, kisha "Nilipo" tena, au buruta ramani.', {'m': _accuracy}),
                        style: const TextStyle(color: _amber, fontSize: 12.5)),
                  ),
                TextField(
                  controller: _place,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => _placeTyped = true,
                  decoration: InputDecoration(
                    labelText: tr('Jina la mahali'),
                    hintText: tr('mfano Sinza, Kinondoni'),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: tzRegions.contains(_region) ? _region : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Mkoa'), isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  items: [for (final r in tzRegions) DropdownMenuItem(value: r, child: Text(r))],
                  onChanged: (v) => setState(() => _region = v),
                ),
                if (_accuracy != null && !rough)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(tr('Usahihi: ±:m m', {'m': _accuracy}), style: const TextStyle(color: _muted, fontSize: 12)),
                  ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: _reading ? null : _here,
                      icon: const Icon(Icons.my_location_rounded, size: 18),
                      label: T('Nilipo'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: _deep, minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: _save,
                      child: T('Hifadhi', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
