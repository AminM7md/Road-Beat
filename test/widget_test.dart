import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:road_beat/core/route manger/routes.dart';
import 'package:road_beat/core/route manger/routes_navigtion_manger.dart';
import 'package:road_beat/core/theme/app_theme.dart';
import 'package:road_beat/core/utils/local_storage_service.dart';
import 'package:road_beat/core/utils/system_device_service.dart';
import 'package:road_beat/features/bluetooth/presentation/view model/bluetooth_cubit.dart';
import 'package:road_beat/features/home/data/datasources/home_local_datasource.dart';
import 'package:road_beat/features/home/data/repositories/home_repository_impl.dart';
import 'package:road_beat/features/home/domin/entities/shell_preferences_entity.dart';
import 'package:road_beat/features/home/domin/uescases/home_preferences_usecase.dart';
import 'package:road_beat/features/home/presentation/view model/home_cuibt.dart';
import 'package:road_beat/features/music/data/datasources/music_local_datasource.dart';
import 'package:road_beat/features/music/domin/entities/music_track_entity.dart';
import 'package:road_beat/features/music/domin/repositories/music_repository.dart';
import 'package:road_beat/features/music/domin/uescases/music_library_usecase.dart';
import 'package:road_beat/features/music/presentation/view model/music_cubit.dart';
import 'package:road_beat/features/music/presentation/view model/music_state.dart';
import 'package:road_beat/features/video/data/datasources/video_local_datasource.dart';
import 'package:road_beat/features/video/domin/entities/video_item_entity.dart';
import 'package:road_beat/features/video/domin/repositories/video_repository.dart';
import 'package:road_beat/features/video/domin/uescases/video_library_usecase.dart';
import 'package:road_beat/features/video/presentation/view model/video_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMusicRepository implements MusicRepository {
  List<MusicTrackEntity> items;
  int loadCount = 0;

  _FakeMusicRepository(this.items);

  @override
  Future<List<MusicTrackEntity>> loadAudioLibrary() async {
    loadCount++;
    return items;
  }

  @override
  Future<List<MusicTrackEntity>> pickAudioFiles() async => items;

  @override
  Future<List<MusicTrackEntity>> pickAudioFolder() async => items;
}

class _FakeVideoRepository implements VideoRepository {
  List<VideoItemEntity> items;
  int loadCount = 0;

  _FakeVideoRepository(this.items);

  @override
  Future<List<VideoItemEntity>> loadVideoLibrary() async {
    loadCount++;
    return items;
  }

  @override
  Future<List<VideoItemEntity>> pickVideoFiles() async => items;

  @override
  Future<List<VideoItemEntity>> pickVideoFolder() async => items;
}

