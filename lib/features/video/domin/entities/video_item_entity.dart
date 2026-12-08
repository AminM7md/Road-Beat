import 'dart:typed_data';
import 'package:equatable/equatable.dart';

class VideoItemEntity extends Equatable {
  final String id;
  final String filePath;
  final String? mediaStoreUri;
  final String title;
  final String folderName;
  final String folderPath;
  final Duration duration;
  final String format;
  final String resolutionLabel;
  final String? thumbnailPath;
  final Uint8List? thumbnailBytes;
  final bool thumbnailChecked;
  final bool isFromUsb;
  final String storageLabel;

  const VideoItemEntity({
    required this.id,
    required this.filePath,
    this.mediaStoreUri,
    required this.title,
    required this.folderName,
    required this.folderPath,
    required this.duration,
    required this.format,
    required this.resolutionLabel,
    this.thumbnailPath,
    this.thumbnailBytes,
    this.thumbnailChecked = false,
    this.isFromUsb = false,
    String? storageLabel,
  }) : storageLabel = storageLabel ?? (isFromUsb ? 'External USB' : 'On Device');

  bool get hasOwnThumbnail =>
      (thumbnailPath != null && thumbnailPath!.isNotEmpty) ||
      (thumbnailBytes != null && thumbnailBytes!.isNotEmpty);

  Map<String, Object?> toJson() => {
    'id': id,
    'filePath': filePath,
    'mediaStoreUri': mediaStoreUri,
    'title': title,
    'folderName': folderName,
    'folderPath': folderPath,
    'durationMs': duration.inMilliseconds,
    'format': format,
    'resolutionLabel': resolutionLabel,
    'thumbnailPath': thumbnailPath,
    'thumbnailChecked': thumbnailChecked,
    'isFromUsb': isFromUsb,
    'storageLabel': storageLabel,
  };

  factory VideoItemEntity.fromJson(Map<String, dynamic> map) {
    final fromUsb = map['isFromUsb'] == true;
    return VideoItemEntity(
      id: map['id']?.toString() ?? '',
      filePath: map['filePath']?.toString() ?? '',
      mediaStoreUri: map['mediaStoreUri']?.toString(),
      title: map['title']?.toString() ?? 'Video',
      folderName: map['folderName']?.toString() ?? 'Videos',
      folderPath: map['folderPath']?.toString() ?? '',
      duration: Duration(
        milliseconds: (map['durationMs'] as num?)?.toInt() ?? 0,
      ),
      format: map['format']?.toString() ?? 'MP4',
      resolutionLabel: map['resolutionLabel']?.toString() ?? 'HD',
      thumbnailPath: map['thumbnailPath']?.toString(),
      thumbnailChecked: map['thumbnailChecked'] == true,
      isFromUsb: fromUsb,
      storageLabel: map['storageLabel']?.toString(),
    );
  }

  VideoItemEntity copyWith({
    Duration? duration,
    String? resolutionLabel,
    String? thumbnailPath,
    Uint8List? thumbnailBytes,
    bool? thumbnailChecked,
    bool? isFromUsb,
    String? storageLabel,
  }) {
    return VideoItemEntity(
      id: id,
      filePath: filePath,
      mediaStoreUri: mediaStoreUri,
      title: title,
      folderName: folderName,
      folderPath: folderPath,
      duration: duration ?? this.duration,
      format: format,
      resolutionLabel: resolutionLabel ?? this.resolutionLabel,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
      thumbnailChecked: thumbnailChecked ?? this.thumbnailChecked,
      isFromUsb: isFromUsb ?? this.isFromUsb,
      storageLabel: storageLabel ?? this.storageLabel,
    );
  }

  @override
  List<Object?> get props => [
        id,
        filePath,
        mediaStoreUri,
        title,
        folderName,
        folderPath,
        duration,
        format,
        resolutionLabel,
        thumbnailPath,
        thumbnailBytes?.length,
        thumbnailChecked,
        isFromUsb,
        storageLabel,
      ];
}
