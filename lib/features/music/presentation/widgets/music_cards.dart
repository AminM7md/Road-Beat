import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/app_icon_button.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../home/presentation/widgets/media_artwork_widget.dart';
import '../../domin/entities/music_folder_entity.dart';
import '../../domin/entities/music_track_entity.dart';

class MusicFolderCard extends StatelessWidget {
  final MusicFolderEntity folder;
  final VoidCallback onTap;
  final double? width;
  final double? height;

  const MusicFolderCard({
    super.key,
    required this.folder,
    required this.onTap,
    this.width,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    MusicTrackEntity? coverTrack;
    for (final t in folder.tracks) {
      if (t.hasOwnArtwork) {
        coverTrack = t;
        break;
      }
    }
    final thumbSize = context.s(compact ? 46 : 52);

    return RepaintBoundary(
      child: Material(
        color: AppColors.folderCardSurface,
        borderRadius: BorderRadius.circular(context.s(16)),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.s(16)),
          onTap: onTap,
          child: SizedBox(
            width: width ?? context.s(compact ? 270 : 354),
            height: height ?? context.s(compact ? 72 : 80),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: context.s(16)),
              child: Row(
                children: [
                  if (coverTrack != null)
                    MediaArtworkWidget(
                      filePath: coverTrack.artworkPath,
                      bytes: coverTrack.coverBytes,
                      type: MediaArtworkType.music,
                      titleSeed: folder.name,
                      width: thumbSize,
                      height: thumbSize,
                      borderRadius: BorderRadius.circular(context.s(12)),
                    )
                  else
                    const SvgIcon(AppAssets.folder, size: 30),
                  SizedBox(width: context.s(16)),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          folder.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: context.fs(compact ? 16 : 18),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        SizedBox(height: context.s(4)),
                        Row(
                          children: [
                            Flexible(
                              flex: 0,
                              child: MediaSourceBadge(
                                isFromUsb: folder.isFromUsb,
                                solidOverlay: false,
                              ),
                            ),
                            SizedBox(width: context.s(8)),
                            Expanded(
                              child: Text(
                                '${folder.trackCount} ${folder.trackCount == 1 ? 'track' : 'tracks'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: context.fs(13),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SvgIcon(AppAssets.chevronRight, size: 22),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MusicTrackCard extends StatelessWidget {
  final MusicTrackEntity track;
  final bool isTall;
  final bool isCurrentPlaying;
  final VoidCallback onTapCard;
  final VoidCallback onTapPlay;
  final double? width;
  final double? height;

  const MusicTrackCard({
    super.key,
    required this.track,
    required this.onTapCard,
    required this.onTapPlay,
    this.isTall = false,
    this.isCurrentPlaying = false,
    this.width,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final cardWidth = width ?? context.s(compact ? 222 : 320);
    final cardHeight =
        height ??
        context.s(isTall ? (compact ? 315 : 390) : (compact ? 235 : 250));

    return RepaintBoundary(
      child: Material(
        color: AppColors.mediaCardSurface,
        borderRadius: BorderRadius.circular(context.s(18)),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.s(18)),
          onTap: onTapCard,
          child: SizedBox(
            width: cardWidth,
            height: cardHeight,
            child: Padding(
              padding: EdgeInsets.all(context.s(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: MediaArtworkWidget(
                            filePath: track.artworkPath,
                            bytes: track.coverBytes,
                            type: MediaArtworkType.music,
                            titleSeed: track.title,
                            width: cardWidth,
                            borderRadius: BorderRadius.circular(context.s(12)),
                          ),
                        ),
                        Positioned(
                          left: context.s(8),
                          top: context.s(8),
                          child: MediaSourceBadge(isFromUsb: track.isFromUsb),
                        ),
                        Positioned(
                          right: context.s(10),
                          bottom: context.s(8),
                          child: AppIconButton(
                            asset: isCurrentPlaying
                                ? AppAssets.dockPause
                                : AppAssets.trackPlayDark,
                            iconSize: 18,
                            size: 38,
                            background: AppColors.accentCardAction,
                            onTap: onTapPlay,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: context.s(8)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: context.fs(compact ? 15 : 18),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(height: context.s(3)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: context.fs(13),
                            ),
                          ),
                        ),
                        if (track.duration > Duration.zero)
                          Text(
                            formatDurationClock(track.duration),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: context.fs(11),
                            ),
                          ),
                      ],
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

class EqualizerBarsWidget extends StatefulWidget {
  final bool isPlaying;

  const EqualizerBarsWidget({super.key, required this.isPlaying});

  @override
  State<EqualizerBarsWidget> createState() => _EqualizerBarsWidgetState();
}

class _EqualizerBarsWidgetState extends State<EqualizerBarsWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant EqualizerBarsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static const List<double> _staticHeights = [8, 18, 30, 12, 22];

  @override
  Widget build(BuildContext context) {
    final k = context.s(1);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          final phase = _controller.value * 2 * math.pi;
          return SizedBox(
            width: 40 * k,
            height: 32 * k,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(5, (i) {
                final h = widget.isPlaying
                    ? 8.0 + 22.0 * (0.5 + 0.5 * math.sin(phase + i * 1.15))
                    : _staticHeights[i];
                return Container(
                  width: 4 * k,
                  height: h * k,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              }),
            ),
          );
        },
      ),
    );
  }
}
