import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/app_icon_button.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../bluetooth/presentation/view model/bluetooth_state.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../../../music/presentation/view model/music_state.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../../../video/presentation/view model/video_state.dart';
import '../../../video/domin/entities/video_item_entity.dart';
import '../../domin/entities/shell_preferences_entity.dart';
import '../view model/home_cuibt.dart';
import '../view model/home_state.dart';
import 'interactive_progress_bar.dart';
import 'media_artwork_widget.dart';

class StandardPlaybackDock extends StatelessWidget {
  const StandardPlaybackDock({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: BlocBuilder<MusicCubit, MusicState>(
        builder: (context, state) => context.isCompact
            ? _CompactDock(state: state)
            : _WideDock(state: state),
      ),
    );
  }
}

BluetoothCubit? _maybeBluetooth(BuildContext context) {
  try {
    return context.read<BluetoothCubit>();
  } catch (_) {
    return null;
  }
}

class HomePlaybackDock extends StatelessWidget {
  const HomePlaybackDock({super.key});

  @override
  Widget build(BuildContext context) {
    final btCubit = _maybeBluetooth(context);
    return BlocBuilder<HomeCubit, HomeState>(
      builder: (context, homeState) => BlocBuilder<MusicCubit, MusicState>(
        builder: (context, musicState) => BlocBuilder<VideoCubit, VideoState>(
          builder: (context, videoState) {
            Widget buildForStates(BluetoothState? btState) {
              final previous = homeState.previousSection;
              final btActive =
                  btState != null &&
                  !musicState.isPlaying &&
                  !videoState.isPlaying &&
                  (btState.isPlaying ||
                      (previous == RoadBeatSection.bluetooth &&
                          btState.isConnected));
              if (btActive) {
                return _HomeBluetoothDock(state: btState);
              }

              final lastMediaWasVideo =
                  previous == RoadBeatSection.video ||
                  previous == RoadBeatSection.videoFolder ||
                  previous == RoadBeatSection.videoPlayer ||
                  previous == RoadBeatSection.videoFullscreen;
              final useVideo = musicState.isPlaying != videoState.isPlaying
                  ? videoState.isPlaying
                  : lastMediaWasVideo
                  ? videoState.currentVideo != null
                  : videoState.currentVideo != null &&
                        musicState.currentTrack == null;

              return useVideo
                  ? _HomeVideoDock(musicState: musicState, state: videoState)
                  : context.isCompact
                  ? _CompactDock(state: musicState)
                  : _WideDock(state: musicState);
            }

            if (btCubit == null) {
              return buildForStates(null);
            }
            return BlocBuilder<BluetoothCubit, BluetoothState>(
              builder: (context, btState) => buildForStates(btState),
            );
          },
        ),
      ),
    );
  }
}

class _HomeBluetoothDock extends StatelessWidget {
  const _HomeBluetoothDock({required this.state});

  final BluetoothState state;

