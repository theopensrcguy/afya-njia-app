import 'package:flutter/material.dart';

/// v0.66 The QR code to https://afyanjia.saola.co.tz/afya, printed under the
/// receipt's health tip. The address never changes, so the code is drawn from
/// its fixed pattern (made once, error correction M) instead of a QR package;
/// the web prints the same pattern (public/img/afya-qr.svg).
const _rows = [
  '11111110111001110010101111111',
  '10000010000100010110101000001',
  '10111010101101000111101011101',
  '10111010010010011110001011101',
  '10111010001000011110001011101',
  '10000010101011101100001000001',
  '11111110101010101010101111111',
  '00000000011111000010100000000',
  '10100011000001011000100100101',
  '10110001010000001101101100011',
  '00010111100101101001000011101',
  '10000000010000111011101001000',
  '10100110111001101010101100001',
  '11100001110111100101101100011',
  '11010010101000010001010010001',
  '10100101010101000000001010000',
  '01011011110111011001101000001',
  '01000001101010011011101100111',
  '11010111001001110101010101001',
  '00101000111010100001010100000',
  '11000011111111100001111111010',
  '00000000110001111111100011101',
  '11111110110000011010101010001',
  '10000010011001011001100010010',
  '10111010001111011011111111011',
  '10111010000110011100110011101',
  '10111010110010110000010010011',
  '10000010011110000010100101000',
  '11111110111010111001101111001',
];

class AfyaQr extends StatelessWidget {
  const AfyaQr({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: const CustomPaint(painter: _QrPainter()));
}

class _QrPainter extends CustomPainter {
  const _QrPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final n = _rows.length;
    final cell = size.width / n;
    final paint = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      final row = _rows[y];
      for (var x = 0; x < row.length; x++) {
        if (row.codeUnitAt(x) == 49) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + .3, cell + .3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => false;
}
