import 'package:material_ui/material_ui.dart';
import '../constant/app_assets.dart';
import '../theme/colors.dart';
import '../utils/responsive.dart';
import 'svg_icon.dart';

/// Empty-state card with scan / pick actions; buttons wrap on narrow screens.
class EmptyLibraryPlaceholder extends StatelessWidget {
  const EmptyLibraryPlaceholder({
    super.key,
    required this.iconAsset,
    required this.title,
    required this.message,
    required this.scanLabel,
    required this.pickLabel,
    required this.onScan,
    required this.onPick,
  });

  final String iconAsset;
  final String title;
  final String message;
  final String scanLabel;
  final String pickLabel;
  final VoidCallback onScan;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(context.s(16)),
    );
    final buttonPadding = EdgeInsets.symmetric(
      horizontal: context.s(24),
      vertical: context.s(14),
    );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.mediaCardSurface,
        borderRadius: BorderRadius.circular(context.s(24)),
      ),
      padding: EdgeInsets.all(context.s(compact ? 20 : 32)),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: context.s(64),
                height: context.s(64),
                decoration: BoxDecoration(
                  color: AppColors.heroCardSurface,
                  borderRadius: BorderRadius.circular(context.s(18)),
                ),
                child: Center(child: SvgIcon(iconAsset, size: 28)),
              ),
              SizedBox(height: context.s(18)),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: context.fs(compact ? 18 : 22),
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: context.s(8)),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: context.fs(14),
                ),
              ),
              SizedBox(height: context.s(24)),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: context.s(16),
                runSpacing: context.s(12),
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accentButton,
                      foregroundColor: AppColors.iconOnAccent,
                      padding: buttonPadding,
                      shape: buttonShape,
                    ),
                    onPressed: onScan,
                    icon: SvgIcon(AppAssets.trackPlayDark, size: 18),
                    label: Text(
                      scanLabel,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.railActivePill),
                      padding: buttonPadding,
                      shape: buttonShape,
                    ),
                    onPressed: onPick,
                    child: Text(pickLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
