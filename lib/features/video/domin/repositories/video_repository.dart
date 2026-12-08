import '../entities/video_item_entity.dart';

abstract class VideoRepository {
  Future<List<VideoItemEntity>> loadVideoLibrary();
  Future<List<VideoItemEntity>> pickVideoFiles();
  Future<List<VideoItemEntity>> pickVideoFolder();
}
