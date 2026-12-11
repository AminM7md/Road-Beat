import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';

import '../../../../core/utils/local_storage_service.dart';
import '../../../../core/utils/system_device_service.dart';
import '../../../../core/widgets/media_source_badge.dart';
import '../../domin/entities/music_folder_entity.dart';
import '../../domin/entities/music_track_entity.dart';
import '../../domin/uescases/music_library_usecase.dart';
import 'music_state.dart';

class MusicCubit extends Cubit<MusicState> {
  final MusicLibraryUseCase _useCase;
  final LocalStorageService _storage;
  final SystemDeviceService _systemDevice;
  final bool enablePlatformPlayer;

  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<SystemVolumeSnapshot>? _systemVolumeSub;
  int _lastPersistedSecond = -1;
  int _lastEmittedPosMs = -1000;
  int _scanGeneration = 0;
  String? _pendingSavedTrackId;
  Duration _pendingSavedPosition = Duration.zero;
  final Map<String, MusicTrackEntity> _cachedCatalogById = {};
  bool _catalogHydrated = false;
  final Set<String> _inFlightPriorityTrackIds = <String>{};
  VoidCallback? onDelayedUsbTrackRestored;

  MusicCubit(
    this._useCase,
    this._storage, {
    SystemDeviceService? systemDevice,
    this.enablePlatformPlayer = true,
  }) : _systemDevice =
           systemDevice ?? SystemDeviceService(enablePlatformChannel: false),
       super(
         MusicState(
           isShuffle: _storage.audioShuffle,
           repeatMode: AudioRepeatMode.fromStorage(_storage.audioRepeatMode),
           sourceBreadcrumb: _storage.audioBreadcrumb,
         ),
       ) {
    _systemVolumeSub = _systemDevice.volumeStream.listen((snap) {
      if (isClosed) return;
      emit(state.copyWith(volume: snap.volume, isMuted: snap.isMuted));
    });
  }

  void _ensureCatalogCacheLoaded() {
    if (_catalogHydrated) return;
    _catalogHydrated = true;
    for (final raw in _storage.cachedAudioCatalog) {
      final item = MusicTrackEntity.fromJson(raw);
      if (item.id.isNotEmpty) {
        _cachedCatalogById[item.id] = item;
      }
    }
  }

  List<MusicTrackEntity> _mergeWithPersistentCache(
    List<MusicTrackEntity> scanned,
  ) {
    _ensureCatalogCacheLoaded();
    if (scanned.isEmpty) return scanned;
    final merged = <MusicTrackEntity>[];
    for (final track in scanned) {
      final cached = _cachedCatalogById[track.id];
      if (cached == null) {
        _cachedCatalogById[track.id] = track;
        merged.add(track);
        continue;
      }

      String? artPath = track.artworkPath;
      if ((artPath == null || artPath.isEmpty) &&
          cached.artworkPath != null &&
          cached.artworkPath!.isNotEmpty &&
          File(cached.artworkPath!).existsSync()) {
        artPath = cached.artworkPath;
      }

      final preferCachedMeta = cached.artworkChecked && !track.artworkChecked;
      final updated = track.copyWith(
        title:
            ((track.title.isEmpty || preferCachedMeta) &&
                cached.title.isNotEmpty)
            ? cached.title
            : null,
        artist:
            ((track.artist == 'Unknown Artist' || preferCachedMeta) &&
                cached.artist != 'Unknown Artist' &&
                cached.artist.isNotEmpty)
            ? cached.artist
            : null,
        album:
            ((track.album == track.folderName || preferCachedMeta) &&
                cached.album.isNotEmpty)
            ? cached.album
            : null,
        duration: (track.duration == Duration.zero &&
                cached.duration > Duration.zero)
            ? cached.duration
            : null,
        year: track.year ?? cached.year,
        artworkPath: artPath,
        artworkChecked:
            track.artworkChecked ||
            (artPath != null && artPath.isNotEmpty) ||
            cached.artworkChecked,
      );
      _cachedCatalogById[updated.id] = updated;
      merged.add(updated);
    }
    return merged;
  }

