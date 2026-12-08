import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../home/presentation/widgets/media_artwork_widget.dart';
import '../../domin/entities/video_folder_entity.dart';
import '../../domin/entities/video_item_entity.dart';

class VideoFolderCard extends StatelessWidget {
  final VideoFolderEntity folder;
  final VoidCallback onTap;
  final double? width;
  final double? height;

  const VideoFolderCard({
    super.key,
    required this.folder,
    required this.onTap,
    this.width,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    VideoItemEntity? coverVideo;
    for (final v in folder.videos) {
      if (v.hasOwnThumbnail) {
        coverVideo = v;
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
                  if (coverVideo != null)
                    MediaArtworkWidget(
                      filePath: coverVideo.thumbnailPath,
                      bytes: coverVideo.thumbnailBytes,
                      type: MediaArtworkType.video,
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
                                '${folder.videoCount} ${folder.videoCount == 1 ? 'video' : 'videos'}',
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
                  const SvgIcon(AppAssets.chevronRight, size: 22),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class VideoItemCard extends StatelessWidget {
  final VideoItemEntity video;
  final bool isTall;
  final VoidCallback onTap;
  final double? width;
  final double? height;

  const VideoItemCard({
    super.key,
    required this.video,
    required this.onTap,
    this.isTall = false,
    this.width,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final cardWidth = width ?? context.s(compact ? 260 : 354);
    final cardHeight =
        height ??
        context.s(isTall ? (compact ? 250 : 330) : (compact ? 190 : 210));

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(context.s(18)),
        child: Material(
          color: AppColors.mediaCardSurface,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: cardWidth,
              height: cardHeight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MediaArtworkWidget(
                          filePath: video.thumbnailPath,
                          bytes: video.thumbnailBytes,
                          type: MediaArtworkType.video,
                          titleSeed: video.title,
                          width: cardWidth,
                        ),
                        Positioned(
                          left: context.s(10),
                          top: context.s(10),
                          child: MediaSourceBadge(isFromUsb: video.isFromUsb),
                        ),
                        Center(
                          child: Container(
                            width: context.s(48),
                            height: context.s(48),
                            decoration: const BoxDecoration(
                              color: AppColors.folderCardSurface,
                              shape: BoxShape.circle,
                            ),
                            child: const Center(
                              child: SvgIcon(
                                AppAssets.videoPlayLight,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                        if (video.duration > Duration.zero)
                          Positioned(
                            right: context.s(14),
                            bottom: context.s(10),
                            child: Container(
                              height: context.s(27),
                              padding: EdgeInsets.symmetric(
                                horizontal: context.s(10),
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.durationBadgeSurface,
                                borderRadius: BorderRadius.circular(
                                  context.s(8),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                formatDurationClock(
                                  video.duration,
                                  padMinutes: true,
                                ),
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: context.fs(12),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.s(16),
                      vertical: context.s(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          video.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: context.fs(compact ? 15 : 18),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: context.s(3)),
                        Text(
                          '${video.storageLabel}  ·  ${video.resolutionLabel}  ·  ${video.folderName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: context.fs(12),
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
