import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../constant/storage_keys.dart';

class LocalStorageService {
  final SharedPreferences? _prefs;
  final Map<String, Object> _memoryFallback = <String, Object>{};

  LocalStorageService([this._prefs]);

  String? _getString(String key) {
    try {
      return _prefs?.getString(key) ?? _memoryFallback[key] as String?;
    } catch (_) {
      return _memoryFallback[key] as String?;
    }
  }

  Future<bool> _setString(String key, String value) async {
    _memoryFallback[key] = value;
    try {
      return await _prefs?.setString(key, value) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> _remove(String key) async {
    _memoryFallback.remove(key);
    try {
      return await _prefs?.remove(key) ?? true;
    } catch (_) {
      return true;
    }
  }

  int? _getInt(String key) {
    try {
      return _prefs?.getInt(key) ?? _memoryFallback[key] as int?;
    } catch (_) {
      return _memoryFallback[key] as int?;
    }
  }

  Future<bool> _setInt(String key, int value) async {
    _memoryFallback[key] = value;
    try {
      return await _prefs?.setInt(key, value) ?? true;
    } catch (_) {
      return true;
    }
  }

  bool? _getBool(String key) {
    try {
      return _prefs?.getBool(key) ?? _memoryFallback[key] as bool?;
    } catch (_) {
      return _memoryFallback[key] as bool?;
    }
  }

  Future<bool> _setBool(String key, bool value) async {
    _memoryFallback[key] = value;
    try {
      return await _prefs?.setBool(key, value) ?? true;
    } catch (_) {
      return true;
    }
  }

  // Navigation / Shell state
  String get lastView => _getString(StorageKeys.lastView) ?? 'home';
  Future<bool> setLastView(String view) =>
      _setString(StorageKeys.lastView, view);

  // Music persistence
  String? get lastTrackId => _getString(StorageKeys.lastTrackId);
  String? get lastPlaybackType => _getString(StorageKeys.lastPlaybackType);
  Future<bool> setLastPlaybackType(String type) =>
      _setString(StorageKeys.lastPlaybackType, type);
  bool get resumePlaybackOnStartup =>
      _getBool(StorageKeys.resumePlaybackOnStartup) ?? false;
  Future<bool> setResumePlaybackOnStartup(bool resume) =>
      _setBool(StorageKeys.resumePlaybackOnStartup, resume);
  Future<bool> setLastTrackId(String? id) => id == null
      ? _remove(StorageKeys.lastTrackId)
      : _setString(StorageKeys.lastTrackId, id);

  String? get lastMusicFolderId => _getString(StorageKeys.lastMusicFolderId);
  Future<bool> setLastMusicFolderId(String? id) => id == null
      ? _remove(StorageKeys.lastMusicFolderId)
      : _setString(StorageKeys.lastMusicFolderId, id);

  int get lastAudioPositionSec =>
      _getInt(StorageKeys.lastAudioPositionSec) ?? 0;
  Future<bool> setLastAudioPositionSec(int sec) =>
      _setInt(StorageKeys.lastAudioPositionSec, sec);

  bool get audioShuffle => _getBool(StorageKeys.audioShuffle) ?? false;
  Future<bool> setAudioShuffle(bool shuffle) =>
      _setBool(StorageKeys.audioShuffle, shuffle);

  String get audioRepeatMode =>
      _getString(StorageKeys.audioRepeatMode) ?? 'off';
  Future<bool> setAudioRepeatMode(String mode) =>
      _setString(StorageKeys.audioRepeatMode, mode);

  String get audioBreadcrumb =>
      _getString(StorageKeys.audioSourceBreadcrumb) ?? 'USB  /  Music';
  Future<bool> setAudioBreadcrumb(String value) =>
      _setString(StorageKeys.audioSourceBreadcrumb, value);

  List<String> get savedAudioPaths {
    final raw = _getString(StorageKeys.customTracksJson);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded.whereType<String>().toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> setSavedAudioPaths(List<String> paths) => _setString(
    StorageKeys.customTracksJson,
    jsonEncode(paths.toSet().toList()),
  );

  // Video persistence
  String? get lastVideoId => _getString(StorageKeys.lastVideoId);
  Future<bool> setLastVideoId(String? id) => id == null
      ? _remove(StorageKeys.lastVideoId)
      : _setString(StorageKeys.lastVideoId, id);

  String? get lastVideoFolderId => _getString(StorageKeys.lastVideoFolderId);
  Future<bool> setLastVideoFolderId(String? id) => id == null
      ? _remove(StorageKeys.lastVideoFolderId)
      : _setString(StorageKeys.lastVideoFolderId, id);

  int get lastVideoPositionSec =>
      _getInt(StorageKeys.lastVideoPositionSec) ?? 0;
  Future<bool> setLastVideoPositionSec(int sec) =>
      _setInt(StorageKeys.lastVideoPositionSec, sec);

  bool get videoShuffle => _getBool(StorageKeys.videoShuffle) ?? false;
  Future<bool> setVideoShuffle(bool shuffle) =>
      _setBool(StorageKeys.videoShuffle, shuffle);

  String get videoRepeatMode =>
      _getString(StorageKeys.videoRepeatMode) ?? 'off';
  Future<bool> setVideoRepeatMode(String mode) =>
      _setString(StorageKeys.videoRepeatMode, mode);

  List<String> get savedVideoPaths {
    final raw = _getString(StorageKeys.customVideosJson);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded.whereType<String>().toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> setSavedVideoPaths(List<String> paths) => _setString(
    StorageKeys.customVideosJson,
    jsonEncode(paths.toSet().toList()),
  );

  // Persistent USB & On-Device catalog cache (instant startup + remembers USB metadata & thumbnails)
  List<Map<String, dynamic>> get cachedAudioCatalog {
    final raw = _getString(StorageKeys.cachedAudioCatalogJson);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<bool> setCachedAudioCatalog(List<Map<String, Object?>> entries) =>
      _setString(StorageKeys.cachedAudioCatalogJson, jsonEncode(entries));

  List<Map<String, dynamic>> get cachedVideoCatalog {
    final raw = _getString(StorageKeys.cachedVideoCatalogJson);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<bool> setCachedVideoCatalog(List<Map<String, Object?>> entries) =>
      _setString(StorageKeys.cachedVideoCatalogJson, jsonEncode(entries));
}
