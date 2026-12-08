import '../../domin/entities/video_item_entity.dart';
import '../../domin/repositories/video_repository.dart';
import '../datasources/video_local_datasource.dart';

class VideoRepositoryImpl implements VideoRepository {
  final VideoLocalDataSource _dataSource;

  const VideoRepositoryImpl(this._dataSource);

  @override
  Future<List<VideoItemEntity>> loadVideoLibrary() =>
      _dataSource.scanVideoLibrary();

  @override
  Future<List<VideoItemEntity>> pickVideoFiles() =>
      _dataSource.pickVideoFiles();

  @override
  Future<List<VideoItemEntity>> pickVideoFolder() =>
      _dataSource.pickVideoFolder();
}
