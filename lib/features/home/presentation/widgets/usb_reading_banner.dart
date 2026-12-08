import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../view model/home_cuibt.dart';

/// Displays live external USB reading progress, multi-USB drive names,
/// and discovered external USB audio/video counts whenever 1+ USBs are connected.
class UsbReadingBanner extends StatelessWidget {
  const UsbReadingBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final homeState = context.watch<HomeCubit>().state;
    if (!homeState.isUsbConnected) {
      return const SizedBox.shrink();
    }

    final (musicLoading, usbAudioCount) = context.select<MusicCubit, (bool, int)>(
      (c) => (c.state.isLoading, c.state.usbTrackCount),
    );
    final (videoLoading, usbVideoCount) = context.select<VideoCubit, (bool, int)>(
      (c) => (c.state.isLoading, c.state.usbVideoCount),
    );
    final compact = context.isCompact;

    final isReading = musicLoading || videoLoading;
    final names = homeState.connectedUsbNames;
    final driveSummary = names.isEmpty ? 'USB Drive' : names.join(', ');
    final multiCount = names.length;

    final String statusText;
    if (isReading) {
      statusText = multiCount > 1
          ? 'Reading $multiCount external USBs: $driveSummary...'
          : 'Reading external USB: $driveSummary...';
    } else if (homeState.usbNeedsAccess) {
      statusText = multiCount > 1
          ? '$multiCount USB drives ($driveSummary) · Allow access to read files'
          : 'External USB ($driveSummary) · Allow access to read files';
    } else {
      final prefix = multiCount > 1
          ? '$multiCount USBs ($driveSummary)'
          : driveSummary;
      statusText =
          '$prefix  ·  $usbAudioCount audio · $usbVideoCount video';
    }

    void onBannerTap() {
      final homeCubit = context.read<HomeCubit>();
      if (homeState.usbNeedsAccess) {
        homeCubit.requestUsbAccess();
      } else if (!isReading) {
        homeCubit.refreshUsbStatus();
        context.read<MusicCubit>().refreshLibrary();
        context.read<VideoCubit>().refreshLibrary();
      }
    }

    return Padding(
      padding: EdgeInsets.only(top: context.s(compact ? 8 : 12)),
      child: Material(
        color: AppColors.folderCardSurface,
        borderRadius: BorderRadius.circular(context.s(14)),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.s(14)),
          onTap: onBannerTap,
          child: Container(
            constraints: BoxConstraints(minHeight: context.tap(40)),
            padding: EdgeInsets.symmetric(
              horizontal: context.s(compact ? 12 : 16),
              vertical: context.s(6),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(context.s(14)),
              border: Border.all(
                color: AppColors.accent.withValues(
                  alpha: isReading || homeState.usbNeedsAccess ? 0.55 : 0.22,
                ),
              ),
            ),
            child: Row(
              children: [
                if (isReading)
                  SizedBox(
                    width: context.s(16),
                    height: context.s(16),
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  )
                else
                  const SvgIcon(AppAssets.statusUsb, size: 18),
                SizedBox(width: context.s(10)),
                if (!compact) ...[
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.s(8),
                      vertical: context.s(3),
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.qualityPillSurface,
                      borderRadius: BorderRadius.circular(context.s(8)),
                    ),
                    child: Text(
                      isReading
                          ? 'READING USB'
                          : (multiCount > 1 ? '$multiCount USB' : 'USB'),
                      style: TextStyle(
                        color: AppColors.textQuality,
                        fontSize: context.fs(10),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  SizedBox(width: context.s(10)),
                ],
                Expanded(
                  child: Text(
                    statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: context.fs(compact ? 12 : 13),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (homeState.usbNeedsAccess && !isReading) ...[
                  SizedBox(width: context.s(8)),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.s(10),
                      vertical: context.s(4),
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentButton,
                      borderRadius: BorderRadius.circular(context.s(10)),
                    ),
                    child: Text(
                      'Allow USB',
                      style: TextStyle(
                        color: AppColors.background,
                        fontSize: context.fs(11),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
