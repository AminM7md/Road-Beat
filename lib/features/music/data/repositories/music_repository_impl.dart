import '../../domin/entities/music_track_entity.dart';
import '../../domin/repositories/music_repository.dart';
import '../datasources/music_local_datasource.dart';

class MusicRepositoryImpl implements MusicRepository {
  final MusicLocalDataSource _dataSource;

  const MusicRepositoryImpl(this._dataSource);

  @override
  Future<List<MusicTrackEntity>> loadAudioLibrary() =>
      _dataSource.scanAudioLibrary();

  @override
  Future<List<MusicTrackEntity>> pickAudioFiles() =>
      _dataSource.pickAudioFiles();

  @override
  Future<List<MusicTrackEntity>> pickAudioFolder() =>
      _dataSource.pickAudioFolder();
}
