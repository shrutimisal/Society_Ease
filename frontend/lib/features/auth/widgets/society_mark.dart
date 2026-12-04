import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Compact residential mark: a small building group on a black tile.
class SocietyMark extends StatelessWidget {
  const SocietyMark({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: CustomPaint(
        painter: const _SkylinePainter(),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _SkylinePainter extends CustomPainter {
  const _SkylinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final building = Paint()..color = Colors.white;
    final window = Paint()..color = AppColors.blue;
    final width = size.width;
    final height = size.height;

    final blocks = <Rect>[
      Rect.fromLTWH(width * 0.22, height * 0.44, width * 0.16, height * 0.30),
      Rect.fromLTWH(width * 0.41, height * 0.30, width * 0.18, height * 0.44),
      Rect.fromLTWH(width * 0.62, height * 0.48, width * 0.15, height * 0.26),
    ];

    for (final block in blocks) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(block, const Radius.circular(1.5)),
        building,
      );
    }

    canvas.drawRect(
      Rect.fromLTWH(width * 0.20, height * 0.74, width * 0.60, height * 0.035),
      building,
    );

    final windows = <Rect>[
      Rect.fromLTWH(
        width * 0.455,
        height * 0.38,
        width * 0.035,
        height * 0.035,
      ),
      Rect.fromLTWH(width * 0.51, height * 0.38, width * 0.035, height * 0.035),
      Rect.fromLTWH(
        width * 0.455,
        height * 0.46,
        width * 0.035,
        height * 0.035,
      ),
      Rect.fromLTWH(width * 0.51, height * 0.46, width * 0.035, height * 0.035),
      Rect.fromLTWH(
        width * 0.455,
        height * 0.54,
        width * 0.035,
        height * 0.035,
      ),
      Rect.fromLTWH(width * 0.51, height * 0.54, width * 0.035, height * 0.035),
    ];

    for (final pane in windows) {
      canvas.drawRect(pane, window);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
