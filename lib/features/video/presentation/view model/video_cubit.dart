import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

import '../../../../core/utils/local_storage_service.dart';
import '../../../../core/utils/system_device_service.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../domin/entities/video_folder_entity.dart';
import '../../domin/entities/video_item_entity.dart';
import '../../domin/uescases/video_library_usecase.dart';
import 'video_state.dart';

class VideoCubit extends Cubit<VideoState> {
  final VideoLibraryUseCase _useCase;
  final LocalStorageService _storage;
  final SystemDeviceService _systemDevice;
  final bool enablePlatformPlayer;
  FcNativeVideoThumbnail? _thumbnailPlugin;

  VideoPlayerController? _controller;
  VideoPlayerController? _completedController;
  StreamSubscription<SystemVolumeSnapshot>? _systemVolumeSub;
  int _lastPersistedSec = -1;
  int _scanGeneration = 0;
  String? _pendingSavedVideoId;
  Duration _pendingSavedPosition = Duration.zero;
  final Map<String, VideoItemEntity> _cachedCatalogById = {};
  bool _catalogHydrated = false;
  Timer? _persistTimer;
  bool _audioSessionConfigured = false;
  final Set<String> _inFlightPriorityVideoIds = <String>{};
  VoidCallback? onDelayedUsbVideoRestored;

  VideoCubit(
    this._useCase,
    this._storage, {
    SystemDeviceService? systemDevice,
    this.enablePlatformPlayer = true,
  }) : _systemDevice =
           systemDevice ?? SystemDeviceService(enablePlatformChannel: false),
       super(
         VideoState(
           isShuffle: _storage.videoShuffle,
           repeatMode: VideoRepeatMode.fromStorage(_storage.videoRepeatMode),
         ),
       ) {
    _systemVolumeSub = _systemDevice.volumeStream.listen((snap) {
      if (isClosed) return;
      emit(state.copyWith(isMuted: snap.isMuted));
    });
  }

  void _ensureCatalogCacheLoaded() {
    if (_catalogHydrated) return;
    _catalogHydrated = true;
    for (final raw in _storage.cachedVideoCatalog) {
      final item = VideoItemEntity.fromJson(raw);
      if (item.id.isNotEmpty) {
        _cachedCatalogById[item.id] = item;
      }
    }
  }

  List<VideoItemEntity> _mergeWithPersistentCache(
    List<VideoItemEntity> scanned,
  ) {
    _ensureCatalogCacheLoaded();
    if (scanned.isEmpty) return scanned;
    final merged = <VideoItemEntity>[];
    for (final video in scanned) {
      final cached = _cachedCatalogById[video.id];
      if (cached == null) {
        _cachedCatalogById[video.id] = video;
        merged.add(video);
        continue;
      }

      String? thumbPath = video.thumbnailPath;
      if ((thumbPath == null || thumbPath.isEmpty) &&
          cached.thumbnailPath != null &&
          cached.thumbnailPath!.isNotEmpty &&
          File(cached.thumbnailPath!).existsSync()) {
        thumbPath = cached.thumbnailPath;
      }

      final preferCachedMeta =
          cached.thumbnailChecked && !video.thumbnailChecked;
      final updated = video.copyWith(
        duration: ((video.duration == Duration.zero || preferCachedMeta) &&
                cached.duration > Duration.zero)
            ? cached.duration
            : null,
        resolutionLabel:
            ((video.resolutionLabel == 'HD' || preferCachedMeta) &&
                cached.resolutionLabel != 'HD' &&
                cached.resolutionLabel.isNotEmpty)
            ? cached.resolutionLabel
            : null,
        thumbnailPath: thumbPath,
        thumbnailChecked:
            video.thumbnailChecked ||
            (thumbPath != null && thumbPath.isNotEmpty) ||
            cached.thumbnailChecked,
      );
      _cachedCatalogById[updated.id] = updated;
      merged.add(updated);
    }
    return merged;
  }

