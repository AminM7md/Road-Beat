import '../entities/video_item_entity.dart';
import '../repositories/video_repository.dart';

class VideoLibraryUseCase {
  final VideoRepository _repository;

  const VideoLibraryUseCase(this._repository);

  Future<List<VideoItemEntity>> loadLibrary() =>
      _repository.loadVideoLibrary();

  Future<List<VideoItemEntity>> pickFiles() => _repository.pickVideoFiles();

  Future<List<VideoItemEntity>> pickFolder() => _repository.pickVideoFolder();
}