  @override
  Widget build(BuildContext context) {
    final btCubit = context.read<BluetoothCubit>();
    final compact = context.isCompact;
    final buttonSize = compact ? 42.0 : 52.0;

    void openBtTab() =>
        context.read<HomeCubit>().navigateTo(RoadBeatSection.bluetooth);

    Future<void> togglePlay() async {
      await context.read<MusicCubit>().suspendForBluetooth();
      if (!context.mounted) return;
      await context.read<VideoCubit>().suspendForBluetooth();
      if (!context.mounted) return;
      await btCubit.togglePlayPause();
    }

    Widget art(double size) => GestureDetector(
      onTap: openBtTab,
      child: MediaArtworkWidget(
        filePath: state.artworkPath,
        type: MediaArtworkType.bluetooth,
        titleSeed: state.title ?? state.deviceName,
        width: context.s(size),
        height: context.s(size),
        borderRadius: BorderRadius.circular(context.s(12)),
      ),
    );

    Widget info(bool isCompact) => InkWell(
      onTap: openBtTab,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: context.fs(isCompact ? 14 : 16),
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: context.s(3)),
          Text(
            '${state.displayArtist}  ·  Bluetooth',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: context.fs(12),
            ),
          ),
        ],
      ),
    );

    return Container(
      height: compact ? null : context.s(98),
      padding: EdgeInsets.symmetric(
        horizontal: context.s(compact ? 10 : 16),
        vertical: context.s(compact ? 8 : 10),
      ),
      decoration: BoxDecoration(
        color: AppColors.dockBackground,
        borderRadius: BorderRadius.circular(context.s(22)),
      ),
      child: compact
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    art(48),
                    SizedBox(width: context.s(10)),
                    Expanded(child: info(true)),
                    AppIconButton(
                      asset: AppAssets.dockPrev,
                      size: buttonSize,
                      onTap: btCubit.playPrevious,
                    ),
                    AppIconButton(
                      asset: state.isPlaying
                          ? AppAssets.dockPause
                          : AppAssets.trackPlayDark,
                      size: buttonSize,
                      background: AppColors.accentButton,
                      onTap: togglePlay,
                    ),
                    AppIconButton(
                      asset: AppAssets.dockNext,
                      size: buttonSize,
                      onTap: btCubit.playNext,
                    ),
                  ],
                ),
                SizedBox(height: context.s(5)),
                InteractiveProgressBar(
                  progress: state.progressFraction,
                  trackHeight: 3,
                  hitHeight: 18,
                  trackColor: AppColors.dockTimelineTrack,
                  activeColor: AppColors.accentButton,
                  onChanged: state.duration <= Duration.zero
                      ? null
                      : (f) => btCubit.seek(
                          Duration(
                            milliseconds: (state.duration.inMilliseconds * f)
                                .round(),
                          ),
                        ),
                ),
              ],
            )
          : Row(
              children: [
                art(66),
                SizedBox(width: context.s(14)),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      info(false),
                      SizedBox(height: context.s(5)),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: context.s(300)),
                        child: InteractiveProgressBar(
                          progress: state.progressFraction,
                          trackHeight: 3,
                          hitHeight: 16,
                          trackColor: AppColors.dockTimelineTrack,
                          activeColor: AppColors.accentButton,
                          onChanged: state.duration <= Duration.zero
                              ? null
                              : (f) => btCubit.seek(
                                  Duration(
                                    milliseconds:
                                        (state.duration.inMilliseconds * f)
                                            .round(),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: context.s(10)),
                AppIconButton(
                  asset: AppAssets.dockPrev,
                  size: 56,
                  onTap: btCubit.playPrevious,
                ),
                SizedBox(width: context.s(6)),
                AppIconButton(
                  asset: state.isPlaying
                      ? AppAssets.dockPause
                      : AppAssets.trackPlayDark,
                  size: 62,
                  background: AppColors.accentButton,
                  onTap: togglePlay,
                ),
                SizedBox(width: context.s(6)),
                AppIconButton(
                  asset: AppAssets.dockNext,
                  size: 56,
                  onTap: btCubit.playNext,
                ),
                SizedBox(width: context.s(16)),
                Text(
                  'BLUETOOTH',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: context.fs(11),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(width: context.s(16)),
                AppIconButton(
                  asset: AppAssets.dockVolume,
                  size: 48,
                  opacity: state.isMuted ? 0.45 : 1,
                  onTap: btCubit.toggleMute,
                ),
                SizedBox(
                  width: context.s(100),
                  child: InteractiveProgressBar(
                    progress: state.effectiveVolume,
                    trackHeight: 4,
                    hitHeight: 24,
                    trackColor: AppColors.volumeTrack,
                    activeColor: AppColors.accent,
                    onChanged: btCubit.setVolume,
                  ),
                ),
              ],
            ),
    );
  }
}

class _HomeVideoDock extends StatelessWidget {
  const _HomeVideoDock({required this.musicState, required this.state});

