import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/empty_library_placeholder.dart';
import '../../../../core/widgets/import_menu_button.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../../../core/widgets/screen_header.dart';
import '../../../home/domin/entities/shell_preferences_entity.dart';
import '../../../home/presentation/view model/home_cuibt.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../../domin/entities/video_folder_entity.dart';
import '../../domin/entities/video_item_entity.dart';
import '../view model/video_cubit.dart';
import '../view model/video_state.dart';
import '../widgets/video_cards.dart';

class VideoLibraryView extends StatelessWidget {
  const VideoLibraryView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VideoCubit, VideoState>(
      buildWhen: (previous, current) =>
          previous.isLoading != current.isLoading ||
          previous.videos != current.videos ||
          previous.folders != current.folders ||
          previous.sourceFilter != current.sourceFilter ||
          previous.libraryMode != current.libraryMode,
      builder: (context, state) {
        final videoCubit = context.read<VideoCubit>();
        final homeCubit = context.read<HomeCubit>();
        final compact = context.isCompact;
        final videos = state.filteredVideos;
        final folders = state.filteredFolders;
        final subtitle = switch (state.sourceFilter) {
          MediaSourceFilter.all => 'External USB & On Device  /  Videos',
          MediaSourceFilter.usb => 'External USB  /  Videos',
          MediaSourceFilter.device => 'On Device  /  Videos',
        };

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScreenHeader(
              title: 'Video library',
              subtitle: subtitle,
              actions: [
                ImportMenuButton(
                  label: '+ Import',
                  folderLabel: 'Scan Video / USB Folder',
                  filesLabel: 'Select Video Files',
                  onScanFolder: videoCubit.importVideoFolder,
                  onPickFiles: videoCubit.importVideoFiles,
                ),
              ],
            ),
            SizedBox(height: context.s(compact ? 8 : 12)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MediaSourceFilterBar(
                    activeFilter: state.sourceFilter,
                    totalCount: state.videos.length,
                    usbCount: state.usbVideoCount,
                    deviceCount: state.deviceVideoCount,
                    onChanged: videoCubit.setSourceFilter,
                    scrollable: false,
                  ),
                  _VideoLibraryModeButton(
                    label: 'Folders',
                    count: folders.length,
                    icon: Icons.folder_outlined,
                    selected: state.libraryMode == VideoLibraryMode.folders,
                    onTap: () =>
                        videoCubit.setLibraryMode(VideoLibraryMode.folders),
                  ),
                  SizedBox(width: context.s(10)),
                  _VideoLibraryModeButton(
                    label: 'All videos',
                    count: videos.length,
                    icon: Icons.grid_view_rounded,
                    selected: state.libraryMode == VideoLibraryMode.videos,
                    onTap: () =>
                        videoCubit.setLibraryMode(VideoLibraryMode.videos),
                  ),
                ],
              ),
            ),
            SizedBox(height: context.s(compact ? 10 : 14)),
            Expanded(
              child: state.isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: AppColors.accent),
                    )
                  : state.libraryMode == VideoLibraryMode.videos
                  ? _buildVideosGrid(
                      context,
                      videos,
                      videoCubit,
                      homeCubit,
                      state,
                    )
                  : _buildFoldersGrid(
                      context,
                      folders,
                      videoCubit,
                      homeCubit,
                      state,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildVideosGrid(
    BuildContext context,
    List<VideoItemEntity> videos,
    VideoCubit videoCubit,
    HomeCubit homeCubit,
    VideoState state,
  ) {
    if (videos.isEmpty) {
      return EmptyLibraryPlaceholder(
        iconAsset: AppAssets.cardVideoBadge,
        title: 'No videos found',
        message: 'Connect a USB drive or import a video folder to get started.',
        scanLabel: 'Scan Video Folder',
        pickLabel: 'Select Video Files',
        onScan: videoCubit.importVideoFolder,
        onPick: videoCubit.importVideoFiles,
      );
    }

    final compact = context.isCompact;
    return GridView.builder(
      padding: EdgeInsets.only(bottom: context.s(8)),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: context.s(compact ? 360 : 410),
        mainAxisSpacing: context.s(14),
        crossAxisSpacing: context.s(14),
        childAspectRatio: 1.25,
      ),
      itemCount: videos.length,
      itemBuilder: (context, index) {
        final video = videos[index];
        return VideoItemCard(
          video: video,
          width: double.infinity,
          height: double.infinity,
          onTap: () {
            context.read<MusicCubit>().pauseIfPlaying();
            try {
              context.read<BluetoothCubit>().pauseIfPlaying();
            } catch (_) {}
            videoCubit.openAndPlayVideo(video, queue: videos);
            homeCubit.navigateTo(RoadBeatSection.videoPlayer);
          },
        );
      },
    );
  }

  Widget _buildFoldersGrid(
    BuildContext context,
    List<VideoFolderEntity> folders,
    VideoCubit videoCubit,
    HomeCubit homeCubit,
    VideoState state,
  ) {
    if (folders.isEmpty) {
      return EmptyLibraryPlaceholder(
        iconAsset: AppAssets.cardVideoBadge,
        title: state.sourceFilter == MediaSourceFilter.usb
            ? 'No external USB video folders found'
            : (state.sourceFilter == MediaSourceFilter.device
                  ? 'No video folders on this device'
                  : 'No video folders found yet'),
        message:
            'Connect an external USB drive or select a Videos folder to load MP4, MKV, MOV, and WEBM clips.',
        scanLabel: 'Scan Video Folder',
        pickLabel: 'Select Video Files',
        onScan: videoCubit.importVideoFolder,
        onPick: videoCubit.importVideoFiles,
      );
    }

    final compact = context.isCompact;
    return GridView.builder(
      padding: EdgeInsets.only(bottom: context.s(8)),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: compact ? 640 : context.s(420),
        mainAxisExtent: context.s(compact ? 82 : 90),
        mainAxisSpacing: context.s(12),
        crossAxisSpacing: context.s(14),
      ),
      itemCount: folders.length,
      itemBuilder: (context, index) {
        final folder = folders[index];
        return VideoFolderCard(
          folder: folder,
          width: double.infinity,
          height: double.infinity,
          onTap: () {
            videoCubit.selectFolder(folder);
            homeCubit.navigateTo(RoadBeatSection.videoFolder);
          },
        );
      },
    );
  }
}

class _VideoLibraryModeButton extends StatelessWidget {
  const _VideoLibraryModeButton({
    required this.label,
    required this.count,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accentButton : AppColors.folderCardSurface,
      borderRadius: BorderRadius.circular(context.s(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.s(14)),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.s(14),
            vertical: context.s(9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: AppColors.textPrimary, size: context.s(19)),
              SizedBox(width: context.s(7)),
              Text(
                '$label ($count)',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: context.fs(13),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
