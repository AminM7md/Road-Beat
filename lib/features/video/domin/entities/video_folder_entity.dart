import 'package:equatable/equatable.dart';
import 'video_item_entity.dart';

class VideoFolderEntity extends Equatable {
  final String id;
  final String name;
  final String path;
  final List<VideoItemEntity> videos;
  final bool isFromUsb;
  final String storageLabel;

  const VideoFolderEntity({
    required this.id,
    required this.name,
    required this.path,
    required this.videos,
    this.isFromUsb = false,
    String? storageLabel,
  }) : storageLabel = storageLabel ?? (isFromUsb ? 'External USB' : 'On Device');

  int get videoCount => videos.length;

  @override
  List<Object?> get props => [id, name, path, videos, isFromUsb, storageLabel];
}
