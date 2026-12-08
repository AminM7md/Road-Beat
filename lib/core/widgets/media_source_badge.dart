import 'package:material_ui/material_ui.dart';

import '../constant/app_assets.dart';
import '../theme/colors.dart';
import '../utils/responsive.dart';
import 'svg_icon.dart';

enum MediaSourceFilter {
  all,
  usb,
  device;

  bool matches(bool isFromUsb) {
    return switch (this) {
      MediaSourceFilter.all => true,
      MediaSourceFilter.usb => isFromUsb,
      MediaSourceFilter.device => !isFromUsb,
    };
  }
}

/// Compact badge clearly distinguishing External USB media from On-Device media.
class MediaSourceBadge extends StatelessWidget {
  final bool isFromUsb;
  final String? labelOverride;
  final bool solidOverlay;

  const MediaSourceBadge({
    super.key,
    required this.isFromUsb,
    this.labelOverride,
    this.solidOverlay = true,
  });

  @override
  Widget build(BuildContext context) {
    final text = labelOverride ?? (isFromUsb ? 'USB' : 'ON DEVICE');
    final bgColor = isFromUsb
        ? (solidOverlay
              ? AppColors.accent.withValues(alpha: 0.92)
              : AppColors.qualityPillSurface)
        : (solidOverlay
              ? AppColors.durationBadgeSurface
              : AppColors.chipSurface);
    final fgColor = isFromUsb
        ? (solidOverlay ? AppColors.background : AppColors.textQuality)
        : AppColors.textSecondary;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: context.s(8),
        vertical: context.s(4),
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(context.s(8)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: fgColor,
          fontSize: context.fs(9.5),
          fontWeight: FontWeight.w700,
          letterSpacing: 0.35,
        ),
      ),
    );
  }
}

/// Interactive filter strip allowing instant switching between All, External USB, and On Device media.
class MediaSourceFilterBar extends StatelessWidget {
  final MediaSourceFilter activeFilter;
  final int totalCount;
  final int usbCount;
  final int deviceCount;
  final ValueChanged<MediaSourceFilter> onChanged;
  final bool scrollable;

  const MediaSourceFilterBar({
    super.key,
    required this.activeFilter,
    required this.totalCount,
    required this.usbCount,
    required this.deviceCount,
    required this.onChanged,
    this.scrollable = true,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;

    Widget pill({
      required MediaSourceFilter filter,
      required String label,
      required int count,
      bool showUsbIcon = false,
    }) {
      final selected = activeFilter == filter;
      return Padding(
        padding: EdgeInsets.only(right: context.s(compact ? 8 : 10)),
        child: Material(
          color: selected ? AppColors.accentButton : AppColors.chipSurface,
          borderRadius: BorderRadius.circular(context.s(16)),
          child: InkWell(
            borderRadius: BorderRadius.circular(context.s(16)),
            onTap: () => onChanged(filter),
            child: Container(
              height: context.s(compact ? 32 : 34),
              padding: EdgeInsets.symmetric(
                horizontal: context.s(compact ? 12 : 14),
              ),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showUsbIcon && !selected) ...[
                    const SvgIcon(AppAssets.statusUsb, size: 14),
                    SizedBox(width: context.s(6)),
                  ],
                  Text(
                    '$label ($count)',
                    style: TextStyle(
                      color: selected
                          ? AppColors.background
                          : AppColors.textPrimary,
                      fontSize: context.fs(compact ? 11 : 12),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final filters = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        pill(filter: MediaSourceFilter.all, label: 'All', count: totalCount),
        pill(
          filter: MediaSourceFilter.usb,
          label: compact ? 'USB' : 'External USB',
          count: usbCount,
          showUsbIcon: true,
        ),
        pill(
          filter: MediaSourceFilter.device,
          label: compact ? 'Device' : 'On Device',
          count: deviceCount,
        ),
      ],
    );
    if (!scrollable) return filters;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: filters,
    );
  }
}
