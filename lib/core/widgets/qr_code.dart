import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../theme/mabar_theme.dart';

/// `.qrbox` — QR di kotak putih berpadding 14 (zona tenang) dan tepi `line`. Isinya hanya [data]; dipakai sheet
/// undangan co-host (24f). Painter sendiri di atas paket `qr` (hanya matriks modul), tanpa paket render.
class MabarQrCode extends StatelessWidget {
  final String data;

  /// Sisi area modul (tanpa padding); frame 24f = 203.
  final double size;

  const MabarQrCode({super.key, required this.data, this.size = 203});

  @override
  Widget build(BuildContext context) {
    final image = QrImage(QrCode(payload: QrPayload.fromString(data), errorCorrectLevel: QrErrorCorrectLevel.medium));
    return Semantics(
      label: 'QR link co-host',
      image: true,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: MabarColors.line),
        ),
        child: CustomPaint(size: Size.square(size), painter: _QrPainter(image)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage image;
  const _QrPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    final cell = size.width / n;
    final paint = Paint()
      ..color = MabarColors.ink
      ..isAntiAlias = false;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (image.isDark(r, c)) {
          canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell + 0.5, cell + 0.5), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image;
}
