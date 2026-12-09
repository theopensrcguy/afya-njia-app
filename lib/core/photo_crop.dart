import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'i18n.dart';

/// v0.59.19 See the photo before it's saved: drag it, pinch or slide to zoom,
/// turn it, and watch the small circle show how it will look to others.
///
/// Why our own screen and not a cropping package: those bring native code for
/// iOS and Android (more pods, more ways for a release build to break), and
/// this needs only Flutter. The crop happens on the phone, so what's uploaded is
/// a small square, which also helps on a slow network. The server still makes
/// its own 512 px JPEG from it.
///
/// Returns PNG bytes of the square, or null when the person cancels.
Future<Uint8List?> cropPhoto(BuildContext context, Uint8List bytes) {
  return Navigator.of(context).push<Uint8List>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => _PhotoCropScreen(bytes: bytes)),
  );
}

class _PhotoCropScreen extends StatefulWidget {
  const _PhotoCropScreen({required this.bytes});
  final Uint8List bytes;

  @override
  State<_PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<_PhotoCropScreen> {
  static const _bg = Color(0xFF0B0F0E);
  static const _panel = Color(0xFF14201C);
  static const _line = Color(0xFF24443A);
  static const _mint = Color(0xFF3BDC8F);
  static const _soft = Color(0xFF9FC2B4);
  static const _maxScale = 4.0;

  final _tc = TransformationController();
  final _shot = GlobalKey();
  Size? _image; // the photo's own size in pixels
  int _turns = 0;
  double _side = 0; // the square on screen
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _tc.addListener(_onMove);
    _readSize();
  }

