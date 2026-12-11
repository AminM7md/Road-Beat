import 'dart:typed_data';
import 'package:equatable/equatable.dart';

class MusicTrackEntity extends Equatable {
  final String id;
  final String filePath;
  final String? mediaStoreUri;
  final String? albumArtUri;
  final String title;
  final String artist;
  final String album;
  final String folderName;
  final String folderPath;
  final Duration duration;
  final String formatLabel;
  final int? year;
  final String? artworkPath;
  final Uint8List? coverBytes;
  final bool artworkChecked;
  final bool isFromUsb;
  final String storageLabel;

  const MusicTrackEntity({
    required this.id,
    required this.filePath,
    this.mediaStoreUri,
    this.albumArtUri,
    required this.title,
    required this.artist,
    required this.album,
    required this.folderName,
    required this.folderPath,
    required this.duration,
    required this.formatLabel,
    this.year,
    this.artworkPath,
    this.coverBytes,
    this.artworkChecked = false,
    this.isFromUsb = false,
    String? storageLabel,
  }) : storageLabel = storageLabel ?? (isFromUsb ? 'External USB' : 'On Device');

  bool get hasOwnArtwork =>
      (artworkPath != null && artworkPath!.isNotEmpty) ||
      (coverBytes != null && coverBytes!.isNotEmpty);

  Map<String, Object?> toJson() => {
    'id': id,
    'filePath': filePath,
    'mediaStoreUri': mediaStoreUri,
    'albumArtUri': albumArtUri,
    'title': title,
    'artist': artist,
    'album': album,
    'folderName': folderName,
    'folderPath': folderPath,
    'durationMs': duration.inMilliseconds,
    'formatLabel': formatLabel,
    'year': year,
    'artworkPath': artworkPath,
    'artworkChecked': artworkChecked,
    'isFromUsb': isFromUsb,
    'storageLabel': storageLabel,
  };

  factory MusicTrackEntity.fromJson(Map<String, dynamic> map) {
    final fromUsb = map['isFromUsb'] == true;
    return MusicTrackEntity(
      id: map['id']?.toString() ?? '',
      filePath: map['filePath']?.toString() ?? '',
      mediaStoreUri: map['mediaStoreUri']?.toString(),
      albumArtUri: map['albumArtUri']?.toString(),
      title: map['title']?.toString() ?? 'Audio',
      artist: map['artist']?.toString() ?? 'Unknown Artist',
      album: map['album']?.toString() ?? 'Audio',
      folderName: map['folderName']?.toString() ?? 'Audio',
      folderPath: map['folderPath']?.toString() ?? '',
      duration: Duration(
        milliseconds: (map['durationMs'] as num?)?.toInt() ?? 0,
      ),
      formatLabel: map['formatLabel']?.toString() ?? 'AUDIO',
      year: (map['year'] as num?)?.toInt(),
      artworkPath: map['artworkPath']?.toString(),
      artworkChecked: map['artworkChecked'] == true,
      isFromUsb: fromUsb,
      storageLabel: map['storageLabel']?.toString(),
    );
  }

  MusicTrackEntity copyWith({
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    int? year,
    String? artworkPath,
    Uint8List? coverBytes,
    bool? artworkChecked,
    bool? isFromUsb,
    String? storageLabel,
  }) {
    return MusicTrackEntity(
      id: id,
      filePath: filePath,
      mediaStoreUri: mediaStoreUri,
      albumArtUri: albumArtUri,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      folderName: folderName,
      folderPath: folderPath,
      duration: duration ?? this.duration,
      formatLabel: formatLabel,
      year: year ?? this.year,
      artworkPath: artworkPath ?? this.artworkPath,
      coverBytes: coverBytes ?? this.coverBytes,
      artworkChecked: artworkChecked ?? this.artworkChecked,
      isFromUsb: isFromUsb ?? this.isFromUsb,
      storageLabel: storageLabel ?? this.storageLabel,
    );
  }

  @override
  List<Object?> get props => [
        id,
        filePath,
        mediaStoreUri,
        albumArtUri,
        title,
        artist,
        album,
        folderName,
        folderPath,
        duration,
        formatLabel,
        year,
        artworkPath,
        coverBytes?.length,
        artworkChecked,
        isFromUsb,
        storageLabel,
      ];
}
