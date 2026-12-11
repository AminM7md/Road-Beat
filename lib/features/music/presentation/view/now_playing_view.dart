import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/app_icon_button.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../home/presentation/view model/home_cuibt.dart';
import '../../../home/presentation/widgets/interactive_progress_bar.dart';
import '../../../home/presentation/widgets/media_artwork_widget.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../view model/music_cubit.dart';
import '../view model/music_state.dart';
import '../widgets/music_cards.dart';

class NowPlayingView extends StatelessWidget {
  const NowPlayingView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicCubit, MusicState>(
      builder: (context, state) {
        final compact = context.isCompact;
        final track = state.currentTrack;

        final artwork = MediaArtworkWidget(
          filePath: track?.artworkPath,
          bytes: track?.coverBytes,
          type: MediaArtworkType.music,
          titleSeed: track?.title,
          borderRadius: BorderRadius.circular(context.s(22)),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _NowPlayingHeader(state: state),
            SizedBox(
              height: context.s(
                compact
                    ? 12
                    : (MediaQuery.sizeOf(context).height < 460 ? 10 : 24),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compactLayout = context.isCompact;
                  final landscape =
                      constraints.maxWidth > constraints.maxHeight;
                  final dense = constraints.maxHeight < context.s(400);

                  if (compactLayout && !landscape) {
                    return Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: AspectRatio(aspectRatio: 1, child: artwork),
                          ),
                        ),
                        SizedBox(height: context.s(dense ? 6 : 14)),
                        _InfoPanel(state: state, compact: true, dense: dense),
                      ],
                    );
                  }

                  final narrowWide = constraints.maxWidth < context.s(820);
                  return Row(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.40,
                        ),
                        child: Center(
                          child: AspectRatio(aspectRatio: 1, child: artwork),
                        ),
                      ),
                      SizedBox(width: context.s(narrowWide ? 18 : 40)),
                      Expanded(
                        child: _InfoPanel(
                          state: state,
                          compact: compactLayout,
                          dense: dense,
                        ),
                      ),
                    ],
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

class _NowPlayingHeader extends StatelessWidget {
  const _NowPlayingHeader({required this.state});