  // Serializing up to 1500 entries is heavy for the UI isolate, so batch it:
  // many enrichment updates collapse into one write instead of one per batch.
  void _persistCatalogSnapshot(List<VideoItemEntity> videos) {
    for (final v in videos) {
      _cachedCatalogById[v.id] = v;
    }
    if (_cachedCatalogById.isEmpty) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(seconds: 3), _flushCatalogSnapshot);
  }

  void _flushCatalogSnapshot() {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (_cachedCatalogById.isEmpty) return;
    final serialized = _cachedCatalogById.values
        .take(1500)
        .map((v) => v.toJson())
        .toList(growable: false);
    unawaited(_storage.setCachedVideoCatalog(serialized));
  }

  void _syncNativePlaybackNotification({bool? playingOverride}) {
    final video = state.currentVideo;
    final playing = playingOverride ?? state.isPlaying;
    unawaited(
      _systemDevice.updatePlaybackState(
        title: video?.title ?? 'Road Beat Video',
        subtitle: video != null
            ? '${video.storageLabel} · ${video.folderName}'
            : null,
        isPlaying: playing,
      ),
    );
  }

  Future<void> initialize() async {
    final gen = ++_scanGeneration;
    _ensureCatalogCacheLoaded();
    emit(state.copyWith(isLoading: true));
    final sysVol = await _systemDevice.getSystemVolume();
    if (!isClosed) {
      emit(state.copyWith(isMuted: sysVol.isMuted));
    }
    final rawVideos = await _useCase.loadLibrary();
    if (isClosed || gen != _scanGeneration) return;
    final videos = _mergeWithPersistentCache(rawVideos);
    _persistCatalogSnapshot(videos);
    await _applyLoadedVideos(videos, restoreSavedState: true);
    unawaited(_enrichVideosThumbnails(gen));
  }

  Future<void> refreshLibrary() async {
    final gen = ++_scanGeneration;
    if (state.videos.isEmpty) {
      emit(state.copyWith(isLoading: true));
    }
    final rawVideos = await _useCase.loadLibrary();
    if (isClosed || gen != _scanGeneration) return;
    final videos = _mergeWithPersistentCache(rawVideos);
    _persistCatalogSnapshot(videos);
    await _applyLoadedVideos(videos);
    unawaited(_enrichVideosThumbnails(gen));
  }

  void setSourceFilter(MediaSourceFilter filter) {
    if (state.sourceFilter == filter) return;
    emit(state.copyWith(sourceFilter: filter));
  }

  void setFullscreenActive(bool active) {
    if (state.isFullscreenActive == active) return;
    emit(state.copyWith(isFullscreenActive: active));
  }

  void setLibraryMode(VideoLibraryMode mode) {
    if (state.libraryMode == mode) return;
    emit(state.copyWith(libraryMode: mode));
  }

  Future<void> toggleShuffle() async {
    final enabled = !state.isShuffle;
    emit(state.copyWith(isShuffle: enabled));
    await _storage.setVideoShuffle(enabled);
  }

  Future<void> cycleRepeatMode() async {
    final next = VideoRepeatMode
        .values[(state.repeatMode.index + 1) % VideoRepeatMode.values.length];
    emit(state.copyWith(repeatMode: next));
    await _storage.setVideoRepeatMode(next.name);
  }

  void _applyEnrichedVideoMap(Map<String, VideoItemEntity> updates) {
    if (isClosed || updates.isEmpty) return;
    final nextVideos = state.videos
        .map((v) => updates[v.id] ?? v)
        .toList(growable: false);
    final nextFolders = _groupFolders(nextVideos);
    final nextQueue = state.queue
        .map((v) => updates[v.id] ?? v)
        .toList(growable: false);
    final nextCurrent = state.currentVideo == null
        ? null
        : (updates[state.currentVideo!.id] ?? state.currentVideo);
    VideoFolderEntity? nextSelectedFolder = state.selectedFolder;
    final selectedFolderId = nextSelectedFolder?.id;
    if (selectedFolderId != null) {
      for (final f in nextFolders) {
        if (f.id == selectedFolderId) {
          nextSelectedFolder = f;
          break;
        }
      }
    }

    emit(
      state.copyWith(
        videos: nextVideos,
        folders: nextFolders,
        queue: nextQueue,
        selectedFolder: nextSelectedFolder,
        currentVideo: nextCurrent,
      ),
    );
    _persistCatalogSnapshot(nextVideos);
  }

  /// Fast-lane video frame extraction on the dedicated priority executor so the active
  /// video (in Video Player and Home dock) and newly opened folders get thumbnails immediately.
  Future<void> _enrichPriorityVideos(List<VideoItemEntity?> candidates) async {
    final targets = <VideoItemEntity>[];
    for (final v in candidates) {
      if (v == null || v.hasOwnThumbnail) continue;
      if (_inFlightPriorityVideoIds.add(v.id)) {
        targets.add(v);
      }
    }
    if (targets.isEmpty) return;

    try {
      final updates = <String, VideoItemEntity>{};
      for (final video in targets) {
        if (isClosed) return;
        final details = await _systemDevice.extractMediaDetails(
          uri: video.filePath,
          mediaStoreUri: video.mediaStoreUri,
          isVideo: true,
        );
        String? thumbPath = details?.thumbPath;
        if ((thumbPath == null || thumbPath.isEmpty) && enablePlatformPlayer) {
          thumbPath = await _fallbackSaveVideoThumb(video.filePath);
        }
        final durMs = details?.durationMs ?? 0;
        final current = state.videos.firstWhere(
          (item) => item.id == video.id,
          orElse: () => video,
        );
        final hasThumb = thumbPath != null && thumbPath.isNotEmpty;
        final hasNewDur = current.duration == Duration.zero && durMs > 0;
        final newRes =
            (details?.resolutionLabel != null &&
                details!.resolutionLabel!.isNotEmpty)
            ? details.resolutionLabel
            : null;
        if (!hasThumb && !hasNewDur && newRes == null) continue;
        updates[video.id] = current.copyWith(
          thumbnailPath: hasThumb ? thumbPath : null,
          thumbnailChecked: hasThumb || current.thumbnailChecked,
          duration: hasNewDur ? Duration(milliseconds: durMs) : null,
          resolutionLabel: newRes,
        );
      }
      _applyEnrichedVideoMap(updates);
    } finally {
      for (final v in targets) {
        _inFlightPriorityVideoIds.remove(v.id);
      }
    }
  }

  /// Pre-warms a random/folder-representative slice of video thumbnails during the Splash screen
  /// so the Home Videos card and initial Folders view show real frames on frame 1.
  Future<void> prewarmInitialThumbnails({int maxItems = 6}) async {
    if (isClosed || state.videos.isEmpty) return;
    if (state.videos.where((v) => v.hasOwnThumbnail).length >= 2) return;

    final picks = <VideoItemEntity>[];
    final seenIds = <String>{};
    void addCandidate(VideoItemEntity? v) {
      if (v == null || v.hasOwnThumbnail) return;
      if (seenIds.add(v.id)) picks.add(v);
    }

    addCandidate(state.currentVideo);
    final shuffledFolders = List<VideoFolderEntity>.from(state.folders)
      ..shuffle();
    for (final folder in shuffledFolders) {
      if (picks.length >= maxItems) break;
      if (folder.videos.isNotEmpty) {
        addCandidate(folder.videos[Random().nextInt(folder.videos.length)]);
      }
    }
    if (picks.length < maxItems && state.videos.isNotEmpty) {
      final rng = Random();
      for (var tries = 0; tries < maxItems * 3 && picks.length < maxItems; tries++) {
        addCandidate(state.videos[rng.nextInt(state.videos.length)]);
      }
    }
    if (picks.isEmpty) return;

    final detailsById = await _systemDevice.extractMediaDetailsBatch(
      picks
          .map(
            (v) => MediaDetailsRequest(
              id: v.id,
              uri: v.filePath,
              mediaStoreUri: v.mediaStoreUri,
              isVideo: true,
            ),
          )
          .toList(growable: false),
    );
    if (isClosed) return;
    final updates = <String, VideoItemEntity>{};
    for (final video in picks) {
      final d = detailsById[video.id];
      String? thumbPath = d?.thumbPath;
      if ((thumbPath == null || thumbPath.isEmpty) && enablePlatformPlayer) {
        thumbPath = await _fallbackSaveVideoThumb(video.filePath);
      }
      final hasThumb = thumbPath != null && thumbPath.isNotEmpty;
      final durMs = d?.durationMs ?? 0;
      final hasNewDur = video.duration == Duration.zero && durMs > 0;
      final newRes =
          (d?.resolutionLabel != null && d!.resolutionLabel!.isNotEmpty)
          ? d.resolutionLabel
          : null;
      if (!hasThumb && !hasNewDur && newRes == null) continue;
      updates[video.id] = video.copyWith(
        thumbnailPath: hasThumb ? thumbPath : null,
        thumbnailChecked: hasThumb || video.thumbnailChecked,
        duration: hasNewDur ? Duration(milliseconds: durMs) : null,
        resolutionLabel: newRes,
      );
    }
    _applyEnrichedVideoMap(updates);
  }

  Future<void> _enrichVideosThumbnails(int generation) async {
    final snapshot = List<VideoItemEntity>.from(state.videos);
    if (snapshot.isEmpty) return;

    bool needsWork(VideoItemEntity video) {
      final needsThumb = !video.hasOwnThumbnail && !video.thumbnailChecked;
      final needsDur =
          !video.thumbnailChecked && video.duration == Duration.zero;
      return needsThumb || needsDur;
    }

    // Prioritize: currentVideo -> selectedFolder -> 1 representative video per folder
    // -> spread-out sample -> remaining videos.
    final pending = <VideoItemEntity>[];
    final addedIds = <String>{};
    void enqueue(VideoItemEntity? v) {
      if (v != null && needsWork(v) && addedIds.add(v.id)) {
        pending.add(v);
      }
    }

    enqueue(state.currentVideo);
    final selectedFolder = state.selectedFolder;
    if (selectedFolder != null) {
      for (final v in selectedFolder.videos) {
        enqueue(v);
      }
    }
    for (final folder in state.folders) {
      for (final v in folder.videos) {
        if (needsWork(v)) {
          enqueue(v);
          break;
        }
      }
    }
    if (snapshot.length > 12) {
      final step = max(1, snapshot.length ~/ 10);
      for (var idx = 0; idx < snapshot.length; idx += step) {
        enqueue(snapshot[idx]);
      }
    }
    for (final video in snapshot) {
      enqueue(video);
    }
    if (pending.isEmpty) return;

    var i = 0;
    while (i < pending.length) {
      if (isClosed || generation != _scanGeneration) return;

      // Avoid competing with active hardware video decode setup on USB 2.0.
      while (!isClosed &&
          generation == _scanGeneration &&
          state.isPreparingVideo) {
        await Future<void>.delayed(const Duration(milliseconds: 220));
      }
      if (isClosed || generation != _scanGeneration) return;

      // While a video plays, trickle one item at a time so metadata/thumbnail
      // I/O and UI rebuilds do not starve the decoder (stutter on slow USB/CPU).
      final playing = state.isPlaying;
      final end = min(i + (playing ? 1 : 4), pending.length);
      final batch = pending.sublist(i, end);
      i = end;
      final detailsById = await _systemDevice.extractMediaDetailsBatch(
        batch
            .map(
              (v) => MediaDetailsRequest(
                id: v.id,
                uri: v.filePath,
                mediaStoreUri: v.mediaStoreUri,
                isVideo: true,
              ),
            )
            .toList(growable: false),
      );
      if (isClosed || generation != _scanGeneration) return;

      final updates = <String, VideoItemEntity>{};
      for (final video in batch) {
        final details = detailsById[video.id];
        String? thumbPath = details?.thumbPath;

        if ((thumbPath == null || thumbPath.isEmpty) &&
            !video.hasOwnThumbnail &&
            enablePlatformPlayer) {
          thumbPath = await _fallbackSaveVideoThumb(video.filePath);
        }

        final hasThumb = thumbPath != null && thumbPath.isNotEmpty;
        final durMs = details?.durationMs ?? 0;
        final hasNewDur = video.duration == Duration.zero && durMs > 0;
        final newRes =
            (details?.resolutionLabel != null &&
                details!.resolutionLabel!.isNotEmpty)
            ? details.resolutionLabel
            : null;

        if (!hasThumb && !hasNewDur && newRes == null) {
          continue;
        }

        updates[video.id] = video.copyWith(
          thumbnailPath: hasThumb ? thumbPath : null,
          thumbnailChecked: hasThumb || (details?.artworkChecked ?? false),
          duration: hasNewDur ? Duration(milliseconds: durMs) : null,
          resolutionLabel: newRes,
        );
      }

      if (isClosed || generation != _scanGeneration) return;
      if (updates.isNotEmpty) _applyEnrichedVideoMap(updates);

      if (i < pending.length) {
        await Future<void>.delayed(
          Duration(milliseconds: playing ? 1500 : 12),
        );
      }
    }
  }

  Future<String?> _fallbackSaveVideoThumb(String videoPath) async {
    try {
      final baseRoot =
          await _systemDevice.getPersistentDir() ?? Directory.systemTemp.path;
      final dir = Directory(p.join(baseRoot, 'media_thumbs'));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final hash = videoPath.codeUnits
          .fold<int>(23, (acc, c) => (acc * 37 + c) & 0x7fffffff)
          .toRadixString(16);
      final dest = p.join(dir.path, '$hash.jpg');
      final destFile = File(dest);
      if (destFile.existsSync() && destFile.lengthSync() > 0) {
        return dest;
      }
      final plugin = _thumbnailPlugin ??= FcNativeVideoThumbnail();
      final ok = await plugin.saveThumbnailToFile(
        srcFile: videoPath,
        srcFileUri: videoPath.startsWith('content://'),
        destFile: dest,
        width: 480,
        height: 270,
        format: 'jpeg',
        quality: 82,
      );
      if (ok && destFile.existsSync() && destFile.lengthSync() > 0) {
        return dest;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _applyLoadedVideos(
    List<VideoItemEntity> videos, {
    bool restoreSavedState = false,
  }) async {
    final folders = _groupFolders(videos);

    VideoFolderEntity? restoredFolder;
    final savedFolderId = _storage.lastVideoFolderId;
    if (savedFolderId != null) {
      for (final f in folders) {
        if (f.id == savedFolderId) {
          restoredFolder = f;
          break;
        }
      }
    }

    VideoItemEntity? targetVideo = state.currentVideo;
    var matchedDelayedUsbVideo = false;
    if (videos.isEmpty) {
      if (restoreSavedState && _storage.lastVideoId != null) {
        _pendingSavedVideoId = _storage.lastVideoId;
        _pendingSavedPosition = Duration(
          seconds: _storage.lastVideoPositionSec,
        );
      }
      targetVideo = null;
      if (state.isPlaying) {
        await _controller?.pause();
      }
    } else if (restoreSavedState) {
      final savedId = _storage.lastVideoId;
      final matchIdx = savedId == null
          ? -1
          : videos.indexWhere((v) => v.id == savedId);
      if (matchIdx >= 0) {
        targetVideo = videos[matchIdx];
        _pendingSavedVideoId = null;
      } else {
        if (savedId != null && savedId.isNotEmpty) {
          _pendingSavedVideoId = savedId;
          _pendingSavedPosition = Duration(
            seconds: _storage.lastVideoPositionSec,
          );
        }
        targetVideo = videos.first;
      }
    } else if (_pendingSavedVideoId != null &&
        videos.any((v) => v.id == _pendingSavedVideoId)) {
      targetVideo = videos.firstWhere((v) => v.id == _pendingSavedVideoId);
      _pendingSavedVideoId = null;
      matchedDelayedUsbVideo = true;
    } else if (targetVideo != null) {
      targetVideo = videos.firstWhere(
        (v) => v.id == targetVideo!.id,
        orElse: () => videos.first,
      );
    } else {
      targetVideo = videos.first;
    }

    final restoredPos = restoreSavedState
        ? (_pendingSavedVideoId == null
              ? Duration(seconds: _storage.lastVideoPositionSec)
              : Duration.zero)
        : (matchedDelayedUsbVideo
              ? _pendingSavedPosition
              : (targetVideo == null ? Duration.zero : state.position));

    emit(
      state.copyWith(
        isLoading: false,
        videos: videos,
        folders: folders,
        queue: restoredFolder?.videos ?? videos,
        selectedFolder: restoredFolder,
        clearSelectedFolder: restoredFolder == null,
        currentVideo: targetVideo,
        clearCurrentVideo: targetVideo == null,
        isPlaying: targetVideo == null ? false : state.isPlaying,
        position: restoredPos,
      ),
    );

    if (matchedDelayedUsbVideo && targetVideo != null) {
      onDelayedUsbVideoRestored?.call();
    }
    unawaited(_enrichPriorityVideos([targetVideo]));
  }

  List<VideoFolderEntity> _groupFolders(List<VideoItemEntity> videos) {
    final grouped = <String, List<VideoItemEntity>>{};
    final names = <String, String>{};
    final paths = <String, String>{};
    for (final v in videos) {
      final key = '${v.isFromUsb ? "usb" : "local"}::${v.folderPath}';
      grouped.putIfAbsent(key, () => []).add(v);
      names[key] = v.folderName;
      paths[key] = v.folderPath;
    }
    return grouped.entries.map((e) {
      final items = e.value;
      final fromUsb = items.any((v) => v.isFromUsb);
      return VideoFolderEntity(
        id: e.key,
        name: names[e.key] ?? 'Videos',
        path: paths[e.key] ?? e.key,
        videos: items,
        isFromUsb: fromUsb,
        storageLabel: items.first.storageLabel,
      );
    }).toList();
  }

  Future<void> importVideoFiles() async {
    final gen = ++_scanGeneration;
    emit(state.copyWith(isLoading: true));
    final videos = await _useCase.pickFiles();
    if (isClosed || gen != _scanGeneration) return;
    await _applyLoadedVideos(videos);
    unawaited(_enrichVideosThumbnails(gen));
  }

  Future<void> importVideoFolder() async {
    final gen = ++_scanGeneration;
    emit(state.copyWith(isLoading: true));
    final videos = await _useCase.pickFolder();
    if (isClosed || gen != _scanGeneration) return;
    await _applyLoadedVideos(videos);
    unawaited(_enrichVideosThumbnails(gen));
  }

  Future<void> selectFolder(VideoFolderEntity folder) async {
    emit(state.copyWith(selectedFolder: folder));
    await _storage.setLastVideoFolderId(folder.id);
    unawaited(_enrichPriorityVideos(folder.videos.take(8).toList()));
  }

  Future<void> openAndPlayVideo(
    VideoItemEntity video, {
    List<VideoItemEntity>? queue,
  }) async {
    // Start decoding first; these prefs writes must not delay playback.
    unawaited(_storage.setLastPlaybackType('video'));
    unawaited(_storage.setResumePlaybackOnStartup(true));
    final nextQueue =
        queue ?? (state.queue.isNotEmpty ? state.queue : state.videos);
    emit(
      state.copyWith(
        currentVideo: video,
        queue: nextQueue,
        position: Duration.zero,
        duration: video.duration,
      ),
    );
    _pendingSavedVideoId = null;
    unawaited(_storage.setLastVideoId(video.id));
    unawaited(_storage.setLastVideoPositionSec(0));

    await _prepareController(video, autoPlay: true);
    // Metadata/thumbnail extraction only after playback started, so it does not
    // compete with decoder start-up for USB/disk I/O.
    unawaited(_enrichPriorityVideos([video]));
  }

  Future<void> resumeLastPlayback() async {
    final video = state.currentVideo;
    if (video == null) return;
    if (_controller?.value.isPlaying == true) return;
    unawaited(_storage.setLastPlaybackType('video'));
    unawaited(_storage.setResumePlaybackOnStartup(true));
    await _prepareController(
      video,
      autoPlay: true,
      initialSeek: state.position,
    );
  }

  Future<void> _prepareController(
    VideoItemEntity video, {
    required bool autoPlay,
    Duration initialSeek = Duration.zero,
  }) async {
    if (!enablePlatformPlayer) {
      emit(state.copyWith(isPlaying: autoPlay));
      return;
    }

    final previous = _controller;
    _controller = null;
    _completedController = null;
    previous?.removeListener(_onControllerTick);
    emit(
      state.copyWith(
        clearController: true,
        isControllerInitialized: false,
        isPreparingVideo: true,
        isUsingPlatformView: false,
        isPlaying: false,
      ),
    );
    await previous?.dispose();

    final isContentUri = video.filePath.startsWith('content://');
    final fallbackUri = video.mediaStoreUri;
    final hasFile = !isContentUri && File(video.filePath).existsSync();
    if (!isContentUri &&
        !hasFile &&
        (fallbackUri == null || !fallbackUri.startsWith('content://'))) {
      emit(
        state.copyWith(
          isControllerInitialized: false,
          isPreparingVideo: false,
          isPlaying: false,
          errorMessage: 'Video file unavailable: ${video.title}',
        ),
      );
      return;
    }

    if (!_audioSessionConfigured) {
      _audioSessionConfigured = true;
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
      } catch (_) {}
    }

    final bgOptions = VideoPlayerOptions(allowBackgroundPlayback: true);

    Future<VideoPlayerController> createAndInit(
      bool useContentUri,
      String src,
      VideoViewType viewType,
    ) async {
      final c = useContentUri
          ? VideoPlayerController.contentUri(
              Uri.parse(src),
              viewType: viewType,
              videoPlayerOptions: bgOptions,
            )
          : VideoPlayerController.file(
              File(src),
              viewType: viewType,
              videoPlayerOptions: bgOptions,
            );
      await c.initialize();
      return c;
    }

    Future<VideoPlayerController> openBestController(
      VideoViewType viewType,
    ) async {
      if (isContentUri) {
        return createAndInit(true, video.filePath, viewType);
      }
      try {
        return await createAndInit(false, video.filePath, viewType);
      } catch (_) {
        if (fallbackUri != null && fallbackUri.startsWith('content://')) {
          return createAndInit(true, fallbackUri, viewType);
        }
        rethrow;
      }
    }

    try {
      // TextureView renders reliably inside Flutter ClipRRect/AnimatedSwitcher/overlays.
      // Automatically fall back to PlatformView (SurfaceView) if a 4K/HEVC stream rejects TextureView.
      VideoPlayerController controller;
      var usedPlatformView = false;
      try {
        controller = await openBestController(VideoViewType.textureView);
      } catch (_) {
        if (Platform.isAndroid) {
          usedPlatformView = true;
          controller = await openBestController(VideoViewType.platformView);
        } else {
          rethrow;
        }
      }
      _controller = controller;
      if (isClosed) {
        await controller.dispose();
        return;
      }

      await controller.setVolume(1.0);
      if (initialSeek > Duration.zero &&
          initialSeek < controller.value.duration) {
        await controller.seekTo(initialSeek);
      }

      final height = controller.value.size.height.round();
      final resLabel = height >= 2160
          ? '4K'
          : (height >= 1080
                ? '1080p'
                : (height >= 720
                      ? '720p'
                      : (height > 0 ? '${height}p' : 'HD')));
      final realDuration = controller.value.duration;

      final enriched = video.copyWith(
        duration: realDuration,
        resolutionLabel: resLabel,
      );

      controller.addListener(_onControllerTick);

      // Expose initialized controller first so the Flutter Texture/Surface mounts immediately.
      emit(
        state.copyWith(
          controller: controller,
          isControllerInitialized: true,
          isPreparingVideo: false,
          isUsingPlatformView: usedPlatformView,
          isPlaying: autoPlay,
          duration: realDuration,
          position: controller.value.position,
          currentVideo: enriched,
        ),
      );

      if (autoPlay) {
        await controller.play();
        if (!isClosed) {
          emit(state.copyWith(isPlaying: controller.value.isPlaying));
          _syncNativePlaybackNotification(
            playingOverride: controller.value.isPlaying,
          );
        }
      }
      // Catalog regroup/persist is not needed to start playback; do it afterwards.
      _applyEnrichedVideoMap({enriched.id: enriched});
    } catch (_) {
      emit(
        state.copyWith(
          isControllerInitialized: false,
          isPreparingVideo: false,
          isUsingPlatformView: false,
          isPlaying: false,
          errorMessage: 'Unable to decode video: ${video.title}',
        ),
      );
    }
  }

  void _onControllerTick() {
    final c = _controller;
    if (c == null || isClosed || !c.value.isInitialized) return;
    if (c.value.hasError) {
      emit(
        state.copyWith(
          isPlaying: false,
          errorMessage: c.value.errorDescription ?? 'Video playback error',
        ),
      );
      return;
    }
    final pos = c.value.position;
    final dur = c.value.duration;
    final playing = c.value.isPlaying;

    if (c.value.isCompleted) {
      if (_completedController != c) {
        _completedController = c;
        unawaited(_handleVideoCompleted());
      }
      return;
    }
    _completedController = null;

    if ((pos.inSeconds - _lastPersistedSec).abs() >= 2) {
      _lastPersistedSec = pos.inSeconds;
      _storage.setLastVideoPositionSec(pos.inSeconds);
    }

    final statusChanged = playing != state.isPlaying || dur != state.duration;
    final posDeltaMs = (pos.inMilliseconds - state.position.inMilliseconds)
        .abs();
    if (statusChanged ||
        posDeltaMs >= 250 ||
        (pos == Duration.zero && state.position != Duration.zero)) {
      emit(state.copyWith(position: pos, duration: dur, isPlaying: playing));
    }
  }

  Future<void> togglePlayPause() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      if (state.currentVideo != null) {
        await _storage.setLastPlaybackType('video');
        await _storage.setResumePlaybackOnStartup(true);
        await _prepareController(
          state.currentVideo!,
          autoPlay: true,
          initialSeek: state.position,
        );
      }
      return;
    }

    if (c.value.isPlaying) {
      await c.pause();
      emit(state.copyWith(isPlaying: false));
      _syncNativePlaybackNotification(playingOverride: false);
      unawaited(_storage.setLastVideoPositionSec(c.value.position.inSeconds));
      unawaited(_storage.setResumePlaybackOnStartup(false));
    } else {
      unawaited(_storage.setLastPlaybackType('video'));
      unawaited(_storage.setResumePlaybackOnStartup(true));
      await c.play();
      emit(state.copyWith(isPlaying: true));
      _syncNativePlaybackNotification(playingOverride: true);
    }
  }

  /// Called when the car screen turns off (ACC standby): pauses hardware video
  /// decode cleanly while keeping `resumePlaybackOnStartup = true` so waking
  /// the car screen automatically reopens and resumes this exact video.
  Future<void> pauseForCarScreenOff() async {
    final c = _controller;
    final playing = (c != null && c.value.isInitialized && c.value.isPlaying) ||
        state.isPlaying;
    if (!playing) return;
    await _storage.setLastPlaybackType('video');
    await _storage.setResumePlaybackOnStartup(true);
    if (state.currentVideo != null) {
      await _storage.setLastVideoId(state.currentVideo!.id);
    }
    final posSec = (c != null && c.value.isInitialized)
        ? c.value.position.inSeconds
        : state.position.inSeconds;
    await _storage.setLastVideoPositionSec(posSec);
    if (c != null && c.value.isInitialized && c.value.isPlaying) {
      await c.pause();
    }
    emit(state.copyWith(isPlaying: false));
    _syncNativePlaybackNotification(playingOverride: false);
  }

  Future<void> pauseIfPlaying() async {
    final c = _controller;
    if (c != null && c.value.isInitialized && c.value.isPlaying) {
      await c.pause();
      await _storage.setLastVideoPositionSec(c.value.position.inSeconds);
      await _storage.setResumePlaybackOnStartup(false);
    }
    if (state.isPlaying) {
      emit(state.copyWith(isPlaying: false));
      _syncNativePlaybackNotification(playingOverride: false);
    }
  }

  /// Pauses local video and releases Android AudioSession focus for Bluetooth A2DP.
  Future<void> suspendForBluetooth() async {
    final c = _controller;
    if (c != null && c.value.isInitialized && c.value.isPlaying) {
      await c.pause();
      await _storage.setLastVideoPositionSec(c.value.position.inSeconds);
      await _storage.setResumePlaybackOnStartup(false);
    }
    if (state.isPlaying) {
      emit(state.copyWith(isPlaying: false));
    }
    if (enablePlatformPlayer && _audioSessionConfigured) {
      try {
        final session = await AudioSession.instance;
        await session.setActive(false);
      } catch (_) {}
    }
  }

  Future<void> playNext() async {
    final list = state.queue.isNotEmpty ? state.queue : state.videos;
    if (list.isEmpty) return;
    if (state.isShuffle && list.length > 1) {
      final candidates = list
          .where((video) => video.id != state.currentVideo?.id)
          .toList(growable: false);
      await openAndPlayVideo(
        candidates[Random().nextInt(candidates.length)],
        queue: list,
      );
      return;
    }
    final idx = list.indexWhere((v) => v.id == state.currentVideo?.id);
    final nextIdx = idx < 0 ? 0 : (idx + 1) % list.length;
    await openAndPlayVideo(list[nextIdx], queue: list);
  }

  Future<void> playPrevious() async {
    if (state.position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    final list = state.queue.isNotEmpty ? state.queue : state.videos;
    if (list.isEmpty) return;
    final idx = list.indexWhere((v) => v.id == state.currentVideo?.id);
    final prevIdx = idx <= 0 ? list.length - 1 : idx - 1;
    await openAndPlayVideo(list[prevIdx], queue: list);
  }

  Future<void> _handleVideoCompleted() async {
    final list = state.queue.isNotEmpty ? state.queue : state.videos;
    if (list.isEmpty || state.currentVideo == null) return;

    if (state.repeatMode == VideoRepeatMode.one) {
      final controller = _controller;
      if (controller == null || !controller.value.isInitialized) return;
      await controller.seekTo(Duration.zero);
      await controller.play();
      if (!isClosed) {
        emit(state.copyWith(position: Duration.zero, isPlaying: true));
      }
      return;
    }

    final index = list.indexWhere(
      (video) => video.id == state.currentVideo!.id,
    );
    final atEnd = index < 0 || index == list.length - 1;
    if (atEnd && state.repeatMode == VideoRepeatMode.off && !state.isShuffle) {
      emit(state.copyWith(isPlaying: false, position: state.effectiveDuration));
      await _storage.setResumePlaybackOnStartup(false);
      return;
    }

    await playNext();
  }

  Future<void> seek(Duration target) async {
    final maxDur = state.effectiveDuration;
    final clamped = maxDur > Duration.zero && target > maxDur
        ? maxDur
        : (target < Duration.zero ? Duration.zero : target);
    emit(state.copyWith(position: clamped));
    unawaited(_storage.setLastVideoPositionSec(clamped.inSeconds));
    await _controller?.seekTo(clamped);
  }

  Future<void> toggleMute() async {
    final snap = await _systemDevice.toggleSystemMute();
    if (!isClosed) {
      emit(state.copyWith(isMuted: snap.isMuted));
    }
  }

  @override
  Future<void> close() async {
    if (_persistTimer?.isActive ?? false) _flushCatalogSnapshot();
    await _systemVolumeSub?.cancel();
    _controller?.removeListener(_onControllerTick);
    await _controller?.dispose();
    return super.close();
  }
}