  Future<void> _readSize() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      if (!mounted) return;
      setState(() => _image = Size(img.width.toDouble(), img.height.toDouble()));
      img.dispose();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _tc.removeListener(_onMove);
    _tc.dispose();
    super.dispose();
  }

  void _onMove() => setState(() {}); // the slider and the small circle follow a pinch

  /// The photo, as laid out before any zoom: it covers the square, its short
  /// side equal to the square's side. Turned a quarter, its sides swap.
  Size _child(double side) {
    final img = _image!;
    final w = _turns.isOdd ? img.height : img.width;
    final h = _turns.isOdd ? img.width : img.height;
    final a = w / h;
    return a >= 1 ? Size(side * a, side) : Size(side, side / a);
  }

  double get _scale => _tc.value.getMaxScaleOnAxis();

  /// Back to the middle of the photo, not zoomed.
  void _center() {
    final c = _child(_side);
    _tc.value = Matrix4.identity()..translateByDouble(-(c.width - _side) / 2, -(c.height - _side) / 2, 0, 1);
  }

  /// Zoom around the middle of the square, keeping the photo covering it.
  void _zoomTo(double s) {
    final c = _child(_side);
    final m = _tc.value;
    final old = _scale;
    final tx = m.getTranslation().x, ty = m.getTranslation().y;
    final mid = _side / 2;
    final px = (mid - tx) / old, py = (mid - ty) / old;
    var nx = mid - px * s, ny = mid - py * s;
    nx = nx.clamp(_side - c.width * s, 0.0);
    ny = ny.clamp(_side - c.height * s, 0.0);
    _tc.value = Matrix4.identity()
      ..translateByDouble(nx, ny, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  void _turn() {
    setState(() => _turns = (_turns + 1) % 4);
    _center();
  }

  void _reset() {
    setState(() => _turns = 0);
    _center();
  }

  Future<void> _save() async {
    final box = _shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null) return;
    setState(() => _busy = true);
    try {
      // About 640 px across: plenty for a face, small to send.
      final img = await box.toImage(pixelRatio: 640 / _side);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (!mounted) return;
      Navigator.of(context).pop(data?.buffer.asUint8List());
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _photo(Size c) => SizedBox(
        width: c.width,
        height: c.height,
        child: RotatedBox(
          quarterTurns: _turns,
          child: Image.memory(widget.bytes, fit: BoxFit.fill, filterQuality: FilterQuality.high, gaplessPlayback: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(children: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: T('Ghairi', style: const TextStyle(color: _soft, fontSize: 16)),
              ),
              Expanded(child: T('Picha yako', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
              const SizedBox(width: 72),
            ]),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              if (_failed) {
                return Center(child: T('Picha hii haikufunguka. Jaribu nyingine.', style: const TextStyle(color: _soft)));
              }
              if (_image == null) return const Center(child: CircularProgressIndicator(color: _mint));
              final side = math.min(box.maxWidth, box.maxHeight * .62);
              if (side != _side) {
                final first = _side == 0;
                _side = side;
                if (first) WidgetsBinding.instance.addPostFrameCallback((_) => _center());
              }
              final c = _child(side);
              return SingleChildScrollView(
                child: Column(children: [
                  SizedBox(
                    width: side,
                    height: side,
                    child: Stack(children: [
                      RepaintBoundary(
                        key: _shot,
                        child: ClipRect(
                          child: SizedBox(
                            width: side,
                            height: side,
                            child: InteractiveViewer(
                              transformationController: _tc,
                              constrained: false,
                              minScale: 1,
                              maxScale: _maxScale,
                              boundaryMargin: EdgeInsets.zero,
                              child: _photo(c),
                            ),
                          ),
                        ),
                      ),
                      IgnorePointer(child: CustomPaint(size: Size(side, side), painter: _CircleMask())),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  T('Buruta kusogeza · bana kwa vidole kukuza', style: const TextStyle(color: _soft, fontSize: 13)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Row(children: [
                      const Icon(Icons.zoom_out_rounded, color: _soft, size: 20),
                      Expanded(
                        child: Slider(
                          value: _scale.clamp(1.0, _maxScale),
                          min: 1,
                          max: _maxScale,
                          activeColor: _mint,
                          inactiveColor: _line,
                          onChanged: _busy ? null : _zoomTo,
                        ),
                      ),
                      const Icon(Icons.zoom_in_rounded, color: _soft, size: 20),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
                    child: Row(children: [
                      Expanded(child: _ghost(Icons.rotate_right_rounded, tr('Zungusha'), _turn)),
                      const SizedBox(width: 10),
                      Expanded(child: _ghost(Icons.restart_alt_rounded, tr('Rudisha'), _reset)),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20)),
                      child: Row(children: [
                        // The small circle: the same picture, the same move, 56 px.
                        ClipOval(
                          child: SizedBox(
                            width: 56,
                            height: 56,
                            child: FittedBox(
                              child: SizedBox(
                                width: side,
                                height: side,
                                child: ClipRect(
                                  child: OverflowBox(
                                    alignment: Alignment.topLeft,
                                    minWidth: 0,
                                    minHeight: 0,
                                    maxWidth: c.width,
                                    maxHeight: c.height,
                                    child: Transform(transform: _tc.value, child: _photo(c)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            T('Itaonekana hivi', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            T('Kwa wenzako na kwenye simu ya kaunta', style: const TextStyle(color: _soft, fontSize: 12)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ]),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: _bg, shape: const StadiumBorder()),
                onPressed: _busy || _image == null ? null : _save,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: _bg))
                    : T('Hifadhi picha', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _ghost(IconData icon, String label, VoidCallback onTap) => OutlinedButton.icon(
        onPressed: _busy || _image == null ? null : onTap,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: _line),
          backgroundColor: _panel,
          minimumSize: const Size.fromHeight(46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
}

/// Darkens everything outside the circle the avatar will show, with a thin ring.
class _CircleMask extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 - 1; // the avatar shows the whole square as a circle
    final c = size.center(Offset.zero);
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: c, radius: r));
    canvas.drawPath(outside, Paint()..color = const Color(0xAD0B0F0E));
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xD9FFFFFF));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