void main() {
  const sampleTracks = [
    MusicTrackEntity(
      id: '/usb/Music/Night drive/midnight_drive.flac',
      filePath: '/usb/Music/Night drive/midnight_drive.flac',
      title: 'Midnight Drive',
      artist: 'Novaa',
      album: 'Nightfall',
      folderName: 'Night drive',
      folderPath: '/usb/Music/Night drive',
      duration: Duration(minutes: 4, seconds: 18),
      formatLabel: 'FLAC  ·  LOSSLESS',
      year: 2026,
      isFromUsb: true,
      storageLabel: 'USB · LIFE STEPS',
    ),
    MusicTrackEntity(
      id: '/local/Music/Device favorites/ocean_eyes.flac',
      filePath: '/local/Music/Device favorites/ocean_eyes.flac',
      title: 'Ocean Eyes',
      artist: 'Luna Bay',
      album: 'Tidal',
      folderName: 'Device favorites',
      folderPath: '/local/Music/Device favorites',
      duration: Duration(minutes: 3, seconds: 46),
      formatLabel: 'FLAC  ·  LOSSLESS',
      year: 2026,
      isFromUsb: false,
      storageLabel: 'On Device',
    ),
  ];

  const sampleVideos = [
    VideoItemEntity(
      id: '/usb/Videos/Road trips/mountains.mp4',
      filePath: '/usb/Videos/Road trips/mountains.mp4',
      title: 'Into the mountains',
      folderName: 'Road trips',
      folderPath: '/usb/Videos/Road trips',
      duration: Duration(minutes: 12, seconds: 34),
      format: 'MP4',
      resolutionLabel: '1080p',
      isFromUsb: true,
      storageLabel: 'USB · LIFE STEPS',
    ),
    VideoItemEntity(
      id: '/local/Movies/city_lights.mp4',
      filePath: '/local/Movies/city_lights.mp4',
      title: 'City Lights',
      folderName: 'Movies',
      folderPath: '/local/Movies',
      duration: Duration(minutes: 5, seconds: 10),
      format: 'MP4',
      resolutionLabel: '1080p',
      isFromUsb: false,
      storageLabel: 'On Device',
    ),
  ];

  test(
    'SharedPreferences restores state, SystemDeviceService syncs USB & volume, and USB paths auto-scan media',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final sysDevice = SystemDeviceService(enablePlatformChannel: false);

      // Create a temporary mock USB directory with real audio & video files.
      final tempUsbDir = Directory.systemTemp.createTempSync('road_beat_usb_');
      addTearDown(() {
        if (tempUsbDir.existsSync()) {
          tempUsbDir.deleteSync(recursive: true);
        }
      });
      final usbMusicDir = Directory(p.join(tempUsbDir.path, 'CarHits'))
        ..createSync(recursive: true);
      final usbVideoDir = Directory(p.join(tempUsbDir.path, 'DashClips'))
        ..createSync(recursive: true);
      final usbSong = File(p.join(usbMusicDir.path, 'Novaa - Road Trip.mp3'))
        ..writeAsBytesSync(const [0, 1, 2, 3]);
      final usbClip = File(p.join(usbVideoDir.path, 'Highway Sunset.mp4'))
        ..writeAsBytesSync(const [0, 1, 2, 3]);

      final musicDataSource = MusicLocalDataSource(
        storage,
        systemDevice: sysDevice,
      );
      final videoDataSource = VideoLocalDataSource(
        storage,
        systemDevice: sysDevice,
      );

      final homeCubit = HomeCubit(
        HomePreferencesUseCase(HomeRepositoryImpl(HomeLocalDataSource(storage))),
        systemDevice: sysDevice,
      );
      final musicCubit = MusicCubit(
        MusicLibraryUseCase(_FakeMusicRepository(sampleTracks)),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );
      final videoCubit = VideoCubit(
        VideoLibraryUseCase(_FakeVideoRepository(sampleVideos)),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );

      await musicCubit.initialize();
      await videoCubit.initialize();

      expect(homeCubit.state.isUsbConnected, isFalse);
      expect(homeCubit.state.connectedUsbNames, isEmpty);

      sysDevice.setMockUsbStatus(
        connected: true,
        usbNames: const ['SanDisk Ultra'],
        usbPaths: [tempUsbDir.path],
      );
      await Future<void>.delayed(Duration.zero);
      expect(homeCubit.state.isUsbConnected, isTrue);
      expect(homeCubit.state.connectedUsbNames, ['SanDisk Ultra']);
      expect(homeCubit.state.connectedUsbPaths, [tempUsbDir.path]);

      // Verify MusicLocalDataSource & VideoLocalDataSource auto-discover files on connected USB.
      final scannedAudio = await musicDataSource.scanAudioLibrary();
      final scannedVideos = await videoDataSource.scanVideoLibrary();
      expect(
        scannedAudio.any((t) => p.equals(t.filePath, usbSong.path)),
        isTrue,
      );
      expect(
        scannedVideos.any((v) => p.equals(v.filePath, usbClip.path)),
        isTrue,
      );

      await homeCubit.navigateTo(RoadBeatSection.nowPlaying);
      expect(homeCubit.state.statusBarLabel, 'ROAD BEAT / AUDIO');

      await musicCubit.playTrack(sampleTracks[1], queue: sampleTracks);
      await musicCubit.setVolume(0.8);
      await musicCubit.stepVolume(-0.1);
      expect(musicCubit.state.volume, closeTo(0.7, 0.001));

      await musicCubit.toggleShuffle();
      await musicCubit.cycleRepeatMode();

      await homeCubit.close();
      await musicCubit.close();
      await videoCubit.close();

      // Recreate Cubits on same SharedPreferences & SystemDeviceService
      final restoredHome = HomeCubit(
        HomePreferencesUseCase(HomeRepositoryImpl(HomeLocalDataSource(storage))),
        systemDevice: sysDevice,
      );
      final restoredMusic = MusicCubit(
        MusicLibraryUseCase(_FakeMusicRepository(sampleTracks)),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );
      final restoredVideo = VideoCubit(
        VideoLibraryUseCase(_FakeVideoRepository(sampleVideos)),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );

      await restoredMusic.initialize();
      await restoredVideo.initialize();

      expect(restoredHome.state.activeSection, RoadBeatSection.nowPlaying);
      expect(restoredMusic.state.currentTrack?.title, 'Ocean Eyes');
      expect(restoredMusic.state.volume, closeTo(0.7, 0.001));
      expect(restoredMusic.state.isShuffle, isTrue);
      expect(restoredMusic.state.repeatMode, AudioRepeatMode.all);

      await restoredHome.close();
      await restoredMusic.close();
      await restoredVideo.close();
      await sysDevice.dispose();
    },
  );

  testWidgets(
    'Renders Road Beat branding, auto-refreshes on USB connect, shows only USB name on tap, and navigates all screens',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final sysDevice = SystemDeviceService(enablePlatformChannel: false);
      final musicRepo = _FakeMusicRepository(const []);
      final videoRepo = _FakeVideoRepository(const []);

      final homeCubit = HomeCubit(
        HomePreferencesUseCase(HomeRepositoryImpl(HomeLocalDataSource(storage))),
        systemDevice: sysDevice,
      );
      final musicCubit = MusicCubit(
        MusicLibraryUseCase(musicRepo),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );
      final videoCubit = VideoCubit(
        VideoLibraryUseCase(videoRepo),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );
      final bluetoothCubit = BluetoothCubit(systemDevice: sysDevice);

      await musicCubit.initialize();
      await videoCubit.initialize();
      await bluetoothCubit.initialize();
      expect(musicRepo.loadCount, 1);
      expect(videoRepo.loadCount, 1);

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<HomeCubit>.value(value: homeCubit),
            BlocProvider<MusicCubit>.value(value: musicCubit),
            BlocProvider<VideoCubit>.value(value: videoCubit),
            BlocProvider<BluetoothCubit>.value(value: bluetoothCubit),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            initialRoute: Routes.home,
            onGenerateRoute: RoutesNavigationManager.onGenerateRoute,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Verify Road Beat branding, no 22° AUTO, initial USB disconnected
      expect(find.text('Road\nBeat'), findsOneWidget);
      expect(find.text('aura'), findsNothing);
      expect(find.text('AUTO'), findsNothing);
      expect(find.text('USB disconnected'), findsOneWidget);

      // Tapping USB disconnected shows only disconnected notice (no import actions)
      await tester.tap(find.text('USB disconnected'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('No USB connected'), findsOneWidget);
      expect(find.text('Scan Audio Folder'), findsNothing);
      expect(find.text('Select Audio Files'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 300));

      // Connect multiple external USBs -> triggers automatic music & video rescan and displays USB reading banner
      musicRepo.items = sampleTracks;
      videoRepo.items = sampleVideos;
      sysDevice.setMockUsbStatus(
        connected: true,
        usbNames: const ['LIFE STEPS', 'SanDisk RoadBeat'],
        usbPaths: const ['/storage/6B00-7D78', '/storage/USB-1234'],
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('USB connected'), findsOneWidget);
      expect(musicRepo.loadCount, greaterThan(1));
      expect(videoRepo.loadCount, greaterThan(1));
      expect(find.text('1 USB · 1 Device  (2 tracks)'), findsOneWidget);
      expect(find.text('1 USB · 1 Device  (2 videos)'), findsOneWidget);
      expect(find.text('PARKED ONLY'), findsNothing);
      expect(find.textContaining('PARKED'), findsNothing);
      expect(
        find.text('2 USBs (LIFE STEPS, SanDisk RoadBeat)  ·  1 audio · 1 video'),
        findsOneWidget,
      );

      // Tapping USB connected shows ONLY the connected USB names
      await tester.tap(find.text('USB connected'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('LIFE STEPS'), findsOneWidget);
      expect(find.text('SanDisk RoadBeat'), findsOneWidget);
      expect(find.text('Scan Audio Folder'), findsNothing);
      expect(find.text('Select Video Files'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 300));

      // Navigate across screens & verify External USB vs On Device filters
      expect(find.text('Music'), findsNothing);
      await tester.tap(find.text('Audio').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('ROAD BEAT / AUDIO'), findsOneWidget);
      expect(find.text('Audio library'), findsOneWidget);
      expect(find.text('External USB (1)'), findsOneWidget);
      expect(find.text('On Device (1)'), findsOneWidget);
      expect(musicCubit.state.libraryMode, MusicLibraryMode.folders);
      expect(find.text('Device favorites'), findsOneWidget);

      await tester.tap(find.text('Device favorites'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('On Device  /  Audio  /  Folder'), findsOneWidget);

      await tester.tap(find.text('Ocean Eyes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('NOW PLAYING'), findsOneWidget);

      await tester.tap(find.text('Video'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('ROAD BEAT / VIDEO'), findsOneWidget);
      expect(find.text('Video library'), findsOneWidget);
      expect(find.textContaining('parked'), findsNothing);
      expect(find.text('External USB (1)'), findsOneWidget);
      expect(find.text('On Device (1)'), findsOneWidget);
      expect(find.text('Road trips'), findsOneWidget);

      await tester.tap(find.text('Road trips'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Into the mountains'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('VIDEO PLAYBACK PREVIEW'), findsOneWidget);
      expect(find.textContaining('PARKED'), findsNothing);
      expect(find.textContaining('DRIVING'), findsNothing);

      await tester.tap(find.text('Fullscreen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Exit fullscreen'), findsOneWidget);

      await tester.tap(find.text('Exit fullscreen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('VIDEO PLAYBACK PREVIEW'), findsOneWidget);

      // Navigate to Bluetooth tab & verify phone connection, cover image path, and full audio controls
      final tempBtArt = File(
        p.join(Directory.systemTemp.path, 'road_beat_phone_cover_test.jpg'),
      )..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);

      sysDevice.setMockBluetoothStatus(
        BluetoothAudioSnapshot(
          enabled: true,
          isConnected: true,
          deviceName: 'Pixel 9 Pro',
          deviceAddress: 'AA:BB:CC:11:22:33',
          pairedDevices: const [
            BluetoothPairedDevice(
              name: 'Pixel 9 Pro',
              address: 'AA:BB:CC:11:22:33',
              isConnected: true,
            ),
          ],
          isPlaying: true,
          title: 'Starboy',
          artist: 'The Weeknd',
          album: 'Starboy Deluxe',
          artworkPath: tempBtArt.path,
          positionMs: 42000,
          durationMs: 230000,
        ),
      );

      await tester.tap(find.text('Bluetooth').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('ROAD BEAT / BLUETOOTH'), findsOneWidget);
      expect(find.text('BLUETOOTH AUDIO'), findsOneWidget);
      expect(find.text('Pixel 9 Pro'), findsWidgets);
      expect(find.text('Starboy'), findsOneWidget);
      expect(find.text('The Weeknd'), findsOneWidget);
      expect(bluetoothCubit.state.artworkPath, equals(tempBtArt.path));

      await bluetoothCubit.toggleShuffle();
      expect(bluetoothCubit.state.isShuffle, isTrue);
      await bluetoothCubit.cycleRepeatMode();
      expect(bluetoothCubit.state.repeatMode, AudioRepeatMode.all);
      await bluetoothCubit.seek(const Duration(seconds: 90));
      expect(bluetoothCubit.state.position, const Duration(seconds: 90));
      await bluetoothCubit.togglePlayPause();
      expect(bluetoothCubit.state.isPlaying, isFalse);

      addTearDown(() async {
        if (tempBtArt.existsSync()) {
          tempBtArt.deleteSync();
        }
        await homeCubit.close();
        await musicCubit.close();
        await videoCubit.close();
        await bluetoothCubit.close();
        await sysDevice.dispose();
      });
    },
  );

  test(
    'Persists cached audio/video image paths across restarts and auto-resumes USB media on car screen wake',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final sysDevice = SystemDeviceService(enablePlatformChannel: false);

      final tempThumbDir = Directory.systemTemp.createTempSync(
        'road_beat_thumbs_',
      );
      addTearDown(() async {
        await sysDevice.dispose();
        if (tempThumbDir.existsSync()) {
          tempThumbDir.deleteSync(recursive: true);
        }
      });

      final cachedAudioThumb = File(p.join(tempThumbDir.path, 'usb_song.jpg'))
        ..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
      final cachedVideoThumb = File(p.join(tempThumbDir.path, 'usb_video.jpg'))
        ..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);

      // Seed persistent catalogs (simulating previously extracted internal + USB thumbnails).
      await storage.setCachedAudioCatalog([
        sampleTracks[0]
            .copyWith(
              artworkPath: cachedAudioThumb.path,
              artworkChecked: true,
              artist: 'Novaa Cached',
            )
            .toJson(),
      ]);
      await storage.setCachedVideoCatalog([
        sampleVideos[0]
            .copyWith(
              thumbnailPath: cachedVideoThumb.path,
              thumbnailChecked: true,
              resolutionLabel: '1080p HD',
            )
            .toJson(),
      ]);

      // Next cold boot returns raw USB entries without re-extracting thumbnails.
      final musicRepo = _FakeMusicRepository([sampleTracks[0]]);
      final videoRepo = _FakeVideoRepository([sampleVideos[0]]);

      final musicCubit = MusicCubit(
        MusicLibraryUseCase(musicRepo),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );
      final videoCubit = VideoCubit(
        VideoLibraryUseCase(videoRepo),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );

      await musicCubit.initialize();
      await videoCubit.initialize();

      // Cached image files & metadata are restored immediately without re-extraction.
      expect(
        musicCubit.state.tracks.first.artworkPath,
        equals(cachedAudioThumb.path),
      );
      expect(musicCubit.state.tracks.first.artworkChecked, isTrue);
      expect(musicCubit.state.tracks.first.artist, equals('Novaa Cached'));
      expect(
        videoCubit.state.videos.first.thumbnailPath,
        equals(cachedVideoThumb.path),
      );
      expect(videoCubit.state.videos.first.thumbnailChecked, isTrue);

      // Start playing USB video, then simulate car screen turning OFF and back ON.
      await videoCubit.openAndPlayVideo(videoCubit.state.videos.first);
      expect(videoCubit.state.isPlaying, isTrue);
      expect(storage.lastPlaybackType, equals('video'));
      expect(storage.resumePlaybackOnStartup, isTrue);

      await videoCubit.pauseForCarScreenOff();
      expect(videoCubit.state.isPlaying, isFalse);
      expect(storage.resumePlaybackOnStartup, isTrue);

      // Car screen wakes up -> autoResumeStream fires -> video resumes automatically.
      var autoResumeTriggered = false;
      final sub = sysDevice.autoResumeStream.listen((_) {
        autoResumeTriggered = true;
      });
      sysDevice.emitMockAutoResume();
      await Future<void>.delayed(Duration.zero);
      expect(autoResumeTriggered, isTrue);
      await videoCubit.resumeLastPlayback();
      expect(videoCubit.state.isPlaying, isTrue);
      await sub.cancel();

      await musicCubit.close();
      await videoCubit.close();

      // Simulate cold car boot where external USB mounts 3 seconds AFTER startup.
      await storage.setLastPlaybackType('audio');
      await storage.setLastTrackId(sampleTracks[0].id);
      await storage.setResumePlaybackOnStartup(true);

      final delayedRepo = _FakeMusicRepository([sampleTracks[1]]); // local only at boot
      final bootMusicCubit = MusicCubit(
        MusicLibraryUseCase(delayedRepo),
        storage,
        systemDevice: sysDevice,
        enablePlatformPlayer: false,
      );
      var delayedUsbCallbackFired = false;
      bootMusicCubit.onDelayedUsbTrackRestored = () {
        delayedUsbCallbackFired = true;
      };

      await bootMusicCubit.initialize();
      expect(bootMusicCubit.state.currentTrack?.id, equals(sampleTracks[1].id));

      // Now external USB drive mounts -> refreshLibrary restores the exact USB song!
      delayedRepo.items = sampleTracks;
      await bootMusicCubit.refreshLibrary();
      expect(delayedUsbCallbackFired, isTrue);
      expect(bootMusicCubit.state.currentTrack?.id, equals(sampleTracks[0].id));
      await bootMusicCubit.resumeLastPlayback();
      expect(bootMusicCubit.state.isPlaying, isTrue);

      await bootMusicCubit.close();
    },
  );
}
