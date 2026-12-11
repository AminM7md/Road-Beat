import 'package:material_ui/material_ui.dart';
import '../theme/colors.dart';
import '../utils/responsive.dart';
import 'svg_icon.dart';

/// One reusable button for every icon control. Size scales with the screen
/// and never drops below the 44dp touch minimum.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.asset,
    required this.onTap,
    this.iconSize = 24,
    this.size = 56,
    this.width,
    this.cornerRadius,
    this.background,
    this.opacity = 1.0,
    this.badge,
  });

  final String asset;
  final VoidCallback? onTap;
  final double iconSize;
  final double size;

  /// Optional wider pill; defaults to a square/circle of [size].
  final double? width;

  /// Null = circle, otherwise rounded rectangle with this radius.
  final double? cornerRadius;
  final Color? background;
  final double opacity;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final side = context.tap(size);
    final w = width == null ? side : context.tap(width!);
    final ShapeBorder shape = cornerRadius == null
        ? const CircleBorder()
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.s(cornerRadius!)),
          );

    return Opacity(
      opacity: opacity,
      child: Material(
        color: background ?? Colors.transparent,
        shape: shape,
        child: InkWell(
          enableFeedback: false,
          customBorder: shape,
          onTap: onTap,
          child: SizedBox(
            width: w,
            height: side,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SvgIcon(asset, size: iconSize),
                if (badge != null)
                  Positioned(
                    right: context.s(10),
                    top: context.s(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge!,
                        style: const TextStyle(
                          color: AppColors.iconOnAccent,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
