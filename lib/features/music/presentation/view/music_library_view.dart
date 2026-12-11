import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/empty_library_placeholder.dart';
import '../../../../core/widgets/import_menu_button.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../../../core/widgets/screen_header.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../home/domin/entities/shell_preferences_entity.dart';
import '../../../home/presentation/view model/home_cuibt.dart';
import '../../domin/entities/music_folder_entity.dart';
import '../../domin/entities/music_track_entity.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../view model/music_cubit.dart';
import '../view model/music_state.dart';
import '../widgets/music_cards.dart';

class MusicLibraryView extends StatelessWidget {
  const MusicLibraryView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MusicCubit, MusicState>(
      buildWhen: (prev, curr) =>
          prev.isLoading != curr.isLoading ||
          prev.tracks != curr.tracks ||
          prev.folders != curr.folders ||
          prev.sourceFilter != curr.sourceFilter ||
          prev.libraryMode != curr.libraryMode ||
          prev.isPlaying != curr.isPlaying ||
          prev.currentTrack?.id != curr.currentTrack?.id,
      builder: (context, state) {
        final musicCubit = context.read<MusicCubit>();
        final homeCubit = context.read<HomeCubit>();
        final compact = context.isCompact;
        final visibleFolders = state.filteredFolders;
        final visibleTracks = state.filteredTracks;

        final subtitle = switch (state.sourceFilter) {
          MediaSourceFilter.all => 'External USB & On Device  /  Audio',
          MediaSourceFilter.usb => 'External USB  /  Audio',
          MediaSourceFilter.device => 'On Device  /  Audio',
        };

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScreenHeader(
              title: 'Audio library',
              subtitle: subtitle,
              actions: [
                ImportMenuButton(
                  label: '+ Import',
                  folderLabel: 'Scan Audio / USB Folder',
                  filesLabel: 'Select Audio Files',
                  onScanFolder: musicCubit.importAudioFolder,
                  onPickFiles: musicCubit.importAudioFiles,
                ),
              ],
            ),
            SizedBox(height: context.s(compact ? 12 : 16)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MediaSourceFilterBar(
                    activeFilter: state.sourceFilter,
                    totalCount: state.tracks.length,
                    usbCount: state.usbTrackCount,
                    deviceCount: state.deviceTrackCount,
                    onChanged: musicCubit.setSourceFilter,
                    scrollable: false,
                  ),
                  _MusicLibraryModeButton(
                    label: 'Folders',
                    count: visibleFolders.length,
                    icon: Icons.folder_outlined,
                    selected: state.libraryMode == MusicLibraryMode.folders,
                    onTap: () =>
                        musicCubit.setLibraryMode(MusicLibraryMode.folders),
                  ),
                  SizedBox(width: context.s(10)),
                  _MusicLibraryModeButton(
                    label: 'All audio',
                    count: visibleTracks.length,
                    icon: Icons.grid_view_rounded,
                    selected: state.libraryMode == MusicLibraryMode.tracks,
                    onTap: () =>
                        musicCubit.setLibraryMode(MusicLibraryMode.tracks),
                  ),
                ],
              ),
            ),
            SizedBox(height: context.s(compact ? 12 : 16)),
            Expanded(
              child: state.isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: AppColors.accent),
                    )
                  : switch (state.libraryMode) {
                      MusicLibraryMode.tracks => _buildTracksGrid(
                        context,
                        visibleTracks,
                        musicCubit,
                        homeCubit,
                        state,
                      ),
                      MusicLibraryMode.folders => _buildFoldersGrid(
                        context,
                        visibleFolders,
                        musicCubit,
                        homeCubit,
                        state,
                      ),
                    },
            ),
          ],
        );
      },
    );
  }

  Widget _buildTracksGrid(
    BuildContext context,
    List<MusicTrackEntity> tracks,
    MusicCubit musicCubit,
    HomeCubit homeCubit,
    MusicState state,
  ) {
    if (tracks.isEmpty) {
      return EmptyLibraryPlaceholder(
        iconAsset: AppAssets.cardMusicBadge,
        title: state.sourceFilter == MediaSourceFilter.usb
            ? 'No external USB audio found'
            : (state.sourceFilter == MediaSourceFilter.device
                  ? 'No audio files on this device'
                  : 'No audio files found yet'),
        message:
            'Connect an external USB drive or select an Audio folder to load MP3, FLAC, WAV, and M4A tracks.',
        scanLabel: 'Scan Audio Folder',
        pickLabel: 'Select Audio Files',
        onScan: musicCubit.importAudioFolder,
        onPick: musicCubit.importAudioFiles,
      );
    }
    final compact = context.isCompact;
    return GridView.builder(
      padding: EdgeInsets.only(bottom: context.s(12)),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: context.s(compact ? 340 : 390),
        mainAxisSpacing: context.s(16),
        crossAxisSpacing: context.s(16),
        childAspectRatio: 1.12,
      ),
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        final isPlaying = state.isPlaying && state.currentTrack?.id == track.id;
        return MusicTrackCard(
          track: track,
          width: double.infinity,
          height: double.infinity,
          isCurrentPlaying: isPlaying,
          onTapPlay: () {
            context.read<VideoCubit>().pauseIfPlaying();
            try {
              context.read<BluetoothCubit>().pauseIfPlaying();
            } catch (_) {}
            if (state.currentTrack?.id == track.id) {
              musicCubit.togglePlayPause();
            } else {
              musicCubit.playTrack(
                track,
                queue: tracks,
                breadcrumb: '${track.storageLabel}  /  ${track.folderName}',
              );
            }
          },
          onTapCard: () {
            context.read<VideoCubit>().pauseIfPlaying();
            try {
              context.read<BluetoothCubit>().pauseIfPlaying();
            } catch (_) {}
            musicCubit.playTrack(
              track,
              queue: tracks,
              breadcrumb: '${track.storageLabel}  /  ${track.folderName}',
            );
            homeCubit.navigateTo(RoadBeatSection.nowPlaying);
          },
        );
      },
    );
  }

  Widget _buildFoldersGrid(
    BuildContext context,
    List<MusicFolderEntity> folders,
    MusicCubit musicCubit,
    HomeCubit homeCubit,
    MusicState state,
  ) {
    if (folders.isEmpty) {
      return EmptyLibraryPlaceholder(
        iconAsset: AppAssets.cardMusicBadge,
        title: state.sourceFilter == MediaSourceFilter.usb
            ? 'No external USB audio folders found'
            : (state.sourceFilter == MediaSourceFilter.device
                  ? 'No audio folders on this device'
                  : 'No audio folders found yet'),
        message:
            'Connect an external USB drive or select an Audio folder to load MP3, FLAC, WAV, and M4A tracks.',
        scanLabel: 'Scan Audio Folder',
        pickLabel: 'Select Audio Files',
        onScan: musicCubit.importAudioFolder,
        onPick: musicCubit.importAudioFiles,
      );
    }
    final compact = context.isCompact;
    return GridView.builder(
      padding: EdgeInsets.only(bottom: context.s(12)),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: compact ? 640 : context.s(420),
        mainAxisExtent: context.s(compact ? 84 : 92),
        mainAxisSpacing: context.s(14),
        crossAxisSpacing: context.s(16),
      ),
      itemCount: folders.length,
      itemBuilder: (context, index) {
        final folder = folders[index];
        return MusicFolderCard(
          folder: folder,
          width: double.infinity,
          height: double.infinity,
          onTap: () {
            musicCubit.selectFolder(folder);
            homeCubit.navigateTo(RoadBeatSection.musicFolder);
          },
        );
      },
    );
  }
}

class _MusicLibraryModeButton extends StatelessWidget {
  const _MusicLibraryModeButton({
    required this.label,
    required this.count,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int? count;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: context.s(10)),
    child: Material(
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
                count == null ? label : '$label ($count)',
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
    ),
  );
}
