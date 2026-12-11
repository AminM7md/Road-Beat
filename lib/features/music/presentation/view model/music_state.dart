import 'package:equatable/equatable.dart';

import '../../../../core/widgets/media_source_badge.dart';
import '../../domin/entities/music_folder_entity.dart';
import '../../domin/entities/music_track_entity.dart';

enum AudioRepeatMode {
  off,
  all,
  one;

  static AudioRepeatMode fromStorage(String raw) {
    return AudioRepeatMode.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AudioRepeatMode.off,
    );
  }
}

enum MusicLibraryMode { tracks, folders }

class MusicState extends Equatable {
  final bool isLoading;
  final List<MusicTrackEntity> tracks;
  final List<MusicFolderEntity> folders;
  final List<MusicTrackEntity> queue;
  final MusicFolderEntity? selectedFolder;
  final MusicTrackEntity? currentTrack;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final double volume;
  final bool isMuted;
  final bool isShuffle;
  final AudioRepeatMode repeatMode;
  final MediaSourceFilter sourceFilter;
  final MusicLibraryMode libraryMode;
  final String sourceBreadcrumb;
  final String? errorMessage;

  const MusicState({
    this.isLoading = false,
    this.tracks = const [],
    this.folders = const [],
    this.queue = const [],
    this.selectedFolder,
    this.currentTrack,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 0.65,
    this.isMuted = false,
    this.isShuffle = false,
    this.repeatMode = AudioRepeatMode.off,
    this.sourceFilter = MediaSourceFilter.all,
    this.libraryMode = MusicLibraryMode.folders,
    this.sourceBreadcrumb = 'On Device  /  Audio',
    this.errorMessage,
  });

  List<MusicTrackEntity> get filteredTracks =>
      tracks.where((t) => sourceFilter.matches(t.isFromUsb)).toList();

  List<MusicFolderEntity> get filteredFolders =>
      folders.where((f) => sourceFilter.matches(f.isFromUsb)).toList();

  int get usbTrackCount => tracks.where((t) => t.isFromUsb).length;
  int get deviceTrackCount => tracks.where((t) => !t.isFromUsb).length;

  Duration get effectiveDuration {
    if (duration > Duration.zero) return duration;
    return currentTrack?.duration ?? Duration.zero;
  }

  double get progressFraction {
    final totalMs = effectiveDuration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  double get effectiveVolume => isMuted ? 0.0 : volume.clamp(0.0, 1.0);

  MusicTrackEntity? get nextTrack {
    final activeList = queue.isNotEmpty ? queue : tracks;
    if (activeList.isEmpty || currentTrack == null) return null;
    final idx = activeList.indexWhere((t) => t.id == currentTrack!.id);
    if (idx < 0) return activeList.first;
    if (activeList.length == 1) return activeList.first;
    return activeList[(idx + 1) % activeList.length];
  }

  MusicState copyWith({
    bool? isLoading,
    List<MusicTrackEntity>? tracks,
    List<MusicFolderEntity>? folders,
    List<MusicTrackEntity>? queue,
    MusicFolderEntity? selectedFolder,
    bool clearSelectedFolder = false,
    MusicTrackEntity? currentTrack,
    bool clearCurrentTrack = false,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    double? volume,
    bool? isMuted,
    bool? isShuffle,
    AudioRepeatMode? repeatMode,
    MediaSourceFilter? sourceFilter,
    MusicLibraryMode? libraryMode,
    String? sourceBreadcrumb,
    String? errorMessage,
  }) {
    return MusicState(
      isLoading: isLoading ?? this.isLoading,
      tracks: tracks ?? this.tracks,
      folders: folders ?? this.folders,
      queue: queue ?? this.queue,
      selectedFolder: clearSelectedFolder
          ? null
          : (selectedFolder ?? this.selectedFolder),
      currentTrack: clearCurrentTrack
          ? null
          : (currentTrack ?? this.currentTrack),
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      isMuted: isMuted ?? this.isMuted,
      isShuffle: isShuffle ?? this.isShuffle,
      repeatMode: repeatMode ?? this.repeatMode,
      sourceFilter: sourceFilter ?? this.sourceFilter,
      libraryMode: libraryMode ?? this.libraryMode,
      sourceBreadcrumb: sourceBreadcrumb ?? this.sourceBreadcrumb,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [
    isLoading,
    tracks,
    folders,
    queue,
    selectedFolder,
    currentTrack,
    isPlaying,
    position,
    duration,
    volume,
    isMuted,
    isShuffle,
    repeatMode,
    sourceFilter,
    libraryMode,
    sourceBreadcrumb,
    errorMessage,
  ];
}
