import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../bluetooth/presentation/view model/bluetooth_state.dart';
import '../../../music/domin/entities/music_track_entity.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../../../music/presentation/view model/music_state.dart';
import '../../../video/domin/entities/video_item_entity.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../../../video/presentation/view model/video_state.dart';
import '../../domin/entities/shell_preferences_entity.dart';
import '../view model/home_cuibt.dart';
import 'media_artwork_widget.dart';

class HomeDashboardContent extends StatefulWidget {
  const HomeDashboardContent({super.key});

  @override
  State<HomeDashboardContent> createState() => _HomeDashboardContentState();
}

class _HomeDashboardContentState extends State<HomeDashboardContent> {
  final Random _rng = Random();
  String? _selectedMusicTrackId;
  String? _selectedVideoItemId;

  static String _sourceBadge(int usbCount, int deviceCount) {
    if (usbCount > 0 && deviceCount > 0) return 'USB & ON DEVICE';
    if (usbCount > 0) return 'EXTERNAL USB';
    if (deviceCount > 0) return 'ON DEVICE';
    return 'LOCAL & USB';
  }

  static String _sourceSubtitle({
    required int total,
    required int usbCount,
    required int deviceCount,
    required String unit,
  }) {
    if (total == 0) return '0 $unit · Connect USB or load from device';
    return '$usbCount USB · $deviceCount Device  ($total $unit)';
  }

  MusicTrackEntity? _pickRandomTrackWithArtwork(List<MusicTrackEntity> tracks) {
    final withArt = tracks.where((t) => t.hasOwnArtwork).toList(growable: false);
    if (withArt.isEmpty) {
      _selectedMusicTrackId = null;
      return null;
    }
    if (_selectedMusicTrackId != null) {
      for (final t in withArt) {
        if (t.id == _selectedMusicTrackId) return t;
      }
    }
    final chosen = withArt[_rng.nextInt(withArt.length)];
    _selectedMusicTrackId = chosen.id;
    return chosen;
  }

  VideoItemEntity? _pickRandomVideoWithThumbnail(List<VideoItemEntity> videos) {
    final withThumb = videos
        .where((v) => v.hasOwnThumbnail)
        .toList(growable: false);
    if (withThumb.isEmpty) {
      _selectedVideoItemId = null;
      return null;
    }
    if (_selectedVideoItemId != null) {
      for (final v in withThumb) {
        if (v.id == _selectedVideoItemId) return v;
      }
    }
    final chosen = withThumb[_rng.nextInt(withThumb.length)];
    _selectedVideoItemId = chosen.id;
    return chosen;
  }

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;

    final musicCard = BlocBuilder<MusicCubit, MusicState>(
      buildWhen: (prev, curr) => prev.tracks != curr.tracks,
      builder: (context, musicState) {
        final chosenTrack = _pickRandomTrackWithArtwork(musicState.tracks);
        return RepaintBoundary(
          child: _MediaHeroCard(
            title: 'Audio',
            subtitle: _sourceSubtitle(
              total: musicState.tracks.length,
              usbCount: musicState.usbTrackCount,
              deviceCount: musicState.deviceTrackCount,
              unit: 'tracks',
            ),
            badgeLabel: _sourceBadge(
              musicState.usbTrackCount,
              musicState.deviceTrackCount,
            ),
            artworkPath: chosenTrack?.artworkPath,
            artworkBytes: chosenTrack?.coverBytes,
            artworkType: MediaArtworkType.music,
            iconAsset: AppAssets.cardMusicBadge,
            onTap: () =>
                context.read<HomeCubit>().navigateTo(RoadBeatSection.music),
          ),
        );
      },
    );

