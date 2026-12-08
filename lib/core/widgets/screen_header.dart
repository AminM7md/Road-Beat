import 'package:material_ui/material_ui.dart';
import '../constant/app_assets.dart';
import '../theme/colors.dart';
import '../utils/responsive.dart';
import 'app_icon_button.dart';

/// Title + breadcrumb header shared by library and folder screens.
/// On compact screens the [actions] wrap below the title.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.onBack,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: context.fs(compact ? 26 : 34),
            fontWeight: FontWeight.w600,
            height: 1.15,
          ),
        ),
        SizedBox(height: context.s(6)),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: context.fs(compact ? 13 : 15),
          ),
        ),
      ],
    );

    final lead = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onBack != null) ...[
          AppIconButton(
            asset: AppAssets.backFolder,
            onTap: onBack,
            size: 52,
            cornerRadius: 16,
            background: AppColors.backButtonSurface,
          ),
          SizedBox(width: context.s(compact ? 14 : 20)),
        ],
        Expanded(child: titleBlock),
      ],
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          lead,
          if (actions.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: context.s(10)),
              child: Wrap(
                spacing: context.s(10),
                runSpacing: context.s(8),
                children: actions,
              ),
            ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: lead),
        for (final action in actions)
          Padding(
            padding: EdgeInsets.only(left: context.s(12)),
            child: action,
          ),
      ],
    );
  }
}
