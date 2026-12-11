import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/bluetooth/presentation/view model/bluetooth_cubit.dart';
import '../../features/home/data/datasources/home_local_datasource.dart';
import '../../features/home/data/repositories/home_repository_impl.dart';
import '../../features/home/domin/repositories/home_repository.dart';
import '../../features/home/domin/uescases/home_preferences_usecase.dart';
import '../../features/home/presentation/view model/home_cuibt.dart';
import '../../features/music/data/datasources/music_local_datasource.dart';
import '../../features/music/data/repositories/music_repository_impl.dart';
import '../../features/music/domin/repositories/music_repository.dart';
import '../../features/music/domin/uescases/music_library_usecase.dart';
import '../../features/music/presentation/view model/music_cubit.dart';
import '../../features/video/data/datasources/video_local_datasource.dart';
import '../../features/video/data/repositories/video_repository_impl.dart';
import '../../features/video/domin/repositories/video_repository.dart';
import '../../features/video/domin/uescases/video_library_usecase.dart';
import '../../features/video/presentation/view model/video_cubit.dart';
import '../utils/local_storage_service.dart';
import '../utils/system_device_service.dart';

final GetIt sl = GetIt.instance;

Future<void> setupServiceLocator({SharedPreferences? prefsOverride}) async {
  if (sl.isRegistered<LocalStorageService>()) {
    await sl.reset();
  }

  SharedPreferences? prefs = prefsOverride;
  if (prefs == null) {
    try {
      prefs = await SharedPreferences.getInstance().timeout(
        const Duration(milliseconds: 2500),
      );
    } catch (_) {
      prefs = null;
    }
  }
  if (prefs != null) {
    sl.registerSingleton<SharedPreferences>(prefs);
  }
  sl.registerLazySingleton<LocalStorageService>(
    () => LocalStorageService(prefs),
  );
  sl.registerLazySingleton<SystemDeviceService>(
    () => SystemDeviceService(),
  );

  // Home MVVM
  sl.registerLazySingleton<HomeLocalDataSource>(
    () => HomeLocalDataSource(sl<LocalStorageService>()),
  );
  sl.registerLazySingleton<HomeRepository>(
    () => HomeRepositoryImpl(sl<HomeLocalDataSource>()),
  );
  sl.registerLazySingleton<HomePreferencesUseCase>(
    () => HomePreferencesUseCase(sl<HomeRepository>()),
  );
  sl.registerLazySingleton<HomeCubit>(
    () => HomeCubit(
      sl<HomePreferencesUseCase>(),
      systemDevice: sl<SystemDeviceService>(),
    ),
  );

  // Music MVVM
  sl.registerLazySingleton<MusicLocalDataSource>(
    () => MusicLocalDataSource(
      sl<LocalStorageService>(),
      systemDevice: sl<SystemDeviceService>(),
    ),
  );
  sl.registerLazySingleton<MusicRepository>(
    () => MusicRepositoryImpl(sl<MusicLocalDataSource>()),
  );
  sl.registerLazySingleton<MusicLibraryUseCase>(
    () => MusicLibraryUseCase(sl<MusicRepository>()),
  );
  sl.registerLazySingleton<MusicCubit>(
    () => MusicCubit(
      sl<MusicLibraryUseCase>(),
      sl<LocalStorageService>(),
      systemDevice: sl<SystemDeviceService>(),
    ),
  );

  // Video MVVM
  sl.registerLazySingleton<VideoLocalDataSource>(
    () => VideoLocalDataSource(
      sl<LocalStorageService>(),
      systemDevice: sl<SystemDeviceService>(),
    ),
  );
  sl.registerLazySingleton<VideoRepository>(
    () => VideoRepositoryImpl(sl<VideoLocalDataSource>()),
  );
  sl.registerLazySingleton<VideoLibraryUseCase>(
    () => VideoLibraryUseCase(sl<VideoRepository>()),
  );
  sl.registerLazySingleton<VideoCubit>(
    () => VideoCubit(
      sl<VideoLibraryUseCase>(),
      sl<LocalStorageService>(),
      systemDevice: sl<SystemDeviceService>(),
    ),
  );
  sl.registerLazySingleton<BluetoothCubit>(
    () => BluetoothCubit(systemDevice: sl<SystemDeviceService>()),
  );
}
