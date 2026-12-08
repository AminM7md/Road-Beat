import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../../../core/utils/responsive.dart';

/// Seek / volume bar. Pass design-size values; they scale with the screen.
class InteractiveProgressBar extends StatelessWidget {
  final double progress;
  final double trackHeight;
  final double hitHeight;
  final Color trackColor;
  final Color activeColor;
  final Color? thumbColor;
  final double thumbSize;
  final ValueChanged<double>? onChanged;

  const InteractiveProgressBar({
    super.key,
    required this.progress,
    required this.trackHeight,
    required this.trackColor,
    required this.activeColor,
    this.hitHeight = 28,
    this.thumbColor,
    this.thumbSize = 16,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final track = context.s(trackHeight);
    final hit = math.max(context.s(hitHeight), 16.0);
    final thumb = context.s(thumbSize);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        void handleDx(double dx) {
          if (onChanged == null || maxW <= 0) return;
          onChanged!((dx / maxW).clamp(0.0, 1.0));
        }

        final filledW = maxW * clamped;
        final radius = BorderRadius.circular(track / 2);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => handleDx(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => handleDx(d.localPosition.dx),
          child: SizedBox(
            height: hit,
            width: maxW,
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: maxW,
                  height: track,
                  decoration: BoxDecoration(
                    color: trackColor,
                    borderRadius: radius,
                  ),
                ),
                Container(
                  width: filledW,
                  height: track,
                  decoration: BoxDecoration(
                    color: activeColor,
                    borderRadius: radius,
                  ),
                ),
                if (thumbColor != null)
                  Positioned(
                    left: (filledW - thumb / 2).clamp(
                      0.0,
                      math.max(maxW - thumb, 0.0),
                    ),
                    child: Container(
                      width: thumb,
                      height: thumb,
                      decoration: BoxDecoration(
                        color: thumbColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
