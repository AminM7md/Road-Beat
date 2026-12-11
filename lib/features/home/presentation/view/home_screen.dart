import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/system_device_service.dart';
import '../../../../core/widgets/scroll_safe_body.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../../bluetooth/presentation/view/bluetooth_view.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../../../music/presentation/view model/music_state.dart';
import '../../../music/presentation/view/music_folder_view.dart';
import '../../../music/presentation/view/music_library_view.dart';
import '../../../music/presentation/view/now_playing_view.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../../../video/presentation/view model/video_state.dart';
import '../../../video/presentation/view/video_folder_view.dart';
import '../../../video/presentation/view/video_library_view.dart';
import '../../../video/presentation/view/video_player_view.dart';
import '../../domin/entities/shell_preferences_entity.dart';
import '../view model/home_cuibt.dart';
import '../view model/home_state.dart';
import '../widgets/home_dashboard_content.dart';
import '../widgets/navigation_rail_widget.dart';
import '../widgets/playback_dock_widget.dart';
import '../widgets/status_bar_widget.dart';
import '../widgets/usb_reading_banner.dart';

class HomeScreen extends StatefulWidget {
  final String? initialSection;

  const HomeScreen({super.key, this.initialSection});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  StreamSubscription<MediaKeyCommand>? _mediaKeySub;

