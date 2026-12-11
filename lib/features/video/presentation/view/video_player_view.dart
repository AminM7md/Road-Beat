import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/route manger/routes.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/app_icon_button.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../home/presentation/view model/home_cuibt.dart';
import '../../../home/presentation/widgets/interactive_progress_bar.dart';
import '../../../home/presentation/widgets/media_artwork_widget.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../view model/video_cubit.dart';
import '../view model/video_state.dart';
import '../widgets/video_surface.dart';

class VideoPlayerView extends StatelessWidget {
  const VideoPlayerView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VideoCubit, VideoState>(
      buildWhen: (prev, curr) =>
          prev.currentVideo != curr.currentVideo ||
          prev.controller != curr.controller ||
          prev.isControllerInitialized != curr.isControllerInitialized ||
          prev.isPreparingVideo != curr.isPreparingVideo ||
          prev.isUsingPlatformView != curr.isUsingPlatformView ||
          prev.isFullscreenActive != curr.isFullscreenActive ||
          prev.aspectMode != curr.aspectMode,
      builder: (context, state) {
        final videoCubit = context.read<VideoCubit>();
        final homeCubit = context.read<HomeCubit>();
        final compact = context.isCompact;
        final video = state.currentVideo;
        final controller = state.controller;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIconButton(
                  asset: AppAssets.backFolder,
                  size: 52,
                  cornerRadius: 16,
                  background: AppColors.backButtonSurface,
                  onTap: () {
                    homeCubit.goBackFromSubScreen();
                  },
                ),
                SizedBox(width: context.s(compact ? 12 : 20)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video?.title ?? 'Select a video',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: context.fs(compact ? 20 : 25),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: context.s(3)),
                      Text(
                        video != null
                            ? '${video.storageLabel}  /  ${video.folderName}  /  ${video.format}  ·  ${video.resolutionLabel}'
                            : 'External USB & On Device  /  Videos',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: context.fs(13),
                        ),
                      ),
                    ],
                  ),
                ),
                if (video != null) ...[
                  SizedBox(width: context.s(12)),
                  MediaSourceBadge(
                    isFromUsb: video.isFromUsb,
                    labelOverride: video.storageLabel.toUpperCase(),
                    solidOverlay: false,
                  ),
                ],
              ],
            ),
            SizedBox(height: context.s(compact ? 12 : 16)),
            Expanded(
              child: Builder(
                builder: (context) {
                  final showLiveVideo =
                      !state.isFullscreenActive &&
                      controller != null &&
                      state.isControllerInitialized;
                  final content = Stack(
                    fit: StackFit.expand,
                    children: [
                      if (showLiveVideo)
                        GestureDetector(
                          onTap: () {
                            context.read<MusicCubit>().pauseIfPlaying();
                            try {
                              context.read<BluetoothCubit>().pauseIfPlaying();
                            } catch (_) {}
                            videoCubit.togglePlayPause();
                          },
                          child: ColoredBox(
                            color: Colors.black,
                            child: Center(
                              child: KeyedSubtree(
                                key: ObjectKey(controller),
                                child: VideoSurface(
                                  controller: controller,
                                  mode: state.aspectMode,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        MediaArtworkWidget(
                          filePath: video?.thumbnailPath,
                          bytes: video?.thumbnailBytes,
                          type: MediaArtworkType.video,
                          titleSeed: video?.title,
                        ),
                      if (state.isPreparingVideo)
                        Container(
                          color: Colors.black45,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(
                            color: AppColors.accent,
                          ),
                        ),
                      Positioned(
                        left: context.s(20),
                        top: context.s(20),
                        child: Container(
                          height: context.s(28),
                          padding: EdgeInsets.symmetric(
                            horizontal: context.s(14),
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.previewBadgeSurface,
                            borderRadius: BorderRadius.circular(context.s(14)),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'VIDEO PLAYBACK PREVIEW',
                            style: TextStyle(
                              color: AppColors.textPreviewLabel,
                              fontSize: context.fs(9),
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: context.s(20),
                        bottom: context.s(20),
                        child: compact
                            ? AppIconButton(
                                asset: AppAssets.vpFullscreen,
                                size: 48,
                                cornerRadius: 16,
                                background: AppColors.folderCardSurface,
                                onTap: () async {
                                  videoCubit.setFullscreenActive(true);
                                  await Navigator.of(context)
                                      .pushNamed(Routes.videoFullscreen);
                                  videoCubit.setFullscreenActive(false);
                                },
                              )
                            : Material(
                                color: AppColors.folderCardSurface,
                                borderRadius: BorderRadius.circular(
                                  context.s(16),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(
                                    context.s(16),
                                  ),
                                  onTap: () async {
                                    videoCubit.setFullscreenActive(true);
                                    await Navigator.of(context)
                                        .pushNamed(Routes.videoFullscreen);
                                    videoCubit.setFullscreenActive(false);
                                  },
                                  child: Container(
                                    height: context.tap(56),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: context.s(18),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SvgIcon(
                                          AppAssets.vpFullscreen,
                                          size: 24,
                                        ),
                                        SizedBox(width: context.s(12)),
                                        Text(
                                          'Fullscreen',
                                          style: TextStyle(
                                            color: AppColors.textPrimary,
                                            fontSize: context.fs(14),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  );
                  if (showLiveVideo && state.isUsingPlatformView) {
                    return content;
                  }
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(context.s(20)),
                    child: content,
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class VideoPlayerDock extends StatelessWidget {
  const VideoPlayerDock({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: BlocBuilder<VideoCubit, VideoState>(
        builder: (context, state) {
          final videoCubit = context.read<VideoCubit>();

          void seekTo(double fraction) {
            final totalMs = state.effectiveDuration.inMilliseconds;
            if (totalMs > 0) {
              videoCubit.seek(
                Duration(milliseconds: (totalMs * fraction).round()),
              );
            }
          }

          void togglePlay() {
            context.read<MusicCubit>().pauseIfPlaying();
            try {
              context.read<BluetoothCubit>().pauseIfPlaying();
            } catch (_) {}
            videoCubit.togglePlayPause();
          }

          final seekBar = InteractiveProgressBar(
            progress: state.progressFraction,
            trackHeight: 4,
            hitHeight: 24,
            trackColor: AppColors.videoTimelineTrack,
            activeColor: AppColors.videoProgress,
            onChanged: state.currentVideo == null ? null : seekTo,
          );

          Text clock(Duration d) => Text(
            formatDurationClock(d, padMinutes: true),
            style: TextStyle(
              color: AppColors.textVideoTime,
              fontSize: context.fs(15),
              fontWeight: FontWeight.w500,
            ),
          );

          final compact = context.isCompact;
          final btnSize = compact ? 48.0 : 60.0;
          final muteSize = compact ? 44.0 : 56.0;

          final prev = AppIconButton(
            asset: AppAssets.vpPrev,
            size: btnSize,
            onTap: videoCubit.playPrevious,
          );
          final play = AppIconButton(
            asset: state.isPlaying
                ? AppAssets.vpPause
                : AppAssets.trackPlayDark,
            size: btnSize,
            background: AppColors.accentButton,
            onTap: togglePlay,
          );
          final next = AppIconButton(
            asset: AppAssets.vpNext,
            size: btnSize,
            onTap: videoCubit.playNext,
          );
          final mute = AppIconButton(
            asset: AppAssets.vpVolume,
            size: muteSize,
            opacity: state.isMuted ? 0.45 : 1.0,
            onTap: videoCubit.toggleMute,
          );
          Widget modeControl({
            required IconData icon,
            required bool active,
            required String label,
            required VoidCallback onTap,
          }) => Tooltip(
            message: label,
            child: Material(
              color: active ? AppColors.folderCardSurface : Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: SizedBox(
                  width: context.s(btnSize),
                  height: context.s(btnSize),
                  child: Icon(
                    icon,
                    size: context.s(23),
                    color: active
                        ? AppColors.accentButton
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          );

          final shuffle = modeControl(
            icon: Icons.shuffle_rounded,
            active: state.isShuffle,
            label: 'Shuffle ${state.isShuffle ? 'on' : 'off'}',
            onTap: videoCubit.toggleShuffle,
          );
          final repeat = modeControl(
            icon: state.repeatMode == VideoRepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            active: state.repeatMode != VideoRepeatMode.off,
            label: 'Repeat ${state.repeatMode.name}',
            onTap: videoCubit.cycleRepeatMode,
          );

          return LayoutBuilder(
            builder: (context, constraints) {
              final units = constraints.maxWidth / context.s(1);
              final tight = compact || units < 900;

              if (tight) {
                return Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.s(compact ? 12 : 24),
                    vertical: context.s(6),
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.dockBackground,
                    borderRadius: BorderRadius.circular(context.s(22)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      seekBar,
                      if (compact) ...[
                        Row(
                          children: [
                            clock(state.position),
                            const Spacer(),
                            clock(state.effectiveDuration),
                          ],
                        ),
                        SizedBox(height: context.s(4)),
                        Row(
                          children: [
                            shuffle,
                            SizedBox(width: context.s(4)),
                            const Spacer(),
                            prev,
                            SizedBox(width: context.s(10)),
                            play,
                            SizedBox(width: context.s(10)),
                            next,
                            SizedBox(width: context.s(4)),
                            repeat,
                            const Spacer(),
                            mute,
                          ],
                        ),
                      ] else
                        Row(
                          children: [
                            clock(state.position),
                            const Spacer(),
                            shuffle,
                            SizedBox(width: context.s(4)),
                            prev,
                            SizedBox(width: context.s(8)),
                            play,
                            SizedBox(width: context.s(8)),
                            next,
                            SizedBox(width: context.s(4)),
                            repeat,
                            const Spacer(),
                            mute,
                            SizedBox(width: context.s(8)),
                            clock(state.effectiveDuration),
                          ],
                        ),
                    ],
                  ),
                );
              }

              return Container(
                height: context.s(102),
                padding: EdgeInsets.symmetric(horizontal: context.s(24)),
                decoration: BoxDecoration(
                  color: AppColors.dockBackground,
                  borderRadius: BorderRadius.circular(context.s(22)),
                ),
                child: Column(
                  children: [
                    seekBar,
                    Expanded(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Row(
                            children: [
                              clock(state.position),
                              const Spacer(),
                              mute,
                              SizedBox(width: context.s(8)),
                              Text(
                                'STEREO',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: context.fs(11),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(width: context.s(110)),
                              clock(state.effectiveDuration),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              prev,
                              SizedBox(width: context.s(14)),
                              shuffle,
                              SizedBox(width: context.s(14)),
                              play,
                              SizedBox(width: context.s(14)),
                              next,
                              SizedBox(width: context.s(14)),
                              repeat,
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
