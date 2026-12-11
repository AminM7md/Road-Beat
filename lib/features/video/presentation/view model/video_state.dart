import 'package:equatable/equatable.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/widgets/media_source_badge.dart';
import '../../domin/entities/video_folder_entity.dart';
import '../../domin/entities/video_item_entity.dart';

enum VideoAspectMode {
  fit('Fit'),
  fill('Fill'),
  stretch('Stretch');

  const VideoAspectMode(this.label);
  final String label;

  VideoAspectMode get next =>
      VideoAspectMode.values[(index + 1) % VideoAspectMode.values.length];
}

enum VideoRepeatMode {
  off,
  all,
  one;

  static VideoRepeatMode fromStorage(String value) =>
      VideoRepeatMode.values.firstWhere(
        (mode) => mode.name == value,
        orElse: () => VideoRepeatMode.off,
      );
}

enum VideoLibraryMode { videos, folders }

class VideoState extends Equatable {
  final bool isLoading;
  final List<VideoItemEntity> videos;
  final List<VideoFolderEntity> folders;
  final List<VideoItemEntity> queue;
  final VideoFolderEntity? selectedFolder;
  final VideoItemEntity? currentVideo;
  final VideoPlayerController? controller;
  final bool isControllerInitialized;
  final bool isPreparingVideo;
  final bool isUsingPlatformView;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final bool isMuted;
  final bool isFullscreenActive;
  final VideoAspectMode aspectMode;
  final bool isShuffle;
  final VideoRepeatMode repeatMode;
  final VideoLibraryMode libraryMode;
  final MediaSourceFilter sourceFilter;
  final String? errorMessage;

  const VideoState({
    this.isLoading = false,
    this.videos = const [],
    this.folders = const [],
    this.queue = const [],
    this.selectedFolder,
    this.currentVideo,
    this.controller,
    this.isControllerInitialized = false,
    this.isPreparingVideo = false,
    this.isUsingPlatformView = false,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isMuted = false,
    this.isFullscreenActive = false,
    this.aspectMode = VideoAspectMode.fill,
    this.isShuffle = false,
    this.repeatMode = VideoRepeatMode.off,
    this.libraryMode = VideoLibraryMode.folders,
    this.sourceFilter = MediaSourceFilter.all,
    this.errorMessage,
  });

  List<VideoItemEntity> get filteredVideos =>
      videos.where((v) => sourceFilter.matches(v.isFromUsb)).toList();

  List<VideoFolderEntity> get filteredFolders =>
      folders.where((f) => sourceFilter.matches(f.isFromUsb)).toList();

  int get usbVideoCount => videos.where((v) => v.isFromUsb).length;
  int get deviceVideoCount => videos.where((v) => !v.isFromUsb).length;

  Duration get effectiveDuration {
    if (duration > Duration.zero) return duration;
    return currentVideo?.duration ?? Duration.zero;
  }

  double get progressFraction {
    final totalMs = effectiveDuration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  VideoState copyWith({
    bool? isLoading,
    List<VideoItemEntity>? videos,
    List<VideoFolderEntity>? folders,
    List<VideoItemEntity>? queue,
    VideoFolderEntity? selectedFolder,
    bool clearSelectedFolder = false,
    VideoItemEntity? currentVideo,
    bool clearCurrentVideo = false,
    VideoPlayerController? controller,
    bool clearController = false,
    bool? isControllerInitialized,
    bool? isPreparingVideo,
    bool? isUsingPlatformView,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    bool? isMuted,
    bool? isFullscreenActive,
    VideoAspectMode? aspectMode,
    bool? isShuffle,
    VideoRepeatMode? repeatMode,
    VideoLibraryMode? libraryMode,
    MediaSourceFilter? sourceFilter,
    String? errorMessage,
  }) {
    return VideoState(
      isLoading: isLoading ?? this.isLoading,
      videos: videos ?? this.videos,
      folders: folders ?? this.folders,
      queue: queue ?? this.queue,
      selectedFolder: clearSelectedFolder
          ? null
          : (selectedFolder ?? this.selectedFolder),
      currentVideo: clearCurrentVideo
          ? null
          : (currentVideo ?? this.currentVideo),
      controller: clearController ? null : (controller ?? this.controller),
      isControllerInitialized:
          isControllerInitialized ?? this.isControllerInitialized,
      isPreparingVideo: isPreparingVideo ?? this.isPreparingVideo,
      isUsingPlatformView: isUsingPlatformView ?? this.isUsingPlatformView,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      isMuted: isMuted ?? this.isMuted,
      isFullscreenActive: isFullscreenActive ?? this.isFullscreenActive,
      aspectMode: aspectMode ?? this.aspectMode,
      isShuffle: isShuffle ?? this.isShuffle,
      repeatMode: repeatMode ?? this.repeatMode,
      libraryMode: libraryMode ?? this.libraryMode,
      sourceFilter: sourceFilter ?? this.sourceFilter,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [
    isLoading,
    videos,
    folders,
    queue,
    selectedFolder,
    currentVideo,
    controller,
    isControllerInitialized,
    isPreparingVideo,
    isUsingPlatformView,
    isPlaying,
    position,
    duration,
    isMuted,
    isFullscreenActive,
    aspectMode,
    isShuffle,
    repeatMode,
    libraryMode,
    sourceFilter,
    errorMessage,
  ];
}