  final MusicState state;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppIconButton(
          asset: AppAssets.backNowPlaying,
          size: 52,
          cornerRadius: 16,
          background: AppColors.backButtonSurface,
          onTap: context.read<HomeCubit>().goBackFromSubScreen,
        ),
        SizedBox(width: context.s(16)),
        Text(
          'NOW PLAYING',
          style: TextStyle(
            color: AppColors.textNowPlayingLabel,
            fontSize: context.fs(13),
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
        SizedBox(width: context.s(12)),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              state.sourceBreadcrumb,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: context.fs(14),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({
    required this.state,
    required this.compact,
    this.dense = false,
  });

  final MusicState state;
  final bool compact;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicCubit>();
    final track = state.currentTrack;
    final titleRow = Row(
      children: [
        Expanded(
          child: Text(
            track?.title ?? 'Select a song',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textBright,
              fontSize: context.fs(
                dense ? (compact ? 20 : 28) : (compact ? 26 : 44),
              ),
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ),
        SizedBox(width: context.s(12)),
        EqualizerBarsWidget(isPlaying: state.isPlaying),
      ],
    );
    final artist = Text(
      track?.artist ?? 'USB Audio',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: AppColors.textArtist,
        fontSize: context.fs(dense ? 15 : (compact ? 17 : 24)),
        fontWeight: FontWeight.w500,
      ),
    );
    final album = Text(
      track == null
          ? 'Open Audio library to import tracks'
          : '${track.album}${track.year != null ? '  ·  ${track.year}' : ''}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: AppColors.textAlbumMeta,
        fontSize: context.fs(dense ? 11 : (compact ? 13 : 15)),
      ),
    );

    void seekTo(double fraction) {
      final totalMs = state.effectiveDuration.inMilliseconds;
      if (totalMs > 0) {
        cubit.seek(Duration(milliseconds: (totalMs * fraction).round()));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Container(
          height: context.s(dense ? 22 : 29),
          padding: EdgeInsets.symmetric(horizontal: context.s(14)),
          decoration: BoxDecoration(
            color: AppColors.qualityPillSurface,
            borderRadius: BorderRadius.circular(context.s(14)),
          ),
          alignment: Alignment.center,
          child: Text(
            track?.formatLabel ?? 'AUDIO  ·  READY',
            style: TextStyle(
              color: AppColors.textQuality,
              fontSize: context.fs(10),
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
        ),
        SizedBox(height: context.s(dense ? 5 : (compact ? 10 : 16))),
        if (compact) ...[
          titleRow,
          SizedBox(height: context.s(6)),
          artist,
          SizedBox(height: context.s(6)),
          album,
          SizedBox(height: context.s(12)),
        ] else
          Expanded(
            child: LayoutBuilder(
              builder: (context, metaBox) => Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: metaBox.maxWidth > 0 ? metaBox.maxWidth : 1,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleRow,
                        SizedBox(height: context.s(dense ? 3 : 6)),
                        artist,
                        SizedBox(height: context.s(dense ? 3 : 6)),
                        album,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        InteractiveProgressBar(
          progress: state.progressFraction,
          trackHeight: dense ? 4 : 6,
          hitHeight: dense ? 22 : 36,
          trackColor: AppColors.seekTrack,
          activeColor: AppColors.accentButton,
          thumbColor: AppColors.seekThumb,
          thumbSize: dense ? 12 : 16,
          onChanged: track == null ? null : seekTo,
        ),
        Row(
          children: [
            Text(
              formatDurationClock(state.position, padMinutes: true),
              style: TextStyle(
                color: AppColors.textTime,
                fontSize: context.fs(dense ? 11 : 13),
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            Text(
              formatDurationClock(state.effectiveDuration, padMinutes: true),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: context.fs(dense ? 11 : 13),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        SizedBox(height: context.s(dense ? 4 : 10)),
        LayoutBuilder(
          builder: (context, constraints) {
            final tightButtons =
                dense || compact || constraints.maxWidth < context.s(380);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppIconButton(
                  asset: AppAssets.npShuffle,
                  iconSize: dense ? 18 : (tightButtons ? 22 : 28),
                  size: dense ? 36 : (tightButtons ? 44 : 60),
                  background: state.isShuffle ? AppColors.railActivePill : null,
                  onTap: cubit.toggleShuffle,
                ),
                AppIconButton(
                  asset: AppAssets.npPrev,
                  iconSize: dense ? 18 : (tightButtons ? 22 : 28),
                  size: dense ? 40 : (tightButtons ? 48 : 68),
                  width: dense ? 44 : (tightButtons ? 52 : 76),
                  cornerRadius: dense ? 20 : (tightButtons ? 24 : 34),
                  onTap: cubit.playPrevious,
                ),
                AppIconButton(
                  asset: state.isPlaying
                      ? AppAssets.npPause
                      : AppAssets.trackPlayDark,
                  iconSize: dense ? 20 : (tightButtons ? 24 : 28),
                  size: dense ? 48 : (tightButtons ? 60 : 88),
                  background: AppColors.accentButton,
                  onTap: () {
                    context.read<VideoCubit>().pauseIfPlaying();
                    try {
                      context.read<BluetoothCubit>().pauseIfPlaying();
                    } catch (_) {}
                    cubit.togglePlayPause();
                  },
                ),
                AppIconButton(
                  asset: AppAssets.npNext,
                  iconSize: dense ? 18 : (tightButtons ? 22 : 28),
                  size: dense ? 40 : (tightButtons ? 48 : 68),
                  width: dense ? 44 : (tightButtons ? 52 : 76),
                  cornerRadius: dense ? 20 : (tightButtons ? 24 : 34),
                  onTap: cubit.playNext,
                ),
                AppIconButton(
                  asset: AppAssets.npRepeat,
                  iconSize: dense ? 18 : (tightButtons ? 22 : 28),
                  size: dense ? 36 : (tightButtons ? 44 : 60),
                  background: state.repeatMode != AudioRepeatMode.off
                      ? AppColors.railActivePill
                      : null,
                  badge: state.repeatMode == AudioRepeatMode.one ? '1' : null,
                  onTap: cubit.cycleRepeatMode,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class NowPlayingDock extends StatelessWidget {
  const NowPlayingDock({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: BlocBuilder<MusicCubit, MusicState>(
        buildWhen: (prev, curr) =>
            prev.nextTrack != curr.nextTrack ||
            prev.volume != curr.volume ||
            prev.isMuted != curr.isMuted,
        builder: (context, state) => context.isCompact
            ? _CompactNowPlayingDock(state: state)
            : _WideNowPlayingDock(state: state),
      ),
    );
  }
}

class _UpNextBlock extends StatelessWidget {
  const _UpNextBlock({required this.state, required this.compact});

  final MusicState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final next = state.nextTrack;
    final art = MediaArtworkWidget(
      filePath: next?.artworkPath,
      bytes: next?.coverBytes,
      type: MediaArtworkType.music,
      titleSeed: next?.title,
      width: context.s(compact ? 48 : 64),
      height: context.s(compact ? 48 : 64),
      borderRadius: BorderRadius.circular(context.s(12)),
    );
    final titles = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compact)
          Text(
            'UP NEXT',
            style: TextStyle(
              color: AppColors.textUpNextLabel,
              fontSize: context.fs(10),
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        Text(
          next?.title ?? 'Queue empty',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textQueueTitle,
            fontSize: context.fs(compact ? 15 : 19),
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: context.s(3)),
        Text(
          next?.artist ?? 'Import tracks to queue',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: context.fs(compact ? 12 : 14),
          ),
        ),
      ],
    );

    return InkWell(
      borderRadius: BorderRadius.circular(context.s(14)),
      onTap: next == null ? null : context.read<MusicCubit>().playNext,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: context.s(8)),
        child: Row(
          children: [
            if (!compact) ...[
              Text(
                'UP NEXT',
                style: TextStyle(
                  color: AppColors.textUpNextLabel,
                  fontSize: context.fs(11),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              SizedBox(width: context.s(28)),
            ],
            art,
            SizedBox(width: context.s(compact ? 12 : 20)),
            Expanded(child: titles),
            if (!compact && next != null && next.duration > Duration.zero)
              Padding(
                padding: EdgeInsets.only(left: context.s(12)),
                child: Text(
                  formatDurationClock(next.duration, padMinutes: true),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: context.fs(14),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WideNowPlayingDock extends StatelessWidget {
  const _WideNowPlayingDock({required this.state});

  final MusicState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicCubit>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final showSlider = constraints.maxWidth / context.s(1) >= 900;

        return Container(
          height: context.s(102),
          padding: EdgeInsets.symmetric(horizontal: context.s(20)),
          decoration: BoxDecoration(
            color: AppColors.dockBackground,
            borderRadius: BorderRadius.circular(context.s(22)),
          ),
          child: Row(
            children: [
              Expanded(child: _UpNextBlock(state: state, compact: false)),
              SizedBox(width: context.s(12)),
              AppIconButton(
                asset: AppAssets.npVolume,
                size: 56,
                opacity: state.isMuted ? 0.45 : 1.0,
                onTap: cubit.toggleMute,
              ),
              SizedBox(width: context.s(8)),
              AppIconButton(
                asset: AppAssets.npMinus,
                iconSize: 22,
                size: 56,
                background: AppColors.volumeStepSurface,
                onTap: () => cubit.stepVolume(-0.1),
              ),
              if (showSlider) ...[
                SizedBox(width: context.s(18)),
                SizedBox(
                  width: context.s(112),
                  child: InteractiveProgressBar(
                    progress: state.effectiveVolume,
                    trackHeight: 5,
                    hitHeight: 28,
                    trackColor: AppColors.nowPlayingVolumeTrack,
                    activeColor: AppColors.accent,
                    onChanged: cubit.setVolume,
                  ),
                ),
                SizedBox(width: context.s(18)),
              ] else
                SizedBox(width: context.s(8)),
              AppIconButton(
                asset: AppAssets.npPlus,
                iconSize: 22,
                size: 56,
                background: AppColors.volumeStepSurface,
                onTap: () => cubit.stepVolume(0.1),
              ),
              if (showSlider) ...[
                SizedBox(width: context.s(12)),
                Text(
                  'VOL',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: context.fs(11),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CompactNowPlayingDock extends StatelessWidget {
  const _CompactNowPlayingDock({required this.state});

  final MusicState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MusicCubit>();

    return Container(
      padding: EdgeInsets.symmetric(horizontal: context.s(12)),
      decoration: BoxDecoration(
        color: AppColors.dockBackground,
        borderRadius: BorderRadius.circular(context.s(20)),
      ),
      child: Row(
        children: [
          Expanded(child: _UpNextBlock(state: state, compact: true)),
          AppIconButton(
            asset: AppAssets.npVolume,
            size: 44,
            opacity: state.isMuted ? 0.45 : 1.0,
            onTap: cubit.toggleMute,
          ),
          AppIconButton(
            asset: AppAssets.npMinus,
            iconSize: 20,
            size: 44,
            background: AppColors.volumeStepSurface,
            onTap: () => cubit.stepVolume(-0.1),
          ),
          SizedBox(width: context.s(6)),
          AppIconButton(
            asset: AppAssets.npPlus,
            iconSize: 20,
            size: 44,
            background: AppColors.volumeStepSurface,
            onTap: () => cubit.stepVolume(0.1),
          ),
        ],
      ),
    );
  }
}
