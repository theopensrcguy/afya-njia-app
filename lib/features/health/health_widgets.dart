import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/money.dart';
import '../../core/i18n.dart';
import '../saola/saola_parts.dart';

/// v0.59 The pieces every health screen shares (Saola's Afya ya mfumo and
/// Afya ya maduka, the owner's Afya ya duka): a score ring, a trend line,
/// day bars, "what lowers it" with what to do, and an error in plain words.

Color scoreColor(int s) => s >= 90 ? const Color(0xFF2E9E6E) : (s >= 70 ? const Color(0xFFE59A1B) : const Color(0xFFD2503A));

/// The score out of 100 in a ring that draws itself in.
class ScoreRing extends StatelessWidget {
  const ScoreRing({super.key, required this.score, this.size = 120, this.caption});

  final int score;
  final double size;
  final String? caption;

  @override
  Widget build(BuildContext context) => Semantics(
        label: tr('Alama ya afya :n kati ya 100', {'n': score}),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: score / 100),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => SizedBox(
            width: size,
            height: size,
            child: CustomPaint(
              painter: _RingPainter(v, scoreColor(score), size < 70 ? 6 : 11),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('$score', style: TextStyle(fontSize: size * (caption == null ? .34 : .28), fontWeight: FontWeight.w800, color: sInk, height: 1)),
                  if (caption != null) Text(caption!, style: TextStyle(fontSize: math.max(10, size * .09), color: sMuted)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.color, this.stroke);

  final double v;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()
      ..color = const Color(0xFFEEF3F1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color;
}

/// A small trend line through some numbers.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, required this.color, this.height = 28, this.max});

  final List<num> values;
  final Color color;
  final double height;

  /// v0.59.2 the top of the scale; give two lines the same [max] so they compare.
  final num? max;

  @override
  Widget build(BuildContext context) => SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: _SparkPainter(values, color, max)));
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.v, this.color, this.top);

  final List<num> v;
  final Color color;
  final num? top;

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final max = (top ?? v.fold<num>(1, (a, b) => b > a ? b : a)).toDouble().clamp(1, double.infinity);
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = i * size.width / (v.length - 1);
      final y = size.height - 3 - (v[i] / max) * (size.height - 6);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_SparkPainter o) => o.v != v;
}

/// Bars over days, with a label under each; [red] marks a bar (e.g. a day with errors).
class SimpleBars extends StatelessWidget {
  const SimpleBars({super.key, required this.values, required this.labels, this.red, this.height = 110, this.color = const Color(0xFF4F9D7E)});

  final List<num> values;
  final List<String> labels;
  final List<bool>? red;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final max = values.fold<num>(1, (a, b) => b > a ? b : a).toDouble();
    return SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (values[i] > 0) Text('${values[i]}', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: sInk)),
                Flexible(
                  child: FractionallySizedBox(
                    heightFactor: math.max(.02, values[i] / max),
                    child: Container(
                      decoration: BoxDecoration(
                        color: (red != null && red![i]) ? const Color(0xFFE0735E) : (values[i] > 0 ? color : const Color(0xFFE3EAE7)),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(labels[i], maxLines: 1, style: const TextStyle(fontSize: 9.5, color: sMuted)),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// "What lowers the score", each with what to do.
class ReasonList extends StatelessWidget {
  const ReasonList({super.key, required this.reasons});

  final List<Map<String, dynamic>> reasons;

  @override
  Widget build(BuildContext context) {
    if (reasons.isEmpty) {
      return Text('✓ ${tr('Hakuna kitu cha kuangalia.')}', style: const TextStyle(color: sGood, fontWeight: FontWeight.w700));
    }
    return Column(children: [
      for (final r in reasons)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: r['level'] == 'bad' ? pill(tr('Sasa'), sBad, const Color(0xFFFBE9E5)) : pill(tr('Angalia'), sWarn, const Color(0xFFFFF4DC)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['text']}', style: const TextStyle(fontWeight: FontWeight.w700, color: sInk, fontSize: 13.5)),
                const SizedBox(height: 2),
                Text('→ ${r['fix']}', style: const TextStyle(color: sMuted, fontSize: 12.5)),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

/// An error in plain words: kind, why, what to do.
class ExplainBox extends StatelessWidget {
  const ExplainBox({super.key, required this.x});

  final Map<String, dynamic> x;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFFF2F6F4), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          pill('${x['kind_label']}', sDeep, const Color(0xFFE3EFEA)),
          const SizedBox(height: 6),
          Text.rich(TextSpan(style: const TextStyle(fontSize: 12.5, color: sInk, height: 1.35), children: [
            TextSpan(text: '${tr('Kwa nini:')} ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: '${x['why']}'),
          ])),
          const SizedBox(height: 4),
          Text.rich(TextSpan(style: const TextStyle(fontSize: 12.5, color: sInk, height: 1.35), children: [
            TextSpan(text: '${tr('Cha kufanya:')} ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: '${x['fix']}'),
          ])),
        ]),
      );
}

/// A number tile with an optional trend line or bar underneath.
class TrendTile extends StatelessWidget {
  const TrendTile({super.key, required this.label, required this.value, this.sub, this.spark, this.sparkColor = const Color(0xFF2F6FDB), this.bar, this.barColor, this.valueColor});

  final String label;
  final String value;
  final String? sub;
  final List<num>? spark;
  final Color sparkColor;
  final double? bar; // 0..1
  final Color? barColor;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: sMuted)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: valueColor ?? sInk)),
          if (spark != null) Padding(padding: const EdgeInsets.only(top: 6), child: Sparkline(values: spark!, color: sparkColor, height: 24)),
          if (bar != null)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(value: bar!.clamp(0, 1), minHeight: 7, backgroundColor: const Color(0xFFEEF3F1), color: barColor ?? sGood),
              ),
            ),
          if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: const TextStyle(fontSize: 11.5, color: sMuted))),
        ]),
      );
}

/// "TZS 29169.4516" → "TZS 29,169".
String moneyText(String? s) {
  if (s == null || s.isEmpty) return '—';
  final m = RegExp(r'^([A-Z]{3})\s*([0-9.]+)$').firstMatch(s.trim());
  if (m == null) return s;
  final n = double.tryParse(m.group(2)!) ?? 0;
  return '${m.group(1)} ${groupDigits(n.round())}';
}

String agoText(dynamic iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d == null ? '—' : timeAgo(d.toLocal());
}

/// v0.59.1 Tiles two to a row, each row as tall as its tallest tile, so long
/// labels or large text never overflow (a GridView has a fixed height).
Widget tileGrid(List<Widget> tiles, {double gap = 10}) => Column(children: [
      for (var i = 0; i < tiles.length; i += 2)
        Padding(
          padding: EdgeInsets.only(bottom: i + 2 < tiles.length ? gap : 0),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: tiles[i]),
              SizedBox(width: gap),
              Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
            ]),
          ),
        ),
    ]);
