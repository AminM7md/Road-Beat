import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Screen classification used by every widget so the UI adapts to any size.
///
/// * Wide (landscape head-unit / tablet / desktop): scales the 1280x720 design.
/// * Compact (portrait or narrow window): scales a ~412dp wide phone layout.
class Responsive {
  const Responsive(this.size);

  final Size size;

  factory Responsive.of(BuildContext context) =>
      Responsive(MediaQuery.sizeOf(context));

  bool get isPortrait => size.height > size.width;

  bool get isCompact => size.width < 640 || isPortrait;

  double get scale {
    if (isCompact) {
      return (size.width / 412).clamp(0.8, 1.3).toDouble();
    }
    return math
        .min(size.width / 1280, size.height / 720)
        .clamp(0.75, 1.6)
        .toDouble();
  }
}

extension ResponsiveContext on BuildContext {
  Responsive get r => Responsive.of(this);

  bool get isCompact => r.isCompact;

  /// Scales a layout dimension (width, height, padding, radius, icon size).
  double s(double value) => value * r.scale;

  /// Scales a font size. Never shrinks below 90% (and never below 11 for
  /// already-small labels) so text stays readable on small screens.
  double fs(double value) {
    final k = r.scale.clamp(0.9, 1.4).toDouble();
    return math.max(value * k, math.min(value, 11));
  }

  /// Scales a touch target but never below the 44dp accessibility minimum.
  double tap(double value) => math.max(s(value), 44.0);
}
