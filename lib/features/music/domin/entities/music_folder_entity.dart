import 'package:equatable/equatable.dart';
import 'music_track_entity.dart';

class MusicFolderEntity extends Equatable {
  final String id;
  final String name;
  final String path;
  final List<MusicTrackEntity> tracks;
  final bool isFromUsb;
  final String storageLabel;

  const MusicFolderEntity({
    required this.id,
    required this.name,
    required this.path,
    required this.tracks,
    this.isFromUsb = false,
    String? storageLabel,
  }) : storageLabel = storageLabel ?? (isFromUsb ? 'External USB' : 'On Device');

  int get trackCount => tracks.length;

  @override
  List<Object?> get props => [id, name, path, tracks, isFromUsb, storageLabel];
}
