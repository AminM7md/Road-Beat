import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constant/app_assets.dart';
import 'core/di/service_locator.dart';
import 'core/route manger/routes.dart';
import 'core/route manger/routes_navigtion_manger.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/colors.dart';
import 'core/utils/local_storage_service.dart';
import 'core/utils/system_device_service.dart';
import 'features/bluetooth/presentation/view model/bluetooth_cubit.dart';
import 'features/home/domin/entities/shell_preferences_entity.dart';
import 'features/home/presentation/view model/home_cuibt.dart';
import 'features/music/presentation/view model/music_cubit.dart';
import 'features/video/presentation/view model/video_cubit.dart';

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    FlutterError.onError = (details) {
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (_, _) => true;

    // Tuned for 2.0 GB RAM Rockchip rk3326s (1280x720) Android 14 car displays.
    PaintingBinding.instance.imageCache
      ..maximumSize = 90
      ..maximumSizeBytes = 28 << 20;

    await setupServiceLocator();
    runApp(const RoadBeatApp());
  }, (_, _) {});
}

class _CarHeadUnitScrollBehavior extends MaterialScrollBehavior {
  const _CarHeadUnitScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

class RoadBeatApp extends StatefulWidget {
  const RoadBeatApp({super.key});

  @override
  State<RoadBeatApp> createState() => _RoadBeatAppState();
}

class _RoadBeatAppState extends State<RoadBeatApp> with WidgetsBindingObserver {
  late final HomeCubit _home = sl<HomeCubit>();
  late final MusicCubit _music = sl<MusicCubit>();
  late final VideoCubit _video = sl<VideoCubit>();
  late final BluetoothCubit _bluetooth = sl<BluetoothCubit>();
  late final SystemDeviceService _systemDevice = sl<SystemDeviceService>();

  StreamSubscription<void>? _screenOffSub;
  StreamSubscription<void>? _autoResumeSub;

  bool _splashPreloading = true;
  String _splashStatusLabel = 'Detecting connected USB devices...';
  bool _restoreReady = false;
  bool _pendingCarWakeAutoResume = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _music.onDelayedUsbTrackRestored = () {
      if (_restoreReady) {
        unawaited(
          _resumePersistedPlayback(forceFromCarWake: _pendingCarWakeAutoResume),
        );
      }
    };
    _video.onDelayedUsbVideoRestored = () {
      if (_restoreReady) {
        unawaited(
          _resumePersistedPlayback(forceFromCarWake: _pendingCarWakeAutoResume),
        );
      }
    };

    _screenOffSub = _systemDevice.screenOffStream.listen((_) {
      unawaited(_handleCarScreenOff());
    });
    _autoResumeSub = _systemDevice.autoResumeStream.listen((_) {
      _pendingCarWakeAutoResume = true;
      if (_restoreReady) {
        unawaited(_resumePersistedPlayback(forceFromCarWake: true));
      }
    });

    unawaited(_initializeAndResumeLastPlayback());
  }

  /// Fully reads connected external USB drives (all music + all videos + folders)
  /// and pre-warms initial cover artwork & video thumbnails during the Splash Screen
  /// so the user opens directly into a populated, image-ready library.
  Future<void> _initializeAndResumeLastPlayback() async {
    try {
      await _home
          .refreshUsbStatus()
          .timeout(const Duration(milliseconds: 1200), onTimeout: () {});
      if (Platform.isAndroid &&
          _systemDevice.enablePlatformChannel &&
          !_home.state.isUsbConnected) {
        // Give cold-boot car USB mounts a brief moment to settle during splash.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await _home
            .refreshUsbStatus()
            .timeout(const Duration(milliseconds: 900), onTimeout: () {});
      }
    } catch (_) {}

    if (mounted) {
      final names = _home.state.connectedUsbNames;
      setState(() {
        _splashStatusLabel = _home.state.isUsbConnected
            ? 'Reading external USB (${names.isEmpty ? "USB Drive" : names.join(", ")})...'
            : 'Loading audio & video library...';
      });
    }

    try {
      await Future.wait([
        _music.initialize(),
        _video.initialize(),
        _bluetooth.initialize(),
      ]).timeout(const Duration(seconds: 12), onTimeout: () => const []);
    } catch (_) {}

    // Pre-warm random/folder artwork & video thumbnails during splash so Home cards
    // and Folders open with real images right away.
    if (Platform.isAndroid && _systemDevice.enablePlatformChannel) {
      if (mounted &&
          (_music.state.tracks.isNotEmpty || _video.state.videos.isNotEmpty)) {
        setState(() {
          _splashStatusLabel =
              'Preparing ${_music.state.tracks.length} tracks & ${_video.state.videos.length} videos...';
        });
      }
      try {
        await Future.wait([
          _music.prewarmInitialArtwork(maxItems: 10),
          _video.prewarmInitialThumbnails(maxItems: 6),
        ]).timeout(const Duration(milliseconds: 1800), onTimeout: () => const []);
      } catch (_) {}
    }

    _restoreReady = true;
    if (mounted && _splashPreloading) {
      setState(() => _splashPreloading = false);
    }

    await _resumePersistedPlayback(forceFromCarWake: _pendingCarWakeAutoResume);
  }