  final MusicState musicState;
  final VideoState state;

  @override
  Widget build(BuildContext context) {
    final videoCubit = context.read<VideoCubit>();
    final musicCubit = context.read<MusicCubit>();
    final video = state.currentVideo;
    final compact = context.isCompact;
    final buttonSize = compact ? 42.0 : 52.0;

    Widget playerButton({
      required String asset,
      required VoidCallback onTap,
      bool play = false,
    }) => AppIconButton(
      asset: asset,
      size: buttonSize,
      background: play ? AppColors.accentButton : null,
      onTap: onTap,
    );

    void togglePlay() {
      musicCubit.pauseIfPlaying();
      _maybeBluetooth(context)?.pauseIfPlaying();
      videoCubit.togglePlayPause();
    }

    return Container(
      height: compact ? null : context.s(96),
      padding: EdgeInsets.symmetric(
        horizontal: context.s(compact ? 10 : 16),
        vertical: context.s(compact ? 8 : 10),
      ),
      decoration: BoxDecoration(
        color: AppColors.dockBackground,
        borderRadius: BorderRadius.circular(context.s(22)),
      ),
      child: compact
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _videoArtwork(context, video, 48),
                    SizedBox(width: context.s(10)),
                    Expanded(child: _videoInfo(context, video, true)),
                    playerButton(
                      asset: AppAssets.vpPrev,
                      onTap: videoCubit.playPrevious,
                    ),
                    playerButton(
                      asset: state.isPlaying
                          ? AppAssets.vpPause
                          : AppAssets.trackPlayDark,
                      onTap: togglePlay,
                      play: true,
                    ),
                    playerButton(
                      asset: AppAssets.vpNext,
                      onTap: videoCubit.playNext,
                    ),
                  ],
                ),
                SizedBox(height: context.s(5)),
                InteractiveProgressBar(
                  progress: state.progressFraction,
                  trackHeight: 3,
                  hitHeight: 18,
                  trackColor: AppColors.dockTimelineTrack,
                  activeColor: AppColors.accentButton,
                  onChanged: video == null
                      ? null
                      : (fraction) => videoCubit.seek(
                          Duration(
                            milliseconds:
                                (state.effectiveDuration.inMilliseconds *
                                        fraction)
                                    .round(),
                          ),
                        ),
                ),
              ],
            )
          : Row(
              children: [
                _videoArtwork(context, video, 64),
                SizedBox(width: context.s(14)),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _videoInfo(context, video, false),
                      SizedBox(height: context.s(5)),
                      InteractiveProgressBar(
                        progress: state.progressFraction,
                        trackHeight: 3,
                        hitHeight: 16,
                        trackColor: AppColors.dockTimelineTrack,
                        activeColor: AppColors.accentButton,
                        onChanged: video == null
                            ? null
                            : (fraction) => videoCubit.seek(
                                Duration(
                                  milliseconds:
                                      (state.effectiveDuration.inMilliseconds *
                                              fraction)
                                          .round(),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: context.s(10)),
                playerButton(
                  asset: AppAssets.vpPrev,
                  onTap: videoCubit.playPrevious,
                ),
                playerButton(
                  asset: state.isPlaying
                      ? AppAssets.vpPause
                      : AppAssets.trackPlayDark,
                  onTap: togglePlay,
                  play: true,
                ),
                playerButton(
                  asset: AppAssets.vpNext,
                  onTap: videoCubit.playNext,
                ),
                SizedBox(width: context.s(14)),
                Text(
                  video?.isFromUsb == true ? 'USB VIDEO' : 'VIDEO',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: context.fs(11),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(width: context.s(16)),
                AppIconButton(
                  asset: AppAssets.dockVolume,
                  size: 48,
                  opacity: state.isMuted ? 0.45 : 1,
                  onTap: videoCubit.toggleMute,
                ),
                SizedBox(
                  width: context.s(100),
                  child: InteractiveProgressBar(
                    progress: musicState.effectiveVolume,
                    trackHeight: 4,
                    hitHeight: 24,
                    trackColor: AppColors.volumeTrack,
                    activeColor: AppColors.accent,
                    onChanged: musicCubit.setVolume,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _videoArtwork(
    BuildContext context,
    VideoItemEntity? video,
    double size,
  ) {
    return GestureDetector(
      onTap: video == null
          ? null
          : () => context.read<HomeCubit>().navigateTo(
              RoadBeatSection.videoPlayer,
            ),
      child: MediaArtworkWidget(
        filePath: video?.thumbnailPath,
        bytes: video?.thumbnailBytes,
        type: MediaArtworkType.video,
        titleSeed: video?.title,
        width: context.s(size),
        height: context.s(size),
        borderRadius: BorderRadius.circular(context.s(12)),
      ),
    );
  }

  Widget _videoInfo(
    BuildContext context,
    VideoItemEntity? video,
    bool compact,
  ) {
    return InkWell(
      onTap: video == null
          ? null
          : () => context.read<HomeCubit>().navigateTo(
              RoadBeatSection.videoPlayer,
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            video?.title ?? 'No video loaded',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: context.fs(compact ? 14 : 16),
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: context.s(3)),
          Text(
            video == null
                ? 'Tap to browse videos'
                : '${video.folderName}  ·  ${video.resolutionLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: context.fs(12),
            ),
          ),
        ],
      ),
    );
  }
}

void _seekToFraction(BuildContext context, MusicState state, double fraction) {
  final totalMs = state.effectiveDuration.inMilliseconds;
  if (totalMs > 0) {
    context.read<MusicCubit>().seek(
      Duration(milliseconds: (totalMs * fraction).round()),
    );
  }
}

void _togglePlay(BuildContext context) {
  context.read<VideoCubit>().pauseIfPlaying();
  _maybeBluetooth(context)?.pauseIfPlaying();
  context.read<MusicCubit>().togglePlayPause();
}

void _openNowPlayingOrImport(BuildContext context, MusicState state) {
  if (state.currentTrack == null) {
    context.read<MusicCubit>().importAudioFiles();
  } else {
    context.read<HomeCubit>().navigateTo(RoadBeatSection.nowPlaying);
  }
}

class _TrackInfo extends StatelessWidget {
  const _TrackInfo({required this.state, required this.compact});

  final MusicState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final track = state.currentTrack;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _openNowPlayingOrImport(context, state),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            track?.title ?? 'No audio loaded',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: context.fs(compact ? 16 : 18),
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: context.s(3)),
          Text(
            track != null
                ? '${track.artist}  /  ${track.album}'
                : 'Tap to load audio from USB or device',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: context.fs(compact ? 12 : 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _DockArtwork extends StatelessWidget {
  const _DockArtwork({required this.state, required this.size});

  final MusicState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final track = state.currentTrack;
    return GestureDetector(
      onTap: track == null
          ? null
          : () => context.read<HomeCubit>().navigateTo(
              RoadBeatSection.nowPlaying,
            ),
      child: MediaArtworkWidget(
        filePath: track?.artworkPath,
        bytes: track?.coverBytes,
        type: MediaArtworkType.music,
        titleSeed: track?.title,
        width: context.s(size),
        height: context.s(size),
        borderRadius: BorderRadius.circular(context.s(13)),
      ),
    );
  }
}

class _WideDock extends StatelessWidget {
  const _WideDock({required this.state});

  final MusicState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicCubit>();
    final track = state.currentTrack;

    return LayoutBuilder(
      builder: (context, constraints) {
        final units = constraints.maxWidth / context.s(1);
        final showVolume = units >= 820;
        final showLabels = units >= 1000;

        return Container(
          height: context.s(102),
          padding: EdgeInsets.symmetric(horizontal: context.s(16)),
          decoration: BoxDecoration(
            color: AppColors.dockBackground,
            borderRadius: BorderRadius.circular(context.s(22)),
          ),
          child: Row(
            children: [
              _DockArtwork(state: state, size: 72),
              SizedBox(width: context.s(16)),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TrackInfo(state: state, compact: false),
                    SizedBox(height: context.s(6)),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: context.s(300)),
                      child: InteractiveProgressBar(
                        progress: state.progressFraction,
                        trackHeight: 3,
                        hitHeight: 14,
                        trackColor: AppColors.dockTimelineTrack,
                        activeColor: AppColors.accentButton,
                        onChanged: track == null
                            ? null
                            : (f) => _seekToFraction(context, state, f),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: context.s(12)),
              AppIconButton(
                asset: AppAssets.dockPrev,
                size: 60,
                onTap: cubit.playPrevious,
              ),
              SizedBox(width: context.s(8)),
              AppIconButton(
                asset: state.isPlaying
                    ? AppAssets.dockPause
                    : AppAssets.trackPlayDark,
                size: 66,
                background: AppColors.accentButton,
                onTap: () => _togglePlay(context),
              ),
              SizedBox(width: context.s(8)),
              AppIconButton(
                asset: AppAssets.dockNext,
                size: 60,
                onTap: cubit.playNext,
              ),
              if (showLabels) ...[
                SizedBox(width: context.s(28)),
                Text(
                  track == null
                      ? 'LOCAL & USB'
                      : (track.isFromUsb ? 'USB AUDIO' : 'ON DEVICE'),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: context.fs(12),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(width: context.s(32)),
              ] else
                SizedBox(width: context.s(showVolume ? 20 : 12)),
              AppIconButton(
                asset: AppAssets.dockVolume,
                size: 56,
                opacity: state.isMuted ? 0.45 : 1.0,
                onTap: cubit.toggleMute,
              ),
              if (showVolume) ...[
                SizedBox(width: context.s(12)),
                SizedBox(
                  width: context.s(112),
                  child: InteractiveProgressBar(
                    progress: state.effectiveVolume,
                    trackHeight: 4,
                    hitHeight: 28,
                    trackColor: AppColors.volumeTrack,
                    activeColor: AppColors.accent,
                    onChanged: cubit.setVolume,
                  ),
                ),
              ],
              if (showLabels) ...[
                SizedBox(width: context.s(18)),
                Text(
                  'VOL',
                  style: TextStyle(
                    color: AppColors.textVol,
                    fontSize: context.fs(14),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(width: context.s(12)),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CompactDock extends StatelessWidget {
  const _CompactDock({required this.state});

  final MusicState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicCubit>();
    final track = state.currentTrack;

    return Container(
      padding: EdgeInsets.fromLTRB(
        context.s(12),
        context.s(10),
        context.s(12),
        context.s(4),
      ),
      decoration: BoxDecoration(
        color: AppColors.dockBackground,
        borderRadius: BorderRadius.circular(context.s(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _DockArtwork(state: state, size: 52),
              SizedBox(width: context.s(12)),
              Expanded(child: _TrackInfo(state: state, compact: true)),
              AppIconButton(
                asset: AppAssets.dockPrev,
                size: 44,
                onTap: cubit.playPrevious,
              ),
              AppIconButton(
                asset: state.isPlaying
                    ? AppAssets.dockPause
                    : AppAssets.trackPlayDark,
                size: 52,
                background: AppColors.accentButton,
                onTap: () => _togglePlay(context),
              ),
              AppIconButton(
                asset: AppAssets.dockNext,
                size: 44,
                onTap: cubit.playNext,
              ),
            ],
          ),
          InteractiveProgressBar(
            progress: state.progressFraction,
            trackHeight: 3,
            hitHeight: 20,
            trackColor: AppColors.dockTimelineTrack,
            activeColor: AppColors.accentButton,
            onChanged: track == null
                ? null
                : (f) => _seekToFraction(context, state, f),
          ),
        ],
      ),
    );
  }
}
