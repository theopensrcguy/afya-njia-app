import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The Afya Njia mark for the dark sign-in screens (v0.59.7).
///
/// The bare glyph (no green box: on the dark screen a box would look stuck on),
/// with a soft halo that breathes around the sun, about 3.4 s a breath.
///
/// [opening]: the shop's shelf gathers into the mark. Five category icons pop
/// up one by one (tablets, syrup, injection, supplies, mother and baby), hold a
/// moment, then fly into the A, which gives a small thump; then only the mark
/// is left. It plays on a fresh start, not again within [_quiet] (signing out
/// and back in, switching language), and never with the phone's Reduce Motion.
/// The keypad under it works the whole time: nothing waits for it.
class SignInMark extends StatefulWidget {
  const SignInMark({super.key, this.size = 92, this.opening = false});

  /// Width of the glyph.
  final double size;
  final bool opening;

  @override
  State<SignInMark> createState() => _SignInMarkState();
}

class _SignInMarkState extends State<SignInMark> with TickerProviderStateMixin {
  static DateTime? _lastOpening;
  static const _quiet = Duration(minutes: 10);

  // Where each icon pops up, from the mark's centre, in glyph widths.
  static const _icons = [
    (Icons.medication_rounded, Offset(-.86, .26)),
    (Icons.medication_liquid_rounded, Offset(-.64, -.36)),
    (Icons.vaccines_rounded, Offset(0, -.66)),
    (Icons.medical_services_rounded, Offset(.64, -.36)),
    (Icons.child_care_rounded, Offset(.86, .26)),
  ];
  static const _total = 3.0; // seconds, the whole opening
  static const _life = 2.4; // seconds, one icon's life
  static const _stagger = .15;

  late final AnimationController _halo = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  AnimationController? _open;

  @override
  void initState() {
    super.initState();
    final last = _lastOpening;
    if (widget.opening && (last == null || DateTime.now().difference(last) > _quiet)) {
      _lastOpening = DateTime.now();
      _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000))..forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _halo.stop();
      _open?.value = 1;
    } else if (!_halo.isAnimating) {
      _halo.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _halo.dispose();
    _open?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final open = _open;
    final mark = _glyph(s);
    if (open == null) return mark;
    // v0.59.9: the box is only the mark; the icons fly outside it (Clip.none), so
    // no empty room is left around the mark once they've gone into it.
    final w = s, h = s;
    final icon = s * .36;
    return SizedBox(
      width: w,
      height: h,
      child: AnimatedBuilder(
        animation: open,
        builder: (context, _) {
          final t = open.value * _total;
          // The thump as the last icons arrive.
          final thump = math.sin(((t - 2.35) / .45).clamp(0.0, 1.0) * math.pi) * .07;
          return Stack(clipBehavior: Clip.none, children: [
            Positioned(left: 0, top: 0, child: Transform.scale(scale: 1 + thump, child: mark)),
            for (var i = 0; i < _icons.length; i++) _icon(i, t, w, h, s, icon),
          ]);
        },
      ),
    );
  }

  Widget _icon(int i, double t, double w, double h, double s, double size) {
    final p = ((t - i * _stagger) / _life).clamp(0.0, 1.0);
    if (p == 0 || p == 1) return const SizedBox.shrink();
    final (data, at) = _icons[i];
    double scale, opacity, travel;
    if (p < .14) {
      final q = Curves.easeOutBack.transform(p / .14);
      scale = .2 + .8 * q;
      opacity = (p / .1).clamp(0.0, 1.0);
      travel = 0;
    } else if (p < .62) {
      scale = 1;
      opacity = 1;
      travel = 0;
    } else {
      final q = Curves.easeInCubic.transform((p - .62) / .38);
      scale = 1 - .85 * q;
      opacity = 1 - q;
      travel = q;
    }
    final home = Offset(at.dx * s, at.dy * s);
    final target = Offset(0, s * .12); // into the A, under the sun
    final c = Offset.lerp(home, target, travel)!;
    return Positioned(
      left: w / 2 + c.dx - size / 2,
      top: h / 2 + c.dy - size / 2,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF2C4A40),
              border: Border.all(color: const Color(0xFF3D6B5C)),
            ),
            child: Icon(data, size: size * .55, color: const Color(0xFF9FE1CB)),
          ),
        ),
      ),
    );
  }

  /// The glyph with its halo. The sun sits at (50%, 17.3%) of the glyph image.
  Widget _glyph(double s) {
    return SizedBox(
      width: s,
      height: s,
      child: Stack(clipBehavior: Clip.none, children: [
        AnimatedBuilder(
          animation: _halo,
          builder: (context, _) {
            final b = Curves.easeInOut.transform(_halo.value);
            final r = s * (.2 + .03 * b);
            return Positioned(
              left: s * .5 - r,
              top: s * .173 - r,
              child: Container(
                width: r * 2,
                height: r * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    const Color(0xFFFFD27A).withValues(alpha: .22 + .2 * b),
                    const Color(0xFFFFD27A).withValues(alpha: 0),
                  ]),
                ),
              ),
            );
          },
        ),
        Image.asset('assets/brand/afya-glyph.png', width: s, height: s, filterQuality: FilterQuality.medium),
      ]),
    );
  }
}