  @override
  void initState() {
    super.initState();
    _mediaKeySub = context.read<HomeCubit>().mediaKeyStream.listen(
      _handleMediaKey,
    );
    if (widget.initialSection != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<HomeCubit>().setInitialSectionIfProvided(
            widget.initialSection,
          );
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final isBt =
          context.read<HomeCubit>().state.activeSection ==
          RoadBeatSection.bluetooth;
      if (isBt) {
        unawaited(context.read<MusicCubit>().suspendForBluetooth());
        unawaited(context.read<VideoCubit>().suspendForBluetooth());
        _maybeBt(context)?.onTabActivated(true);
      }
    });
  }

  BluetoothCubit? _maybeBt(BuildContext context) {
    try {
      return context.read<BluetoothCubit>();
    } catch (_) {
      return null;
    }
  }

  void _handleMediaKey(MediaKeyCommand command) {
    if (!mounted) return;
    final homeState = context.read<HomeCubit>().state;
    final home = homeState.activeSection;
    final music = context.read<MusicCubit>();
    final video = context.read<VideoCubit>();
    final bt = _maybeBt(context);

    final btPlayingOnly =
        bt != null &&
        bt.state.isPlaying &&
        !music.state.isPlaying &&
        !video.state.isPlaying;
    final onBtIdle =
        bt != null &&
        !music.state.isPlaying &&
        !video.state.isPlaying &&
        (home == RoadBeatSection.bluetooth ||
            (home == RoadBeatSection.home &&
                homeState.previousSection == RoadBeatSection.bluetooth));

    if (btPlayingOnly || onBtIdle) {
      switch (command) {
        case MediaKeyCommand.next:
          unawaited(bt.playNext());
          break;
        case MediaKeyCommand.previous:
          unawaited(bt.playPrevious());
          break;
        case MediaKeyCommand.playPause:
          unawaited(bt.togglePlayPause());
          break;
        case MediaKeyCommand.play:
          if (!bt.state.isPlaying) unawaited(bt.togglePlayPause());
          break;
        case MediaKeyCommand.pause:
          if (bt.state.isPlaying) unawaited(bt.togglePlayPause());
          break;
      }
      return;
    }

    final bool useVideo;
    if (video.state.isPlaying && !music.state.isPlaying) {
      useVideo = true;
    } else if (music.state.isPlaying && !video.state.isPlaying) {
      useVideo = false;
    } else {
      useVideo = switch (home) {
        RoadBeatSection.video ||
        RoadBeatSection.videoFolder ||
        RoadBeatSection.videoPlayer ||
        RoadBeatSection.videoFullscreen => true,
        RoadBeatSection.home =>
          homeState.previousSection == RoadBeatSection.video ||
              homeState.previousSection == RoadBeatSection.videoFolder ||
              homeState.previousSection == RoadBeatSection.videoPlayer ||
              homeState.previousSection == RoadBeatSection.videoFullscreen,
        _ => false,
      };
    }

    if (useVideo) {
      switch (command) {
        case MediaKeyCommand.next:
          unawaited(video.playNext());
          break;
        case MediaKeyCommand.previous:
          unawaited(video.playPrevious());
          break;
        case MediaKeyCommand.playPause:
          unawaited(video.togglePlayPause());
          break;
        case MediaKeyCommand.play:
          if (!video.state.isPlaying) unawaited(video.togglePlayPause());
          break;
        case MediaKeyCommand.pause:
          if (video.state.isPlaying) unawaited(video.togglePlayPause());
          break;
      }
    } else {
      switch (command) {
        case MediaKeyCommand.next:
          unawaited(music.playNext());
          break;
        case MediaKeyCommand.previous:
          unawaited(music.playPrevious());
          break;
        case MediaKeyCommand.playPause:
          unawaited(music.togglePlayPause());
          break;
        case MediaKeyCommand.play:
          if (!music.state.isPlaying) unawaited(music.togglePlayPause());
          break;
        case MediaKeyCommand.pause:
          if (music.state.isPlaying) unawaited(music.togglePlayPause());
          break;
      }
    }
  }

  @override
  void dispose() {
    _mediaKeySub?.cancel();
    super.dispose();
  }

  void _showConnectedUsbDialog(BuildContext context) {
    context.read<HomeCubit>().refreshUsbStatus();

    showDialog<void>(
      context: context,
      builder: (_) {
        return BlocBuilder<HomeCubit, HomeState>(
          builder: (context, homeState) {
            final names = homeState.connectedUsbNames;
            return AlertDialog(
              backgroundColor: AppColors.folderCardSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              content: names.isEmpty
                  ? const Text(
                      'No USB connected',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final name in names)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SvgIcon(AppAssets.statusUsb, size: 20),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
              actions: [
                if (homeState.usbNeedsAccess)
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      context.read<HomeCubit>().requestUsbAccess();
                    },
                    icon: const Icon(Icons.folder_open_rounded),
                    label: const Text('Allow USB access'),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildMainContent(RoadBeatSection section) {
    switch (section) {
      case RoadBeatSection.music:
        return const MusicLibraryView();
      case RoadBeatSection.musicFolder:
        return const MusicFolderView();
      case RoadBeatSection.nowPlaying:
        return const NowPlayingView();
      case RoadBeatSection.video:
        return const VideoLibraryView();
      case RoadBeatSection.videoFolder:
        return const VideoFolderView();
      case RoadBeatSection.videoPlayer:
      case RoadBeatSection.videoFullscreen:
        return const VideoPlayerView();
      case RoadBeatSection.bluetooth:
        return const BluetoothView();
      case RoadBeatSection.home:
        return const HomeDashboardContent();
    }
  }

  Widget _buildBottomDock(RoadBeatSection section) {
    switch (section) {
      case RoadBeatSection.home:
        return const HomePlaybackDock();
      case RoadBeatSection.nowPlaying:
        return const NowPlayingDock();
      case RoadBeatSection.bluetooth:
        return const BluetoothPlayingDock();
      case RoadBeatSection.videoPlayer:
      case RoadBeatSection.videoFullscreen:
        return const VideoPlayerDock();
      default:
        return const SizedBox.shrink();
    }
  }

  double _minBodyHeight(BuildContext context, RoadBeatSection section) {
    final compact = context.isCompact;
    final units = switch (section) {
      RoadBeatSection.home => 430.0,
      RoadBeatSection.music || RoadBeatSection.video => compact ? 535.0 : 500.0,
      RoadBeatSection.musicFolder ||
      RoadBeatSection.videoFolder => compact ? 415.0 : 430.0,
      RoadBeatSection.nowPlaying ||
      RoadBeatSection.bluetooth => compact ? 530.0 : 458.0,
      RoadBeatSection.videoPlayer ||
      RoadBeatSection.videoFullscreen => compact ? 280.0 : 420.0,
    };
    return context.s(units);
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<HomeCubit, HomeState>(
          listenWhen: (prev, curr) =>
              prev.activeSection != curr.activeSection &&
              (prev.activeSection == RoadBeatSection.bluetooth ||
                  curr.activeSection == RoadBeatSection.bluetooth),
          listener: (context, curr) {
            final enteringBt = curr.activeSection == RoadBeatSection.bluetooth;
            if (enteringBt) {
              unawaited(context.read<MusicCubit>().suspendForBluetooth());
              unawaited(context.read<VideoCubit>().suspendForBluetooth());
            }
            _maybeBt(context)?.onTabActivated(enteringBt);
          },
        ),
        BlocListener<HomeCubit, HomeState>(
          listenWhen: (prev, curr) =>
              !prev.usbNeedsAccess &&
              curr.usbNeedsAccess &&
              curr.isUsbConnected,
          listener: (context, _) => _showUsbAccessDialog(context),
        ),
        BlocListener<HomeCubit, HomeState>(
          listenWhen: (prev, curr) =>
              prev.isUsbConnected != curr.isUsbConnected ||
              prev.usbScanRevision != curr.usbScanRevision,
          listener: (context, _) {
            context.read<MusicCubit>().refreshLibrary();
            context.read<VideoCubit>().refreshLibrary();
          },
        ),
        BlocListener<MusicCubit, MusicState>(
          listenWhen: (prev, curr) =>
              curr.errorMessage != null &&
              curr.errorMessage != prev.errorMessage,
          listener: (context, state) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.errorMessage!),
                backgroundColor: AppColors.folderCardSurface,
              ),
            );
          },
        ),
        BlocListener<VideoCubit, VideoState>(
          listenWhen: (prev, curr) =>
              curr.errorMessage != null &&
              curr.errorMessage != prev.errorMessage,
          listener: (context, state) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.errorMessage!),
                backgroundColor: AppColors.folderCardSurface,
              ),
            );
          },
        ),
      ],
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(child: _buildShell(context)),
      ),
    );
  }

  void _showUsbAccessDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.folderCardSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'USB files need access',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: const Text(
          'The USB drive is connected, but Android has not granted Road Beat permission to read its folders and media. Choose the USB drive and allow access.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Not now'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              context.read<HomeCubit>().requestUsbAccess();
            },
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('Allow USB access'),
          ),
        ],
      ),
    );
  }

  Widget _buildShell(BuildContext context) {
    return BlocBuilder<HomeCubit, HomeState>(
      builder: (context, homeState) {
        final homeCubit = context.read<HomeCubit>();
        final compact = context.isCompact;

        void selectSection(RoadBeatSection section) {
          homeCubit.navigateTo(section);
        }

        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RoadBeatStatusBar(
              sectionLabel: homeState.statusBarLabel,
              isUsbConnected: homeState.isUsbConnected,
              onTapUsbImport: () => _showConnectedUsbDialog(context),
            ),
            if (homeState.activeSection == RoadBeatSection.home)
              const UsbReadingBanner(),
            SizedBox(height: context.s(compact ? 14 : 20)),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(
                  key: ValueKey(homeState.activeSection),
                  child: ScrollSafeBody(
                    minHeight: _minBodyHeight(context, homeState.activeSection),
                    child: _buildMainContent(homeState.activeSection),
                  ),
                ),
              ),
            ),
            if (homeState.activeSection == RoadBeatSection.home ||
                homeState.activeSection == RoadBeatSection.nowPlaying ||
                homeState.activeSection == RoadBeatSection.bluetooth ||
                homeState.activeSection == RoadBeatSection.videoPlayer ||
                homeState.activeSection == RoadBeatSection.videoFullscreen) ...[
              SizedBox(height: context.s(compact ? 12 : 20)),
              _buildBottomDock(homeState.activeSection),
            ],
          ],
        );

        if (compact) {
          return Column(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.s(16),
                    context.s(8),
                    context.s(16),
                    context.s(10),
                  ),
                  child: content,
                ),
              ),
              RoadBeatBottomNav(
                activeIndex: homeState.activeRailIndex,
                onSelectSection: selectSection,
              ),
            ],
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(context.s(24)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              RoadBeatNavigationRail(
                activeIndex: homeState.activeRailIndex,
                onSelectSection: selectSection,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.s(30),
                    context.s(22),
                    context.s(32),
                    context.s(22),
                  ),
                  child: content,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