    final videoCard = BlocBuilder<VideoCubit, VideoState>(
      buildWhen: (prev, curr) => prev.videos != curr.videos,
      builder: (context, videoState) {
        final chosenVideo = _pickRandomVideoWithThumbnail(videoState.videos);
        return RepaintBoundary(
          child: _MediaHeroCard(
            title: 'Videos',
            subtitle: _sourceSubtitle(
              total: videoState.videos.length,
              usbCount: videoState.usbVideoCount,
              deviceCount: videoState.deviceVideoCount,
              unit: 'videos',
            ),
            badgeLabel: _sourceBadge(
              videoState.usbVideoCount,
              videoState.deviceVideoCount,
            ),
            artworkPath: chosenVideo?.thumbnailPath,
            artworkBytes: chosenVideo?.thumbnailBytes,
            artworkType: MediaArtworkType.video,
            iconAsset: AppAssets.cardVideoBadge,
            onTap: () =>
                context.read<HomeCubit>().navigateTo(RoadBeatSection.video),
          ),
        );
      },
    );

    BluetoothCubit? btCubit;
    try {
      btCubit = context.read<BluetoothCubit>();
    } catch (_) {
      btCubit = null;
    }

    final bluetoothCard = btCubit == null
        ? RepaintBoundary(
            child: _MediaHeroCard(
              title: 'Bluetooth',
              subtitle: 'Phone audio · Cover art & controls',
              badgeLabel: 'PHONE AUDIO',
              artworkType: MediaArtworkType.bluetooth,
              iconAsset: AppAssets.cardBluetoothBadge,
              onTap: () => context.read<HomeCubit>().navigateTo(
                RoadBeatSection.bluetooth,
              ),
            ),
          )
        : BlocBuilder<BluetoothCubit, BluetoothState>(
            buildWhen: (prev, curr) =>
                prev.isConnected != curr.isConnected ||
                prev.deviceName != curr.deviceName ||
                prev.title != curr.title ||
                prev.artworkPath != curr.artworkPath ||
                prev.isPlaying != curr.isPlaying,
            builder: (context, btState) {
              final subtitle = btState.isConnected
                  ? (btState.title != null && btState.title!.isNotEmpty
                        ? '${btState.deviceName ?? "Phone"} · ${btState.title}'
                        : '${btState.deviceName ?? "Phone"} · Ready to stream')
                  : 'Connect phone · Direct A2DP audio';
              return RepaintBoundary(
                child: _MediaHeroCard(
                  title: 'Bluetooth',
                  subtitle: subtitle,
                  badgeLabel: btState.isConnected ? 'CONNECTED' : 'PHONE AUDIO',
                  artworkPath: btState.artworkPath,
                  artworkType: MediaArtworkType.bluetooth,
                  iconAsset: AppAssets.cardBluetoothBadge,
                  onTap: () => context.read<HomeCubit>().navigateTo(
                    RoadBeatSection.bluetooth,
                  ),
                ),
              );
            },
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final ultraShort =
            constraints.maxHeight < context.s(compact ? 340 : 300);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your drive. Your soundtrack.',
              maxLines: ultraShort ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: context.fs(
                  ultraShort ? (compact ? 20 : 26) : (compact ? 26 : 36),
                ),
                fontWeight: FontWeight.w600,
                height: 1.15,
              ),
            ),
            SizedBox(height: context.s(ultraShort ? 4 : 8)),
            Text(
              'All your favorites, right here on board.',
              maxLines: ultraShort ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: context.fs(
                  ultraShort ? (compact ? 12 : 14) : (compact ? 14 : 17),
                ),
              ),
            ),
            SizedBox(
              height: context.s(
                ultraShort ? (compact ? 8 : 12) : (compact ? 14 : 24),
              ),
            ),
            Expanded(
              child: compact
                  ? Column(
                      children: [
                        Expanded(child: musicCard),
                        SizedBox(height: context.s(ultraShort ? 8 : 12)),
                        Expanded(child: videoCard),
                        SizedBox(height: context.s(ultraShort ? 8 : 12)),
                        Expanded(child: bluetoothCard),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: musicCard),
                        SizedBox(width: context.s(20)),
                        Expanded(child: videoCard),
                        SizedBox(width: context.s(20)),
                        Expanded(child: bluetoothCard),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _MediaHeroCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badgeLabel;
  final String? artworkPath;
  final Uint8List? artworkBytes;
  final MediaArtworkType artworkType;
  final String iconAsset;
  final VoidCallback onTap;

  const _MediaHeroCard({
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.artworkType,
    required this.iconAsset,
    required this.onTap,
    this.artworkPath,
    this.artworkBytes,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final badgeBox = context.s(compact ? 44 : 56);
    final arrowBox = context.tap(compact ? 48 : 60);

    return ClipRRect(
      borderRadius: BorderRadius.circular(context.s(24)),
      child: Material(
        color: AppColors.heroCardSurface,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              MediaArtworkWidget(
                filePath: artworkPath,
                bytes: artworkBytes,
                type: artworkType,
                titleSeed: title,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.fromRGBO(20, 12, 35, 0.14),
                      Color.fromRGBO(20, 12, 35, 0.96),
                    ],
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, cardBox) {
                  final shortCard =
                      cardBox.maxHeight < context.s(compact ? 135 : 165);
                  if (shortCard) {
                    final compactBadge = context.s(36);
                    final compactArrow = context.s(38);
                    return Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.s(14),
                        vertical: context.s(8),
                      ),
                      child: Center(
                        child: Row(
                          children: [
                            Container(
                              width: compactBadge,
                              height: compactBadge,
                              decoration: BoxDecoration(
                                color: AppColors.heroCardSurface,
                                borderRadius: BorderRadius.circular(
                                  context.s(12),
                                ),
                              ),
                              child: Center(
                                child: SvgIcon(iconAsset, size: 20),
                              ),
                            ),
                            SizedBox(width: context.s(12)),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.textWhite,
                                      fontSize: context.fs(compact ? 18 : 22),
                                      fontWeight: FontWeight.w600,
                                      height: 1.1,
                                    ),
                                  ),
                                  SizedBox(height: context.s(2)),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.textCardSubtitle,
                                      fontSize: context.fs(12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: context.s(8)),
                            Container(
                              width: compactArrow,
                              height: compactArrow,
                              decoration: const BoxDecoration(
                                color: AppColors.accentCardAction,
                                shape: BoxShape.circle,
                              ),
                              child: const Center(
                                child: SvgIcon(
                                  AppAssets.cardArrowRight,
                                  size: 18,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final narrowCard = cardBox.maxWidth < context.s(245);
                  return Padding(
                    padding: EdgeInsets.all(
                      context.s(compact || narrowCard ? 16 : 22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: narrowCard ? context.s(44) : badgeBox,
                              height: narrowCard ? context.s(44) : badgeBox,
                              decoration: BoxDecoration(
                                color: AppColors.heroCardSurface,
                                borderRadius: BorderRadius.circular(
                                  context.s(15),
                                ),
                              ),
                              child: Center(
                                child: SvgIcon(
                                  iconAsset,
                                  size: narrowCard ? 22 : 26,
                                ),
                              ),
                            ),
                            SizedBox(width: context.s(8)),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Container(
                                  height: context.s(30),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: context.s(narrowCard ? 10 : 14),
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.badgeSurface,
                                    borderRadius: BorderRadius.circular(
                                      context.s(15),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          badgeLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: AppColors.textBadge,
                                            fontSize: context.fs(9.5),
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 0.4,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.textWhite,
                                      fontSize: context.fs(
                                        compact
                                            ? 26
                                            : (narrowCard ? 26 : 34),
                                      ),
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
                                      color: AppColors.textCardSubtitle,
                                      fontSize: context.fs(
                                        compact || narrowCard ? 13 : 15,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: context.s(10)),
                            Container(
                              width: narrowCard ? context.tap(48) : arrowBox,
                              height: narrowCard ? context.tap(48) : arrowBox,
                              decoration: const BoxDecoration(
                                color: AppColors.accentCardAction,
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: SvgIcon(
                                  AppAssets.cardArrowRight,
                                  size: narrowCard ? 20 : 24,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
