import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
import 'package:road_beat/features/music/domin/entities/music_track_entity.dart';
import 'package:road_beat/features/music/domin/repositories/music_repository.dart';
import 'package:road_beat/features/music/domin/uescases/music_library_usecase.dart';
import 'package:road_beat/features/music/presentation/view model/music_cubit.dart';
import 'package:road_beat/features/video/domin/entities/video_item_entity.dart';
import 'package:road_beat/features/video/domin/repositories/video_repository.dart';
import 'package:road_beat/features/video/domin/uescases/video_library_usecase.dart';
import 'package:road_beat/features/video/presentation/view model/video_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMusicRepository implements MusicRepository {
  const _FakeMusicRepository();

  static const items = [
    MusicTrackEntity(
      id: '/usb/Music/Night drive/midnight_drive.flac',
      filePath: '/usb/Music/Night drive/midnight_drive.flac',
      title: 'Midnight Drive With A Very Long Title That Must Not Overflow',
      artist: 'Novaa',
      album: 'Nightfall',
      folderName: 'Night drive',
      folderPath: '/usb/Music/Night drive',
      duration: Duration(minutes: 4, seconds: 18),
      formatLabel: 'FLAC  ·  LOSSLESS',
      year: 2026,
    ),
    MusicTrackEntity(
      id: '/usb/Music/Night drive/ocean_eyes.flac',
      filePath: '/usb/Music/Night drive/ocean_eyes.flac',
      title: 'Ocean Eyes',
      artist: 'Luna Bay',
      album: 'Tidal',
      folderName: 'Night drive',
      folderPath: '/usb/Music/Night drive',
      duration: Duration(minutes: 3, seconds: 46),
      formatLabel: 'FLAC  ·  LOSSLESS',
    ),
  ];

  @override
  Future<List<MusicTrackEntity>> loadAudioLibrary() async => items;

  @override
  Future<List<MusicTrackEntity>> pickAudioFiles() async => items;

  @override
  Future<List<MusicTrackEntity>> pickAudioFolder() async => items;
}

class _FakeVideoRepository implements VideoRepository {
  const _FakeVideoRepository();

  static const items = [
    VideoItemEntity(
      id: '/usb/Videos/Road trips/mountains.mp4',
      filePath: '/usb/Videos/Road trips/mountains.mp4',
      title: 'Into the mountains',
      folderName: 'Road trips',
      folderPath: '/usb/Videos/Road trips',
      duration: Duration(minutes: 12, seconds: 34),
      format: 'MP4',
      resolutionLabel: '1080p',
    ),
  ];

  @override
  Future<List<VideoItemEntity>> loadVideoLibrary() async => items;

  @override
  Future<List<VideoItemEntity>> pickVideoFiles() async => items;

  @override
  Future<List<VideoItemEntity>> pickVideoFolder() async => items;
}

const _sizes = <Size>[
  Size(1920, 1080), // large head unit / desktop
  Size(1920, 720), // 12.3" ultrawide car display
  Size(1280, 720), // 9"/10" QLED car display
  Size(1280, 480), // 10.25" ultrawide car display
  Size(1024, 600), // standard 7"/9" Android car screen
  Size(800, 480), // 7" WVGA Android car screen
  Size(851, 392), // phone landscape
  Size(700, 360), // tiny landscape window
  Size(800, 1280), // Tesla-style portrait head unit
  Size(412, 892), // phone portrait
  Size(360, 640), // small phone portrait
  Size(320, 568), // very small phone
];

void main() {
  for (final size in _sizes) {
    testWidgets(
      'every screen renders without overflow at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final storage = LocalStorageService(
          await SharedPreferences.getInstance(),
        );
        final sysDevice = SystemDeviceService(enablePlatformChannel: false)
          ..setMockUsbStatus(
            connected: true,
            usbNames: const ['LIFE STEPS', 'SanDisk'],
            usbPaths: const ['/usb1', '/usb2'],
          )
          ..setMockBluetoothStatus(
            const BluetoothAudioSnapshot(
              enabled: true,
              isConnected: true,
              deviceName: 'My Phone',
              deviceAddress: '11:22:33:44:55:66',
              isPlaying: false,
              title: 'Highway Night Cruise With Long Track Name',
              artist: 'Car Bluetooth Artist',
              album: 'Phone Stream Album',
              positionMs: 65000,
              durationMs: 210000,
            ),
          );
        final homeCubit = HomeCubit(
          HomePreferencesUseCase(
            HomeRepositoryImpl(HomeLocalDataSource(storage)),
          ),
          systemDevice: sysDevice,
        );
        final musicCubit = MusicCubit(
          const MusicLibraryUseCase(_FakeMusicRepository()),
          storage,
          enablePlatformPlayer: false,
        );
        final videoCubit = VideoCubit(
          const VideoLibraryUseCase(_FakeVideoRepository()),
          storage,
          enablePlatformPlayer: false,
        );
        final bluetoothCubit = BluetoothCubit(systemDevice: sysDevice);
        await musicCubit.initialize();
        await videoCubit.initialize();
        await bluetoothCubit.initialize();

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
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'home');

        for (final section in RoadBeatSection.values) {
          if (section == RoadBeatSection.videoFullscreen) continue;
          await homeCubit.navigateTo(section);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$section at ${size.width}x${size.height}',
          );
        }

        // Fullscreen is its own route.
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        navigator.pushNamed(Routes.videoFullscreen);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'fullscreen');

        addTearDown(() async {
          await homeCubit.close();
          await musicCubit.close();
          await videoCubit.close();
          await bluetoothCubit.close();
          await sysDevice.dispose();
        });
      },
    );
  }
}
