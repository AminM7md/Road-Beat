import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../../../core/widgets/screen_header.dart';
import '../../../home/domin/entities/shell_preferences_entity.dart';
import '../../../home/presentation/view model/home_cuibt.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../view model/video_cubit.dart';
import '../view model/video_state.dart';
import '../widgets/video_cards.dart';

class VideoFolderView extends StatelessWidget {
  const VideoFolderView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VideoCubit, VideoState>(
      buildWhen: (prev, curr) =>
          prev.selectedFolder != curr.selectedFolder ||
          prev.folders != curr.folders ||
          prev.videos != curr.videos,
      builder: (context, state) {
        final videoCubit = context.read<VideoCubit>();
        final homeCubit = context.read<HomeCubit>();
        final compact = context.isCompact;
        final folder =
            state.selectedFolder ??
            (state.folders.isNotEmpty ? state.folders.first : null);
        final folderVideos = folder?.videos ?? state.videos;
        final isUsb = folder?.isFromUsb ?? false;
        final sourceText = folder?.storageLabel ?? 'On Device';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScreenHeader(
              title: folder?.name ?? 'Video Folder',
              subtitle: '$sourceText  /  Videos  /  Folder',
              onBack: homeCubit.goBackFromSubScreen,
              actions: [
                MediaSourceBadge(
                  isFromUsb: isUsb,
                  labelOverride:
                      '${isUsb ? "USB" : "ON DEVICE"}  ·  ${folderVideos.length} videos',
                  solidOverlay: false,
                ),
              ],
            ),
            SizedBox(height: context.s(compact ? 16 : 32)),
            Expanded(
              child: folderVideos.isEmpty
                  ? Center(
                      child: Text(
                        'This folder has no videos.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: context.fs(16),
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: EdgeInsets.only(bottom: context.s(8)),
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: context.s(compact ? 360 : 410),
                        mainAxisSpacing: context.s(14),
                        crossAxisSpacing: context.s(14),
                        childAspectRatio: 1.18,
                      ),
                      itemCount: folderVideos.length,
                      itemBuilder: (context, index) {
                        final video = folderVideos[index];
                        return VideoItemCard(
                          video: video,
                          isTall: true,
                          width: double.infinity,
                          height: double.infinity,
                          onTap: () {
                            context.read<MusicCubit>().pauseIfPlaying();
                            try {
                              context.read<BluetoothCubit>().pauseIfPlaying();
                            } catch (_) {}
                            videoCubit.openAndPlayVideo(
                              video,
                              queue: folderVideos,
                            );
                            homeCubit.navigateTo(RoadBeatSection.videoPlayer);
                          },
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