  void _persistCatalogSnapshot(List<MusicTrackEntity> tracks) {
    for (final t in tracks) {
      _cachedCatalogById[t.id] = t;
    }
    if (_cachedCatalogById.isEmpty) return;
    final serialized = _cachedCatalogById.values
        .take(2500)
        .map((t) => t.toJson())
        .toList(growable: false);
    unawaited(_storage.setCachedAudioCatalog(serialized));
  }

  void _syncNativePlaybackNotification({bool? playingOverride}) {
    final track = state.currentTrack;
    final playing = playingOverride ?? state.isPlaying;
    unawaited(
      _systemDevice.updatePlaybackState(
        title: track?.title ?? 'Road Beat',
        subtitle: track != null ? '${track.artist} · ${track.album}' : null,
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
      emit(state.copyWith(volume: sysVol.volume, isMuted: sysVol.isMuted));
    }

    final rawTracks = await _useCase.loadLibrary();
    if (isClosed || gen != _scanGeneration) return;
    final tracks = _mergeWithPersistentCache(rawTracks);
    _persistCatalogSnapshot(tracks);
    await _applyLoadedLibrary(tracks, restorePlaybackState: true);
    unawaited(_enrichTracksArtwork(gen));
  }

  Future<void> refreshLibrary() async {
    final gen = ++_scanGeneration;
    if (state.tracks.isEmpty) {
      emit(state.copyWith(isLoading: true));
    }
    final rawTracks = await _useCase.loadLibrary();
    if (isClosed || gen != _scanGeneration) return;
    final tracks = _mergeWithPersistentCache(rawTracks);
    _persistCatalogSnapshot(tracks);
    await _applyLoadedLibrary(tracks);
    unawaited(_enrichTracksArtwork(gen));
  }

  void _applyEnrichedTrackMap(Map<String, MusicTrackEntity> updates) {
    if (isClosed || updates.isEmpty) return;
    final nextTracks = state.tracks
        .map((t) => updates[t.id] ?? t)
        .toList(growable: false);
    final nextFolders = _groupFolders(nextTracks);
    final nextQueue = state.queue
        .map((t) => updates[t.id] ?? t)
        .toList(growable: false);
    final nextCurrent = state.currentTrack == null
        ? null
        : (updates[state.currentTrack!.id] ?? state.currentTrack);
    MusicFolderEntity? nextSelectedFolder = state.selectedFolder;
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
        tracks: nextTracks,
        folders: nextFolders,
        queue: nextQueue,
        selectedFolder: nextSelectedFolder,
        currentTrack: nextCurrent,
        duration: state.duration > Duration.zero
            ? state.duration
            : (nextCurrent?.duration ?? Duration.zero),
      ),
    );
    _persistCatalogSnapshot(nextTracks);
  }

  MusicTrackEntity _mergeDetailsIntoTrack(
    MusicTrackEntity track,
    NativeMediaDetails details,
  ) {
    final newArtPath =
        (details.thumbPath != null && details.thumbPath!.isNotEmpty)
        ? details.thumbPath
        : null;
    final hasNewDur = track.duration == Duration.zero && details.durationMs > 0;
    final newTitle = (details.title != null && details.title!.isNotEmpty)
        ? details.title
        : null;
    final newArtist =
        (details.artist != null &&
            details.artist!.isNotEmpty &&
            (track.artist == 'Unknown Artist' || !track.artworkChecked))
        ? details.artist
        : null;
    final newAlbum = (details.album != null && details.album!.isNotEmpty)
        ? details.album
        : null;
    final newYear = track.year ?? details.year;

    return track.copyWith(
      artworkPath: newArtPath,
      artworkChecked:
          details.artworkChecked || (newArtPath != null && newArtPath.isNotEmpty),
      duration: hasNewDur ? Duration(milliseconds: details.durationMs) : null,
      title: newTitle,
      artist: newArtist,
      album: newAlbum,
      year: newYear,
    );
  }

  /// Fast-lane artwork extraction on the dedicated priority executor so Now Playing,
  /// Up Next, and newly opened folders display cover images immediately.
  Future<void> _enrichPriorityTracks(List<MusicTrackEntity?> candidates) async {
    final targets = <MusicTrackEntity>[];
    for (final t in candidates) {
      if (t == null) continue;
      if (t.hasOwnArtwork || t.artworkChecked) continue;
      if (_inFlightPriorityTrackIds.add(t.id)) {
        targets.add(t);
      }
    }
    if (targets.isEmpty) return;

    try {
      final results = await Future.wait(
        targets.map((track) async {
          final details = await _systemDevice.extractMediaDetails(
            uri: track.filePath,
            mediaStoreUri: track.mediaStoreUri,
            isVideo: false,
          );
          return (track, details);
        }),
      );
      if (isClosed) return;
      final updates = <String, MusicTrackEntity>{};
      for (final (track, details) in results) {
        if (details == null) continue;
        final current = state.tracks.firstWhere(
          (item) => item.id == track.id,
          orElse: () => track,
        );
        updates[track.id] = _mergeDetailsIntoTrack(current, details);
      }
      _applyEnrichedTrackMap(updates);
    } finally {
      for (final t in targets) {
        _inFlightPriorityTrackIds.remove(t.id);
      }
    }
  }

  /// Pre-warms a random/folder-representative slice of cover art during the Splash screen
  /// so the Home hero card and initial Folders view show real artwork on frame 1.
  Future<void> prewarmInitialArtwork({int maxItems = 10}) async {
    if (isClosed || state.tracks.isEmpty) return;
    if (state.tracks.where((t) => t.hasOwnArtwork).length >= 3) return;

    final picks = <MusicTrackEntity>[];
    final seenIds = <String>{};
    void addCandidate(MusicTrackEntity? t) {
      if (t == null || t.hasOwnArtwork || t.artworkChecked) return;
      if (seenIds.add(t.id)) picks.add(t);
    }

    addCandidate(state.currentTrack);
    addCandidate(state.nextTrack);
    final shuffledFolders = List<MusicFolderEntity>.from(state.folders)
      ..shuffle();
    for (final folder in shuffledFolders) {
      if (picks.length >= maxItems) break;
      if (folder.tracks.isNotEmpty) {
        addCandidate(folder.tracks[Random().nextInt(folder.tracks.length)]);
      }
    }
    if (picks.length < maxItems && state.tracks.isNotEmpty) {
      final rng = Random();
      for (var tries = 0; tries < maxItems * 3 && picks.length < maxItems; tries++) {
        addCandidate(state.tracks[rng.nextInt(state.tracks.length)]);
      }
    }
    if (picks.isEmpty) return;

    final detailsById = await _systemDevice.extractMediaDetailsBatch(
      picks
          .map(
            (t) => MediaDetailsRequest(
              id: t.id,
              uri: t.filePath,
              mediaStoreUri: t.mediaStoreUri,
              isVideo: false,
            ),
          )
          .toList(growable: false),
    );
    if (isClosed || detailsById.isEmpty) return;
    final updates = <String, MusicTrackEntity>{};
    for (final t in picks) {
      final d = detailsById[t.id];
      if (d != null) {
        updates[t.id] = _mergeDetailsIntoTrack(t, d);
      }
    }
    _applyEnrichedTrackMap(updates);
  }

  Future<void> _enrichTracksArtwork(int generation) async {
    final snapshot = List<MusicTrackEntity>.from(state.tracks);
    if (snapshot.isEmpty) return;

    bool needsWork(MusicTrackEntity track) {
      final needsArt = !track.hasOwnArtwork && !track.artworkChecked;
      final needsMeta =
          !track.artworkChecked &&
          (track.duration == Duration.zero || track.artist == 'Unknown Artist');
      return needsArt || needsMeta;
    }

    // Prioritize: currentTrack + nextTrack -> selectedFolder -> 1 representative track per folder
    // -> spread-out random sample -> remaining tracks. On 1,000+ track USB drives this lights up
    // every folder card and the Home random showcase within 1-2 seconds.
    final pending = <MusicTrackEntity>[];
    final addedIds = <String>{};
    void enqueue(MusicTrackEntity? t) {
      if (t != null && needsWork(t) && addedIds.add(t.id)) {
        pending.add(t);
      }
    }

    enqueue(state.currentTrack);
    enqueue(state.nextTrack);
    final selectedFolder = state.selectedFolder;
    if (selectedFolder != null) {
      for (final t in selectedFolder.tracks) {
        enqueue(t);
      }
    }
    for (final folder in state.folders) {
      for (final t in folder.tracks) {
        if (needsWork(t)) {
          enqueue(t);
          break;
        }
      }
    }
    if (snapshot.length > 16) {
      final step = max(1, snapshot.length ~/ 12);
      for (var idx = 0; idx < snapshot.length; idx += step) {
        enqueue(snapshot[idx]);
      }
    }
    for (final track in snapshot) {
      enqueue(track);
    }
    if (pending.isEmpty) return;

    const batchSize = 8;
    for (var i = 0; i < pending.length; i += batchSize) {
      if (isClosed || generation != _scanGeneration) return;
      final end = min(i + batchSize, pending.length);
      final batch = pending.sublist(i, end);

      final detailsById = await _systemDevice.extractMediaDetailsBatch(
        batch
            .map(
              (t) => MediaDetailsRequest(
                id: t.id,
                uri: t.filePath,
                mediaStoreUri: t.mediaStoreUri,
                isVideo: false,
              ),
            )
            .toList(growable: false),
      );
      if (isClosed || generation != _scanGeneration || detailsById.isEmpty) {
        continue;
      }

      final updates = <String, MusicTrackEntity>{};
      for (final track in batch) {
        final details = detailsById[track.id];
        if (details == null) continue;
        updates[track.id] = _mergeDetailsIntoTrack(track, details);
      }
      if (updates.isEmpty) continue;
      _applyEnrichedTrackMap(updates);

      // Yield briefly so USB 2.0 audio playback and UI frames stay 60fps smooth.
      if (i + batchSize < pending.length) {
        await Future<void>.delayed(
          Duration(milliseconds: state.isPlaying ? 24 : 6),
        );
      }
    }
  }

  Future<void> _ensurePlayerInitialized() async {
    if (!enablePlatformPlayer || _player != null) return;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}

    try {
      final player = AudioPlayer();
      _player = player;
      // Keep player gain at unity so output matches the device system volume directly.
      await player.setVolume(1.0);

      _positionSub = player.positionStream.listen((pos) {
        if (isClosed) return;
        final posMs = pos.inMilliseconds;
        if (posMs == 0 || (posMs - _lastEmittedPosMs).abs() >= 220) {
          _lastEmittedPosMs = posMs;
          emit(state.copyWith(position: pos));
        }
        if ((pos.inSeconds - _lastPersistedSecond).abs() >= 2) {
          _lastPersistedSecond = pos.inSeconds;
          _storage.setLastAudioPositionSec(pos.inSeconds);
        }
      });

      _durationSub = player.durationStream.listen((dur) {
        if (isClosed || dur == null || dur <= Duration.zero) return;
        final updatedTrack = state.currentTrack?.copyWith(duration: dur);
        final updatedTracks = state.tracks
            .map((t) => t.id == updatedTrack?.id ? updatedTrack! : t)
            .toList();
        emit(
          state.copyWith(
            duration: dur,
            currentTrack: updatedTrack,
            tracks: updatedTracks,
            folders: _groupFolders(updatedTracks),
          ),
        );
      });

      _playerStateSub = player.playerStateStream.listen((ps) {
        if (isClosed) return;
        if (ps.processingState == ProcessingState.completed) {
          _handleTrackCompleted();
        } else {
          final changed = ps.playing != state.isPlaying;
          emit(state.copyWith(isPlaying: ps.playing));
          if (changed) {
            _syncNativePlaybackNotification(playingOverride: ps.playing);
          }
        }
      });
    } catch (_) {
      _player = null;
    }
  }

  Future<void> _setPlayerSource(
    AudioPlayer player,
    String pathOrUri, {
    String? fallbackContentUri,
  }) async {
    if (pathOrUri.startsWith('content://')) {
      await player.setAudioSource(AudioSource.uri(Uri.parse(pathOrUri)));
    } else {
      try {
        await player.setFilePath(pathOrUri);
      } catch (e) {
        if (fallbackContentUri != null &&
            fallbackContentUri.startsWith('content://')) {
          await player.setAudioSource(
            AudioSource.uri(Uri.parse(fallbackContentUri)),
          );
        } else {
          rethrow;
        }
      }
    }
  }

  Future<void> _applyLoadedLibrary(
    List<MusicTrackEntity> tracks, {
    bool restorePlaybackState = false,
    bool autoPlayFirstIfNone = false,
  }) async {
    final folders = _groupFolders(tracks);

    MusicFolderEntity? restoredFolder;
    final savedFolderId = _storage.lastMusicFolderId;
    if (savedFolderId != null) {
      for (final f in folders) {
        if (f.id == savedFolderId) {
          restoredFolder = f;
          break;
        }
      }
    }

    MusicTrackEntity? targetTrack = state.currentTrack;
    var matchedDelayedUsbTrack = false;
    if (tracks.isEmpty) {
      if (restorePlaybackState && _storage.lastTrackId != null) {
        _pendingSavedTrackId = _storage.lastTrackId;
        _pendingSavedPosition = Duration(
          seconds: _storage.lastAudioPositionSec,
        );
      }
      targetTrack = null;
      if (state.isPlaying) {
        await _player?.pause();
      }
    } else if (restorePlaybackState) {
      final savedId = _storage.lastTrackId;
      final matchIdx = savedId == null
          ? -1
          : tracks.indexWhere((t) => t.id == savedId);
      if (matchIdx >= 0) {
        targetTrack = tracks[matchIdx];
        _pendingSavedTrackId = null;
      } else {
        if (savedId != null && savedId.isNotEmpty) {
          _pendingSavedTrackId = savedId;
          _pendingSavedPosition = Duration(
            seconds: _storage.lastAudioPositionSec,
          );
        }
        targetTrack = tracks.first;
      }
    } else if (_pendingSavedTrackId != null &&
        tracks.any((t) => t.id == _pendingSavedTrackId)) {
      targetTrack = tracks.firstWhere((t) => t.id == _pendingSavedTrackId);
      _pendingSavedTrackId = null;
      matchedDelayedUsbTrack = true;
    } else if (targetTrack != null) {
      targetTrack = tracks.firstWhere(
        (t) => t.id == targetTrack!.id,
        orElse: () => tracks.first,
      );
    } else {
      targetTrack = tracks.first;
    }

    final restoredPos = restorePlaybackState
        ? (_pendingSavedTrackId == null
              ? Duration(seconds: _storage.lastAudioPositionSec)
              : Duration.zero)
        : (matchedDelayedUsbTrack
              ? _pendingSavedPosition
              : (targetTrack == null ? Duration.zero : state.position));

    emit(
      state.copyWith(
        isLoading: false,
        tracks: tracks,
        folders: folders,
        queue: restoredFolder?.tracks ?? tracks,
        selectedFolder: restoredFolder,
        clearSelectedFolder: restoredFolder == null,
        currentTrack: targetTrack,
        clearCurrentTrack: targetTrack == null,
        isPlaying: targetTrack == null ? false : state.isPlaying,
        position: restoredPos,
        duration: targetTrack?.duration ?? Duration.zero,
      ),
    );
    unawaited(_enrichPriorityTracks([targetTrack, state.nextTrack]));

    if (targetTrack != null &&
        (restorePlaybackState || matchedDelayedUsbTrack)) {
      if (matchedDelayedUsbTrack) {
        onDelayedUsbTrackRestored?.call();
      }
    } else if (targetTrack != null && autoPlayFirstIfNone) {
      await playTrack(targetTrack, queue: tracks);
    }
  }

  List<MusicFolderEntity> _groupFolders(List<MusicTrackEntity> tracks) {
    final grouped = <String, List<MusicTrackEntity>>{};
    final names = <String, String>{};
    final paths = <String, String>{};
    for (final track in tracks) {
      final key = '${track.isFromUsb ? "usb" : "local"}::${track.folderPath}';
      grouped.putIfAbsent(key, () => []).add(track);
      names[key] = track.folderName;
      paths[key] = track.folderPath;
    }
    return grouped.entries.map((e) {
      final items = e.value;
      final fromUsb = items.any((t) => t.isFromUsb);
      return MusicFolderEntity(
        id: e.key,
        name: names[e.key] ?? 'Audio',
        path: paths[e.key] ?? e.key,
        tracks: items,
        isFromUsb: fromUsb,
        storageLabel: items.first.storageLabel,
      );
    }).toList();
  }

  void setSourceFilter(MediaSourceFilter filter) {
    if (state.sourceFilter == filter) return;
    emit(state.copyWith(sourceFilter: filter));
  }

  void setLibraryMode(MusicLibraryMode mode) {
    if (state.libraryMode == mode) return;
    emit(state.copyWith(libraryMode: mode));
  }

  Future<void> importAudioFiles() async {
    final gen = ++_scanGeneration;
    final hadTracks = state.tracks.isNotEmpty;
    emit(state.copyWith(isLoading: true));
    final tracks = await _useCase.pickFiles();
    if (isClosed || gen != _scanGeneration) return;
    await _applyLoadedLibrary(tracks, autoPlayFirstIfNone: !hadTracks);
    unawaited(_enrichTracksArtwork(gen));
  }

  Future<void> importAudioFolder() async {
    final gen = ++_scanGeneration;
    final hadTracks = state.tracks.isNotEmpty;
    emit(state.copyWith(isLoading: true));
    final tracks = await _useCase.pickFolder();
    if (isClosed || gen != _scanGeneration) return;
    await _applyLoadedLibrary(tracks, autoPlayFirstIfNone: !hadTracks);
    unawaited(_enrichTracksArtwork(gen));
  }

  Future<void> selectFolder(MusicFolderEntity folder) async {
    emit(state.copyWith(selectedFolder: folder));
    await _storage.setLastMusicFolderId(folder.id);
    unawaited(_enrichPriorityTracks(folder.tracks.take(12).toList()));
  }

  Future<void> playTrack(
    MusicTrackEntity track, {
    List<MusicTrackEntity>? queue,
    String? breadcrumb,
  }) async {
    await _storage.setLastPlaybackType('audio');
    await _storage.setResumePlaybackOnStartup(true);
    final nextQueue =
        queue ?? (state.queue.isNotEmpty ? state.queue : state.tracks);
    final nextBreadcrumb =
        breadcrumb ?? '${track.storageLabel}  /  ${track.folderName}';

    emit(
      state.copyWith(
        currentTrack: track,
        queue: nextQueue,
        position: Duration.zero,
        duration: track.duration,
        isPlaying: true,
        sourceBreadcrumb: nextBreadcrumb,
      ),
    );
    unawaited(_enrichPriorityTracks([track, state.nextTrack]));

    _pendingSavedTrackId = null;
    await _storage.setLastTrackId(track.id);
    await _storage.setLastAudioPositionSec(0);
    await _storage.setAudioBreadcrumb(nextBreadcrumb);
    _syncNativePlaybackNotification(playingOverride: true);

    await _ensurePlayerInitialized();
    if (_player != null) {
      try {
        await _setPlayerSource(
          _player!,
          track.filePath,
          fallbackContentUri: track.mediaStoreUri,
        );
        await _player!.setVolume(1.0);
        unawaited(_player!.play());
      } catch (e) {
        emit(
          state.copyWith(
            isPlaying: false,
            errorMessage: 'Unable to play audio file: ${track.title}',
          ),
        );
        await _storage.setResumePlaybackOnStartup(false);
      }
    }
  }

  Future<void> resumeLastPlayback() async {
    final track = state.currentTrack;
    if (track == null) return;
    await _ensurePlayerInitialized();
    final player = _player;
    if (player == null) {
      if (!enablePlatformPlayer && !state.isPlaying) {
        emit(state.copyWith(isPlaying: true));
        _syncNativePlaybackNotification(playingOverride: true);
        await _storage.setLastPlaybackType('audio');
        await _storage.setResumePlaybackOnStartup(true);
      }
      return;
    }

    try {
      // Lifecycle resume can fire while the existing audio service is still
      // playing. Do not move that live player back to its saved startup offset.
      if (player.playing) return;
      if (player.audioSource == null) {
        await _setPlayerSource(
          player,
          track.filePath,
          fallbackContentUri: track.mediaStoreUri,
        );
      }
      if (state.position > Duration.zero) {
        await player.seek(state.position);
      }
      unawaited(player.play());
      emit(state.copyWith(isPlaying: true));
      _syncNativePlaybackNotification(playingOverride: true);
      await _storage.setLastPlaybackType('audio');
      await _storage.setResumePlaybackOnStartup(true);
    } catch (_) {
      await _storage.setResumePlaybackOnStartup(false);
    }
  }

  Future<void> togglePlayPause() async {
    if (state.currentTrack == null) {
      if (state.tracks.isNotEmpty) {
        await playTrack(state.tracks.first, queue: state.tracks);
      }
      return;
    }

    await _ensurePlayerInitialized();
    final player = _player;
    if (player == null) {
      emit(state.copyWith(isPlaying: !state.isPlaying));
      return;
    }

    if (state.isPlaying) {
      await player.pause();
      await _storage.setLastAudioPositionSec(state.position.inSeconds);
      emit(state.copyWith(isPlaying: false));
      _syncNativePlaybackNotification(playingOverride: false);
      await _storage.setResumePlaybackOnStartup(false);
    } else {
      if (player.audioSource == null) {
        try {
          await _setPlayerSource(
            player,
            state.currentTrack!.filePath,
            fallbackContentUri: state.currentTrack!.mediaStoreUri,
          );
          if (state.position > Duration.zero) {
            await player.seek(state.position);
          }
        } catch (_) {}
      }
      unawaited(player.play());
      emit(state.copyWith(isPlaying: true));
      _syncNativePlaybackNotification(playingOverride: true);
      await _storage.setLastPlaybackType('audio');
      await _storage.setResumePlaybackOnStartup(true);
    }
  }

  /// Called when the car screen turns off (ACC standby): pauses audio cleanly
  /// while keeping `resumePlaybackOnStartup = true` so waking the car screen
  /// automatically resumes this exact track and position.
  Future<void> pauseForCarScreenOff() async {
    if (!state.isPlaying) return;
    await _storage.setLastPlaybackType('audio');
    await _storage.setResumePlaybackOnStartup(true);
    if (state.currentTrack != null) {
      await _storage.setLastTrackId(state.currentTrack!.id);
    }
    await _storage.setLastAudioPositionSec(state.position.inSeconds);
    await _player?.pause();
    emit(state.copyWith(isPlaying: false));
    _syncNativePlaybackNotification(playingOverride: false);
  }

  Future<void> pauseIfPlaying() async {
    if (!state.isPlaying) return;
    await _player?.pause();
    await _storage.setLastAudioPositionSec(state.position.inSeconds);
    emit(state.copyWith(isPlaying: false));
    _syncNativePlaybackNotification(playingOverride: false);
    await _storage.setResumePlaybackOnStartup(false);
  }

  /// Fully releases local ExoPlayer AudioTrack and Android AudioSession focus
  /// so car Bluetooth A2DP Sink / FYT MCU BTAV never loses audio focus after 2s.
  Future<void> suspendForBluetooth() async {
    if (state.isPlaying) {
      await _storage.setLastAudioPositionSec(state.position.inSeconds);
      emit(state.copyWith(isPlaying: false));
      await _storage.setResumePlaybackOnStartup(false);
    }
    final existing = _player;
    _player = null;
    await _positionSub?.cancel();
    await _durationSub?.cancel();
    await _playerStateSub?.cancel();
    _positionSub = null;
    _durationSub = null;
    _playerStateSub = null;
    if (existing != null) {
      try {
        await existing.stop();
      } catch (_) {}
      try {
        await existing.dispose();
      } catch (_) {}
    }
    if (enablePlatformPlayer) {
      try {
        final session = await AudioSession.instance;
        await session.setActive(false);
      } catch (_) {}
    }
  }

  Future<void> playNext() async {
    final activeList = state.queue.isNotEmpty ? state.queue : state.tracks;
    if (activeList.isEmpty) return;

    if (state.isShuffle && activeList.length > 1) {
      final candidates = activeList
          .where((t) => t.id != state.currentTrack?.id)
          .toList();
      final chosen = candidates[Random().nextInt(candidates.length)];
      await playTrack(
        chosen,
        queue: activeList,
        breadcrumb: state.sourceBreadcrumb,
      );
      return;
    }

    final next = state.nextTrack ?? activeList.first;
    await playTrack(
      next,
      queue: activeList,
      breadcrumb: state.sourceBreadcrumb,
    );
  }

  Future<void> playPrevious() async {
    if (state.position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    final activeList = state.queue.isNotEmpty ? state.queue : state.tracks;
    if (activeList.isEmpty || state.currentTrack == null) return;
    final idx = activeList.indexWhere((t) => t.id == state.currentTrack!.id);
    final prevIdx = idx <= 0 ? activeList.length - 1 : idx - 1;
    await playTrack(
      activeList[prevIdx],
      queue: activeList,
      breadcrumb: state.sourceBreadcrumb,
    );
  }

  Future<void> _handleTrackCompleted() async {
    if (state.repeatMode == AudioRepeatMode.one && state.currentTrack != null) {
      await seek(Duration.zero);
      unawaited(_player?.play());
      return;
    }
    final activeList = state.queue.isNotEmpty ? state.queue : state.tracks;
    if (activeList.isEmpty) return;

    final idx = activeList.indexWhere((t) => t.id == state.currentTrack?.id);
    final isLast = idx == activeList.length - 1;
    if (isLast && state.repeatMode == AudioRepeatMode.off && !state.isShuffle) {
      await _player?.pause();
      await _player?.seek(Duration.zero);
      emit(state.copyWith(isPlaying: false, position: Duration.zero));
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
    await _storage.setLastAudioPositionSec(clamped.inSeconds);
    try {
      await _player?.seek(clamped);
    } catch (_) {}
  }

  Future<void> setVolume(double value) async {
    final snap = await _systemDevice.setSystemVolume(value);
    if (!isClosed) {
      emit(state.copyWith(volume: snap.volume, isMuted: snap.isMuted));
    }
  }

  Future<void> stepVolume(double delta) async {
    final snap = await _systemDevice.stepSystemVolume(delta >= 0 ? 1 : -1);
    if (!isClosed) {
      emit(state.copyWith(volume: snap.volume, isMuted: snap.isMuted));
    }
  }

  Future<void> toggleMute() async {
    final snap = await _systemDevice.toggleSystemMute();
    if (!isClosed) {
      emit(state.copyWith(volume: snap.volume, isMuted: snap.isMuted));
    }
  }

  Future<void> toggleShuffle() async {
    final next = !state.isShuffle;
    emit(state.copyWith(isShuffle: next));
    await _storage.setAudioShuffle(next);
  }

  Future<void> cycleRepeatMode() async {
    final next = AudioRepeatMode
        .values[(state.repeatMode.index + 1) % AudioRepeatMode.values.length];
    emit(state.copyWith(repeatMode: next));
    await _storage.setAudioRepeatMode(next.name);
  }

  @override
  Future<void> close() async {
    await _positionSub?.cancel();
    await _durationSub?.cancel();
    await _playerStateSub?.cancel();
    await _systemVolumeSub?.cancel();
    await _player?.dispose();
    return super.close();
  }
}
