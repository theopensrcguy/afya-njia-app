import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// v0.55 Photos on a slow network.
///
/// While a photo is on its way, its space shimmers (a soft light passing
/// over it) with a small spinner when there's room, so it reads as "coming",
/// not as an empty box. When it arrives it fades in. If it can't load, the
/// [fallback] shows instead (usually the product's drawn pack).
///
/// Photos are kept on the phone after the first load (cached_network_image),
/// so a product seen once doesn't download again. A changed photo has a new
/// link (the server's random key), so the old one is never shown by mistake.
class NetImage extends StatelessWidget {
  const NetImage(this.url, {super.key, this.fit = BoxFit.cover, this.width, this.height, this.fallback, this.cacheWidth});

  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;

  /// What shows when the photo can't load. A pale box by default.
  final Widget? fallback;

  /// Decode at this width (pixels) to save memory for small thumbnails.
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) => CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        width: width,
        height: height,
        memCacheWidth: cacheWidth,
        fadeInDuration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 250),
        fadeOutDuration: Duration.zero,
        placeholder: (_, _) => const LoadingFrame(),
        errorWidget: (_, _, _) => fallback ?? Container(color: const Color(0xFFEFF4F2)),
      );
}

/// The "something is coming" look: a light passing over a pale box, and a
/// small spinner in the middle when the box is big enough to hold one. Still
/// (no light) when the phone asks for less motion.
class LoadingFrame extends StatefulWidget {
  const LoadingFrame({super.key, this.radius = 0});

  final double radius;

  @override
  State<LoadingFrame> createState() => _LoadingFrameState();
}

class _LoadingFrameState extends State<LoadingFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final side = box.biggest.shortestSide;
        final spinner = side.isFinite && side >= 40;
        return AnimatedBuilder(
          animation: _c,
          builder: (_, _) {
            final t = _c.value * 3 - 1; // the light runs from left of the box to right of it
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                gradient: LinearGradient(
                  begin: Alignment(t - 1, -.3),
                  end: Alignment(t + 1, .3),
                  colors: const [Color(0xFFEAF0EE), Color(0xFFF8FBFA), Color(0xFFEAF0EE)],
                  stops: const [.25, .5, .75],
                ),
              ),
              alignment: Alignment.center,
              child: spinner
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF1B7F64), backgroundColor: Color(0x1A0F3D30)))
                  : null,
            );
          },
        );
      });
}
