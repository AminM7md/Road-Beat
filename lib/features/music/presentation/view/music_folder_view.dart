import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../../../core/widgets/screen_header.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../home/domin/entities/shell_preferences_entity.dart';
import '../../../home/presentation/view model/home_cuibt.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../view model/music_cubit.dart';
import '../view model/music_state.dart';
import '../widgets/music_cards.dart';

class MusicFolderView extends StatelessWidget {
  const MusicFolderView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicCubit, MusicState>(
      buildWhen: (prev, curr) =>
          prev.selectedFolder != curr.selectedFolder ||
          prev.folders != curr.folders ||
          prev.tracks != curr.tracks ||
          prev.isPlaying != curr.isPlaying ||
          prev.currentTrack?.id != curr.currentTrack?.id,
      builder: (context, state) {
        final musicCubit = context.read<MusicCubit>();
        final homeCubit = context.read<HomeCubit>();
        final compact = context.isCompact;
        final folder =
            state.selectedFolder ??
            (state.folders.isNotEmpty ? state.folders.first : null);
        final folderTracks = folder?.tracks ?? state.tracks;
        final isUsb = folder?.isFromUsb ?? false;
        final sourceText = folder?.storageLabel ?? 'On Device';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScreenHeader(
              title: folder?.name ?? 'Audio Folder',
              subtitle: '$sourceText  /  Audio  /  Folder',
              onBack: homeCubit.goBackFromSubScreen,
              actions: [
                MediaSourceBadge(
                  isFromUsb: isUsb,
                  labelOverride:
                      '${isUsb ? "USB" : "ON DEVICE"}  ·  ${folderTracks.length} tracks',
                  solidOverlay: false,
                ),
              ],
            ),
            SizedBox(height: context.s(compact ? 16 : 26)),
            Expanded(
              child: folderTracks.isEmpty
                  ? Center(
                      child: Text(
                        'This folder has no audio tracks.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: context.fs(16),
                        ),
                      ),
                    )
                  : Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        height: context.s(compact ? 315 : 390),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          scrollCacheExtent: ScrollCacheExtent.pixels(
                            context.s(540),
                          ),
                          addAutomaticKeepAlives: false,
                          itemCount: folderTracks.length,
                          separatorBuilder: (_, _) =>
                              SizedBox(width: context.s(compact ? 14 : 24)),
                          itemBuilder: (context, index) {
                            final track = folderTracks[index];
                            final isThisPlaying =
                                state.isPlaying &&
                                state.currentTrack?.id == track.id;
                            final crumb = folder != null
                                ? '${folder.storageLabel}  /  ${folder.name}'
                                : track.storageLabel;

                            return MusicTrackCard(
                              track: track,
                              isTall: true,
                              isCurrentPlaying: isThisPlaying,
                              onTapPlay: () {
                                context.read<VideoCubit>().pauseIfPlaying();
                                try {
                                  context
                                      .read<BluetoothCubit>()
                                      .pauseIfPlaying();
                                } catch (_) {}
                                if (state.currentTrack?.id == track.id) {
                                  musicCubit.togglePlayPause();
                                } else {
                                  musicCubit.playTrack(
                                    track,
                                    queue: folderTracks,
                                    breadcrumb: crumb,
                                  );
                                }
                              },
                              onTapCard: () {
                                context.read<VideoCubit>().pauseIfPlaying();
                                try {
                                  context
                                      .read<BluetoothCubit>()
                                      .pauseIfPlaying();
                                } catch (_) {}
                                musicCubit.playTrack(
                                  track,
                                  queue: folderTracks,
                                  breadcrumb: crumb,
                                );
                                homeCubit.navigateTo(
                                  RoadBeatSection.nowPlaying,
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