  Future<void> _handleCarScreenOff() async {
    final hasActiveOrLoadedMedia =
        _music.state.isPlaying ||
        _video.state.isPlaying ||
        _music.state.currentTrack != null ||
        _video.state.currentVideo != null;
    if (hasActiveOrLoadedMedia) {
      _pendingCarWakeAutoResume = true;
    }
    await Future.wait([
      _music.pauseForCarScreenOff(),
      _video.pauseForCarScreenOff(),
      _bluetooth.pauseIfPlaying(),
    ]);
  }

  Future<void> _resumePersistedPlayback({bool forceFromCarWake = false}) async {
    final storage = sl<LocalStorageService>();
    final shouldResume = storage.resumePlaybackOnStartup || forceFromCarWake;
    if (!shouldResume) return;

    // Do not interrupt background playback that is already actively playing.
    if (_music.state.isPlaying || _video.state.isPlaying) {
      _pendingCarWakeAutoResume = false;
      return;
    }

    final preferredType = storage.lastPlaybackType;
    if (preferredType == 'audio' && _music.state.currentTrack != null) {
      _pendingCarWakeAutoResume = false;
      await _video.pauseIfPlaying();
      await _music.resumeLastPlayback();
      await _home.navigateTo(RoadBeatSection.nowPlaying);
    } else if (preferredType == 'video' && _video.state.currentVideo != null) {
      _pendingCarWakeAutoResume = false;
      await _music.pauseIfPlaying();
      await _video.resumeLastPlayback();
      await _home.navigateTo(RoadBeatSection.videoPlayer);
    } else if (forceFromCarWake) {
      if (_music.state.currentTrack != null) {
        _pendingCarWakeAutoResume = false;
        await _video.pauseIfPlaying();
        await _music.resumeLastPlayback();
        await _home.navigateTo(RoadBeatSection.nowPlaying);
      } else if (_video.state.currentVideo != null) {
        _pendingCarWakeAutoResume = false;
        await _music.pauseIfPlaying();
        await _video.resumeLastPlayback();
        await _home.navigateTo(RoadBeatSection.videoPlayer);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Do NOT pause on AppLifecycleState.paused/inactive/hidden so both Music
    // and Video audio keep playing smoothly on the car's Home / Navigation UI.
    if (state == AppLifecycleState.resumed && _restoreReady) {
      unawaited(
        _resumePersistedPlayback(forceFromCarWake: _pendingCarWakeAutoResume),
      );
    }
  }

  @override
  void dispose() {
    _screenOffSub?.cancel();
    _autoResumeSub?.cancel();
    _music.onDelayedUsbTrackRestored = null;
    _video.onDelayedUsbVideoRestored = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<HomeCubit>.value(value: _home),
        BlocProvider<MusicCubit>.value(value: _music),
        BlocProvider<VideoCubit>.value(value: _video),
        BlocProvider<BluetoothCubit>.value(value: _bluetooth),
      ],
      child: MaterialApp(
        title: 'Road Beat',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        scrollBehavior: const _CarHeadUnitScrollBehavior(),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          final clampedChild = _splashPreloading
              ? _SplashPreloadScreen(statusLabel: _splashStatusLabel)
              : (child ?? const SizedBox.shrink());
          return MediaQuery(
            data: mq.copyWith(
              textScaler: mq.textScaler.clamp(
                minScaleFactor: 0.9,
                maxScaleFactor: 1.15,
              ),
            ),
            child: clampedChild,
          );
        },
        initialRoute: Routes.home,
        onGenerateRoute: RoutesNavigationManager.onGenerateRoute,
      ),
    );
  }
}

class _SplashPreloadScreen extends StatelessWidget {
  final String statusLabel;

  const _SplashPreloadScreen({required this.statusLabel});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF191226),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260, maxHeight: 260),
              child: Image.asset(
                AppAssets.splashRunning,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
              ),
            ),
            const SizedBox(height: 24),
            const SizedBox(
              width: 180,
              child: LinearProgressIndicator(
                minHeight: 3,
                backgroundColor: Color(0xFF2B2140),
                color: AppColors.accent,
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              statusLabel,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
