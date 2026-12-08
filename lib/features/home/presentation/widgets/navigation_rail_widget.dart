import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../domin/entities/shell_preferences_entity.dart';

/// Left rail for wide screens. Scrolls if the screen is very short.
class RoadBeatNavigationRail extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<RoadBeatSection> onSelectSection;

  const RoadBeatNavigationRail({
    super.key,
    required this.activeIndex,
    required this.onSelectSection,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: context.s(104),
      color: AppColors.railBackground,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: context.s(12)),
                child: Column(
                  children: [
                    SizedBox(height: context.s(26)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Road\nBeat',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.accent,
                          fontSize: context.fs(19),
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                    ),
                    SizedBox(height: context.s(5)),
                    Text(
                      'DRIVE',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: context.fs(9),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                    SizedBox(height: context.s(48)),
                    _RailNavItem(
                      label: 'Home',
                      iconAsset: activeIndex == 0
                          ? AppAssets.navHomeActive
                          : AppAssets.navHomeInactive,
                      isActive: activeIndex == 0,
                      onTap: () => onSelectSection(RoadBeatSection.home),
                    ),
                    SizedBox(height: context.s(24)),
                    _RailNavItem(
                      label: 'Music',
                      iconAsset: activeIndex == 1
                          ? AppAssets.navMusicActive
                          : AppAssets.navMusicInactive,
                      isActive: activeIndex == 1,
                      onTap: () => onSelectSection(RoadBeatSection.music),
                    ),
                    SizedBox(height: context.s(24)),
                    _RailNavItem(
                      label: 'Video',
                      iconAsset: activeIndex == 2
                          ? AppAssets.navVideoActive
                          : AppAssets.navVideoInactive,
                      isActive: activeIndex == 2,
                      onTap: () => onSelectSection(RoadBeatSection.video),
                    ),
                    const Spacer(),
                    SizedBox(height: context.s(24)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailNavItem extends StatelessWidget {
  final String label;
  final String iconAsset;
  final bool isActive;
  final VoidCallback onTap;

  const _RailNavItem({
    required this.label,
    required this.iconAsset,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? AppColors.railActivePill : Colors.transparent,
      borderRadius: BorderRadius.circular(context.s(20)),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.s(20)),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: context.s(72),
            maxWidth: context.s(72),
            minHeight: context.tap(76),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: context.s(6)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SvgIcon(iconAsset, size: 26),
                SizedBox(height: context.s(6)),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isActive
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                    fontSize: context.fs(11),
                    fontWeight: FontWeight.w500,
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

/// Bottom navigation for compact / portrait screens.
class RoadBeatBottomNav extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<RoadBeatSection> onSelectSection;

  const RoadBeatBottomNav({
    super.key,
    required this.activeIndex,
    required this.onSelectSection,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.railBackground,
      padding: EdgeInsets.symmetric(
        horizontal: context.s(12),
        vertical: context.s(8),
      ),
      child: Row(
        children: [
          _BottomNavItem(
            label: 'Home',
            iconAsset: activeIndex == 0
                ? AppAssets.navHomeActive
                : AppAssets.navHomeInactive,
            isActive: activeIndex == 0,
            onTap: () => onSelectSection(RoadBeatSection.home),
          ),
          _BottomNavItem(
            label: 'Music',
            iconAsset: activeIndex == 1
                ? AppAssets.navMusicActive
                : AppAssets.navMusicInactive,
            isActive: activeIndex == 1,
            onTap: () => onSelectSection(RoadBeatSection.music),
          ),
          _BottomNavItem(
            label: 'Video',
            iconAsset: activeIndex == 2
                ? AppAssets.navVideoActive
                : AppAssets.navVideoInactive,
            isActive: activeIndex == 2,
            onTap: () => onSelectSection(RoadBeatSection.video),
          ),
        ],
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  final String label;
  final String iconAsset;
  final bool isActive;
  final VoidCallback onTap;

  const _BottomNavItem({
    required this.label,
    required this.iconAsset,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.s(4)),
        child: Material(
          color: isActive ? AppColors.railActivePill : Colors.transparent,
          borderRadius: BorderRadius.circular(context.s(16)),
          child: InkWell(
            borderRadius: BorderRadius.circular(context.s(16)),
            onTap: onTap,
            child: SizedBox(
              height: context.tap(58),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgIcon(iconAsset, size: 24),
                  SizedBox(height: context.s(4)),
                  Text(
                    label,
                    style: TextStyle(
                      color: isActive
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                      fontSize: context.fs(11),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
