import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class SystemVolumeSnapshot {
  final double volume;
  final bool isMuted;

  const SystemVolumeSnapshot({required this.volume, required this.isMuted});
}

enum MediaKeyCommand { next, previous, playPause, play, pause }

class UsbDeviceStatus {
  final bool isConnected;
  final List<String> usbNames;
  final List<String> usbPaths;
  final bool needsAccess;
  final bool forceRescan;

  const UsbDeviceStatus({
    this.isConnected = false,
    this.usbNames = const [],
    this.usbPaths = const [],
    this.needsAccess = false,
    this.forceRescan = false,
  });
}

class NativeMediaEntry {
  final String id;
  final String uri;
  final String? mediaStoreUri;
  final String? path;
  final String title;
  final String? artist;
  final String? album;
  final int? year;
  final String? resolutionLabel;
  final String? cachedThumbPath;
  final bool artworkChecked;
  final String folderName;
  final String folderPath;
  final String storageLabel;
  final int durationMs;
  final String extension;
  final bool fromUsb;

  const NativeMediaEntry({
    required this.id,
    required this.uri,
    this.mediaStoreUri,
    this.path,
    required this.title,
    this.artist,
    this.album,
    this.year,
    this.resolutionLabel,
    this.cachedThumbPath,
    this.artworkChecked = false,
    required this.folderName,
    required this.folderPath,
    this.storageLabel = 'On Device',
    this.durationMs = 0,
    this.extension = '',
    this.fromUsb = false,
  });

  bool get isContentUri => uri.startsWith('content://');
}

class MediaDetailsRequest {
  final String id;
  final String uri;
  final String? mediaStoreUri;
  final bool isVideo;

  const MediaDetailsRequest({
    required this.id,
    required this.uri,
    this.mediaStoreUri,
    required this.isVideo,
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'uri': uri,
    'mediaStoreUri': mediaStoreUri,
    'isVideo': isVideo,
  };
}

class NativeMediaDetails {
  final String? thumbPath;
  final Uint8List? imageBytes;
  final bool artworkChecked;
  final int durationMs;
  final String? title;
  final String? artist;
  final String? album;
  final int? year;
  final String? resolutionLabel;

  const NativeMediaDetails({
    this.thumbPath,
    this.imageBytes,
    this.artworkChecked = true,
    this.durationMs = 0,
    this.title,
    this.artist,
    this.album,
    this.year,
    this.resolutionLabel,
  });
}

class BluetoothPairedDevice {
  final String name;
  final String address;
  final bool isConnected;

  const BluetoothPairedDevice({
    required this.name,
    required this.address,
    this.isConnected = false,
  });
}

class BluetoothAudioSnapshot {
  final bool supported;
  final bool enabled;
  final bool hasPermission;
  final bool notificationAccess;
  final bool isConnected;
  final String? deviceName;
  final String? deviceAddress;
  final List<BluetoothPairedDevice> pairedDevices;
  final bool isPlaying;
  final String? title;
  final String? artist;
  final String? album;
  final String? artworkPath;
  final int positionMs;
  final int durationMs;
  final double playbackSpeed;
  final bool isShuffle;
  final String repeatMode;

  const BluetoothAudioSnapshot({
    this.supported = true,
    this.enabled = false,
    this.hasPermission = true,
    this.notificationAccess = true,
    this.isConnected = false,
    this.deviceName,
    this.deviceAddress,
    this.pairedDevices = const [],
    this.isPlaying = false,
    this.title,
    this.artist,
    this.album,
    this.artworkPath,
    this.positionMs = 0,
    this.durationMs = 0,
    this.playbackSpeed = 1.0,
    this.isShuffle = false,
    this.repeatMode = 'off',
  });
}

/// Bridges native Android USB attach/mount state, unified MediaStore & USB media
/// discovery, serialized media permissions, per-file thumbnail/artwork cache,
/// and system media volume (`AudioManager.STREAM_MUSIC`).
class SystemDeviceService {
  static const MethodChannel _methods = MethodChannel(
    'road_beat/system_methods',
  );
  static const EventChannel _events = EventChannel('road_beat/system_events');

  final bool enablePlatformChannel;
  final _usbController = StreamController<UsbDeviceStatus>.broadcast();
  final _mediaChangedController = StreamController<void>.broadcast();
  final _volumeController = StreamController<SystemVolumeSnapshot>.broadcast();
  final _mediaKeyController = StreamController<MediaKeyCommand>.broadcast();
  final _screenOffController = StreamController<void>.broadcast();
  final _autoResumeController = StreamController<void>.broadcast();
  final _bluetoothController =
      StreamController<BluetoothAudioSnapshot>.broadcast();

  StreamSubscription<dynamic>? _eventSub;
  Future<bool>? _inFlightPermissionRequest;
  String? _cachedPersistentDir;
  UsbDeviceStatus _usbStatus = const UsbDeviceStatus();
  BluetoothAudioSnapshot _bluetoothStatus = const BluetoothAudioSnapshot();
  double _fallbackVolume = 0.65;
  bool _fallbackMuted = false;

  SystemDeviceService({this.enablePlatformChannel = true}) {
    if (enablePlatformChannel && Platform.isAndroid) {
      _startListening();
    }
  }

  Stream<UsbDeviceStatus> get usbStatusStream => _usbController.stream;
  Stream<void> get mediaChangedStream => _mediaChangedController.stream;
  Stream<SystemVolumeSnapshot> get volumeStream => _volumeController.stream;
  Stream<MediaKeyCommand> get mediaKeyStream => _mediaKeyController.stream;
  Stream<void> get screenOffStream => _screenOffController.stream;
  Stream<void> get autoResumeStream => _autoResumeController.stream;
  Stream<BluetoothAudioSnapshot> get bluetoothStream =>
      _bluetoothController.stream;
  UsbDeviceStatus get currentUsbStatus => _usbStatus;
  BluetoothAudioSnapshot get currentBluetoothStatus => _bluetoothStatus;

  void _startListening() {
    try {
      _eventSub = _events.receiveBroadcastStream().listen((event) {
        if (event is! Map) return;
        final type = event['type'];
        if (type == 'usb') {
          final status = _parseUsbStatus(event);
          _usbStatus = status;
          if (!_usbController.isClosed) {
            _usbController.add(status);
          }
        } else if (type == 'media_changed') {
          if (!_mediaChangedController.isClosed) {
            _mediaChangedController.add(null);
          }
        } else if (type == 'volume') {
          final snapshot = _parseVolume(event);
          if (!_volumeController.isClosed) {
            _volumeController.add(snapshot);
          }
        } else if (type == 'media_key') {
          final command = switch (event['command']) {
            'next' => MediaKeyCommand.next,
            'previous' => MediaKeyCommand.previous,
            'play_pause' => MediaKeyCommand.playPause,
            'play' => MediaKeyCommand.play,
            'pause' => MediaKeyCommand.pause,
            _ => null,
          };
          if (command != null && !_mediaKeyController.isClosed) {
            _mediaKeyController.add(command);
          }
        } else if (type == 'screen_off') {
          if (!_screenOffController.isClosed) {
            _screenOffController.add(null);
          }
        } else if (type == 'auto_resume') {
          if (!_autoResumeController.isClosed) {
            _autoResumeController.add(null);
          }
        } else if (type == 'bluetooth') {
          final snap = _parseBluetoothSnapshot(event);
          _bluetoothStatus = snap;
          if (!_bluetoothController.isClosed) {
            _bluetoothController.add(snap);
          }
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  /// Requests Android media/storage permissions once (deduplicating concurrent
  /// startup calls from MusicCubit and VideoCubit so Android never drops one).
  Future<bool> ensureMediaPermissions() {
    if (!enablePlatformChannel || (!Platform.isAndroid && !Platform.isIOS)) {
      return Future<bool>.value(true);
    }
    return _inFlightPermissionRequest ??= _requestMediaPermissionsInternal()
        .whenComplete(() {
          _inFlightPermissionRequest = null;
        });
  }

  Future<bool> _requestMediaPermissionsInternal() async {
    try {
      final statuses = await [
        Permission.audio,
        Permission.videos,
        Permission.storage,
      ].request();
      await requestUsbAccessIfNeeded();
      return statuses.values.any((s) => s.isGranted || s.isLimited);
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestUsbAccessIfNeeded({bool force = false}) async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final prompted = await _methods.invokeMethod<bool>(
          'requestUsbAccessIfNeeded',
          {'force': force},
        );
        return prompted ?? false;
      } catch (_) {}
    }
    return false;
  }

  Future<UsbDeviceStatus> getUsbStatus() async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final raw = await _methods.invokeMethod<dynamic>('getUsbStatus');
        if (raw is Map) {
          _usbStatus = _parseUsbStatus(raw);
          return _usbStatus;
        }
      } catch (_) {}
    }
    return _usbStatus;
  }

  Future<List<NativeMediaEntry>> scanNativeMedia({
    required bool isVideo,
    bool forceRefresh = false,
  }) async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final raw = await _methods.invokeMethod<List<dynamic>>(
          'scanNativeMedia',
          {'isVideo': isVideo, 'forceRefresh': forceRefresh},
        );
        if (raw != null) {
          final entries = <NativeMediaEntry>[];
          for (final item in raw) {
            if (item is! Map) continue;
            final uri = item['uri']?.toString() ?? '';
            if (uri.isEmpty) continue;
            final fromUsb = item['fromUsb'] == true;
            entries.add(
              NativeMediaEntry(
                id: item['id']?.toString() ?? uri,
                uri: uri,
                mediaStoreUri: item['mediaStoreUri']?.toString(),
                path: item['path']?.toString(),
                title: item['title']?.toString() ?? 'Media',
                artist: item['artist']?.toString(),
                album: item['album']?.toString(),
                year: (item['year'] as num?)?.toInt(),
                resolutionLabel: item['resolutionLabel']?.toString(),
                cachedThumbPath: item['cachedThumbPath']?.toString(),
                artworkChecked: item['artworkChecked'] == true,
                folderName:
                    item['folderName']?.toString() ??
                    (isVideo ? 'Videos' : 'Audio'),
                folderPath: item['folderPath']?.toString() ?? '',
                storageLabel:
                    item['storageLabel']?.toString() ??
                    (fromUsb ? 'External USB' : 'On Device'),
                durationMs: (item['durationMs'] as num?)?.toInt() ?? 0,
                extension: item['extension']?.toString() ?? '',
                fromUsb: fromUsb,
              ),
            );
          }
          return entries;
        }
      } catch (_) {}
    }
    return const [];
  }

  NativeMediaDetails _parseDetailsMap(Map<dynamic, dynamic> raw) {
    final thumbPath = raw['thumbPath']?.toString();
    return NativeMediaDetails(
      thumbPath: (thumbPath != null && thumbPath.isNotEmpty) ? thumbPath : null,
      artworkChecked: raw['artworkChecked'] != false,
      durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
      title: raw['title']?.toString(),
      artist: raw['artist']?.toString(),
      album: raw['album']?.toString(),
      year: (raw['year'] as num?)?.toInt(),
      resolutionLabel: raw['resolutionLabel']?.toString(),
    );
  }

  Future<NativeMediaDetails?> extractMediaDetails({
    required String uri,
    String? mediaStoreUri,
    required bool isVideo,
  }) async {
    if (!enablePlatformChannel || !Platform.isAndroid || uri.isEmpty) {
      return null;
    }
    try {
      final raw = await _methods.invokeMethod<dynamic>('extractMediaDetails', {
        'uri': uri,
        'mediaStoreUri': mediaStoreUri,
        'isVideo': isVideo,
      });
      if (raw is! Map) return null;
      return _parseDetailsMap(raw);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, NativeMediaDetails>> extractMediaDetailsBatch(
    List<MediaDetailsRequest> requests,
  ) async {
    if (!enablePlatformChannel || !Platform.isAndroid || requests.isEmpty) {
      return const {};
    }
    try {
      final raw = await _methods.invokeMethod<dynamic>(
        'extractMediaDetailsBatch',
        {'items': requests.map((r) => r.toMap()).toList(growable: false)},
      );
      if (raw is! Map) return const {};
      final result = <String, NativeMediaDetails>{};
      raw.forEach((key, value) {
        if (key != null && value is Map) {
          result[key.toString()] = _parseDetailsMap(value);
        }
      });
      return result;
    } catch (_) {
      return const {};
    }
  }

  void setMockUsbStatus({
    required bool connected,
    List<String> usbNames = const [],
    List<String> usbPaths = const [],
    bool needsAccess = false,
    bool forceRescan = true,
  }) {
    _usbStatus = UsbDeviceStatus(
      isConnected: connected,
      usbNames: connected ? List<String>.unmodifiable(usbNames) : const [],
      usbPaths: connected ? List<String>.unmodifiable(usbPaths) : const [],
      needsAccess: connected && needsAccess,
      forceRescan: forceRescan,
    );
    if (!_usbController.isClosed) {
      _usbController.add(_usbStatus);
    }
  }

  void setMockUsbConnected(bool connected) {
    setMockUsbStatus(
      connected: connected,
      usbNames: connected ? const ['USB Drive'] : const [],
    );
  }

  UsbDeviceStatus _parseUsbStatus(Map<dynamic, dynamic> raw) {
    final connected = raw['connected'] == true;
    final rawNames = raw['names'];
    final rawPaths = raw['paths'];
    final names = rawNames is List
        ? rawNames
              .whereType<String>()
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];
    final paths = rawPaths is List
        ? rawPaths
              .whereType<String>()
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];
    return UsbDeviceStatus(
      isConnected: connected,
      usbNames: connected ? List<String>.unmodifiable(names) : const [],
      usbPaths: connected ? List<String>.unmodifiable(paths) : const [],
      needsAccess: connected && raw['needsAccess'] == true,
      forceRescan: raw['forceRescan'] == true,
    );
  }

  Future<SystemVolumeSnapshot> getSystemVolume() async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final raw = await _methods.invokeMethod<dynamic>('getSystemVolume');
        if (raw is Map) return _parseVolume(raw);
      } catch (_) {}
    }
    return SystemVolumeSnapshot(
      volume: _fallbackVolume,
      isMuted: _fallbackMuted,
    );
  }

  Future<SystemVolumeSnapshot> setSystemVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final raw = await _methods.invokeMethod<dynamic>('setSystemVolume', {
          'volume': clamped,
        });
        if (raw is Map) return _parseVolume(raw);
      } catch (_) {}
    }
    _fallbackVolume = clamped;
    _fallbackMuted = clamped == 0.0;
    final snap = SystemVolumeSnapshot(
      volume: _fallbackVolume,
      isMuted: _fallbackMuted,
    );
    if (!_volumeController.isClosed) _volumeController.add(snap);
    return snap;
  }

  Future<SystemVolumeSnapshot> stepSystemVolume(int direction) async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final raw = await _methods.invokeMethod<dynamic>('stepSystemVolume', {
          'direction': direction,
        });
        if (raw is Map) return _parseVolume(raw);
      } catch (_) {}
    }
    final next = (_fallbackVolume + (direction >= 0 ? 0.1 : -0.1)).clamp(
      0.0,
      1.0,
    );
    return setSystemVolume(next);
  }

  Future<SystemVolumeSnapshot> toggleSystemMute() async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final raw = await _methods.invokeMethod<dynamic>('toggleSystemMute');
        if (raw is Map) return _parseVolume(raw);
      } catch (_) {}
    }
    _fallbackMuted = !_fallbackMuted;
    final snap = SystemVolumeSnapshot(
      volume: _fallbackVolume,
      isMuted: _fallbackMuted,
    );
    if (!_volumeController.isClosed) _volumeController.add(snap);
    return snap;
  }

  SystemVolumeSnapshot _parseVolume(Map<dynamic, dynamic> raw) {
    final vol = (raw['volume'] as num?)?.toDouble() ?? _fallbackVolume;
    final muted = raw['muted'] == true;
    _fallbackVolume = vol.clamp(0.0, 1.0);
    _fallbackMuted = muted;
    return SystemVolumeSnapshot(
      volume: _fallbackVolume,
      isMuted: _fallbackMuted,
    );
  }

  Future<String?> getPersistentDir() async {
    if (_cachedPersistentDir != null) return _cachedPersistentDir;
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final dir = await _methods.invokeMethod<String>('getPersistentDir');
        if (dir != null && dir.isNotEmpty) {
          _cachedPersistentDir = dir;
          return dir;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> updatePlaybackState({
    String? title,
    String? subtitle,
    required bool isPlaying,
  }) async {
    if (!enablePlatformChannel || !Platform.isAndroid) return;
    try {
      await _methods.invokeMethod<dynamic>('updatePlaybackState', {
        'title': title,
        'subtitle': subtitle,
        'playing': isPlaying,
      });
    } catch (_) {}
  }

  Future<bool> moveToBackground() async {
    if (!enablePlatformChannel || !Platform.isAndroid) return false;
    try {
      final moved = await _methods.invokeMethod<bool>('moveToBackground');
      return moved ?? false;
    } catch (_) {
      return false;
    }
  }

  void emitMockScreenOff() {
    if (!_screenOffController.isClosed) {
      _screenOffController.add(null);
    }
  }

  void emitMockAutoResume() {
    if (!_autoResumeController.isClosed) {
      _autoResumeController.add(null);
    }
  }

  Future<bool> ensureBluetoothPermissions() async {
    if (!enablePlatformChannel || !Platform.isAndroid) return true;
    try {
      final statuses = await [
        Permission.bluetoothConnect,
        Permission.bluetoothScan,
      ].request();
      final connectStatus = statuses[Permission.bluetoothConnect];
      return connectStatus == null ||
          connectStatus.isGranted ||
          connectStatus.isLimited;
    } catch (_) {
      return false;
    }
  }

  Future<BluetoothAudioSnapshot> getBluetoothStatus() async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final raw = await _methods.invokeMethod<dynamic>('getBluetoothStatus');
        if (raw is Map && raw.isNotEmpty) {
          _bluetoothStatus = _parseBluetoothSnapshot(raw);
          return _bluetoothStatus;
        }
      } catch (_) {}
    }
    return _bluetoothStatus;
  }

  Future<void> sendBluetoothCommand(
    String command, {
    int positionMs = 0,
  }) async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        await _methods.invokeMethod<dynamic>('bluetoothCommand', {
          'command': command,
          'positionMs': positionMs,
        });
        return;
      } catch (_) {}
    }
    // Fallback mock behavior for desktop/tests
    switch (command) {
      case 'play':
        setMockBluetoothStatus(_copyBluetooth(isPlaying: true));
        break;
      case 'pause':
        setMockBluetoothStatus(_copyBluetooth(isPlaying: false));
        break;
      case 'play_pause':
        setMockBluetoothStatus(
          _copyBluetooth(isPlaying: !_bluetoothStatus.isPlaying),
        );
        break;
      case 'seek':
        setMockBluetoothStatus(_copyBluetooth(positionMs: positionMs));
        break;
      case 'toggle_shuffle':
        setMockBluetoothStatus(
          _copyBluetooth(isShuffle: !_bluetoothStatus.isShuffle),
        );
        break;
      case 'cycle_repeat':
        final nextRepeat = switch (_bluetoothStatus.repeatMode) {
          'off' => 'all',
          'all' => 'one',
          _ => 'off',
        };
        setMockBluetoothStatus(_copyBluetooth(repeatMode: nextRepeat));
        break;
    }
  }

  Future<bool> connectBluetoothDevice(String address) async {
    if (enablePlatformChannel && Platform.isAndroid) {
      try {
        final ok = await _methods.invokeMethod<bool>('connectBluetoothDevice', {
          'address': address,
        });
        return ok ?? false;
      } catch (_) {
        return false;
      }
    }
    final updated = _bluetoothStatus.pairedDevices
        .map(
          (d) => BluetoothPairedDevice(
            name: d.name,
            address: d.address,
            isConnected: d.address == address,
          ),
        )
        .toList(growable: false);
    final match = updated.where((d) => d.isConnected).firstOrNull;
    setMockBluetoothStatus(
      _copyBluetooth(
        isConnected: match != null,
        deviceName: match?.name,
        deviceAddress: match?.address,
        pairedDevices: updated,
      ),
    );
    return match != null;
  }

  Future<void> setBluetoothAudioActive(bool active) async {
    if (!enablePlatformChannel || !Platform.isAndroid) return;
    try {
      await _methods.invokeMethod<dynamic>('setBluetoothAudioActive', {
        'active': active,
      });
    } catch (_) {}
  }

  Future<bool> openBluetoothSettings() async {
    if (!enablePlatformChannel || !Platform.isAndroid) return false;
    try {
      return await _methods.invokeMethod<bool>('openBluetoothSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openMediaAccessSettings() async {
    if (!enablePlatformChannel || !Platform.isAndroid) return false;
    try {
      return await _methods.invokeMethod<bool>('openMediaAccessSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  void setMockBluetoothStatus(BluetoothAudioSnapshot snapshot) {
    _bluetoothStatus = snapshot;
    if (!_bluetoothController.isClosed) {
      _bluetoothController.add(snapshot);
    }
  }

  BluetoothAudioSnapshot _copyBluetooth({
    bool? isConnected,
    String? deviceName,
    String? deviceAddress,
    List<BluetoothPairedDevice>? pairedDevices,
    bool? isPlaying,
    int? positionMs,
    bool? isShuffle,
    String? repeatMode,
  }) {
    return BluetoothAudioSnapshot(
      supported: _bluetoothStatus.supported,
      enabled: _bluetoothStatus.enabled,
      hasPermission: _bluetoothStatus.hasPermission,
      notificationAccess: _bluetoothStatus.notificationAccess,
      isConnected: isConnected ?? _bluetoothStatus.isConnected,
      deviceName: deviceName ?? _bluetoothStatus.deviceName,
      deviceAddress: deviceAddress ?? _bluetoothStatus.deviceAddress,
      pairedDevices: pairedDevices ?? _bluetoothStatus.pairedDevices,
      isPlaying: isPlaying ?? _bluetoothStatus.isPlaying,
      title: _bluetoothStatus.title,
      artist: _bluetoothStatus.artist,
      album: _bluetoothStatus.album,
      artworkPath: _bluetoothStatus.artworkPath,
      positionMs: positionMs ?? _bluetoothStatus.positionMs,
      durationMs: _bluetoothStatus.durationMs,
      playbackSpeed: _bluetoothStatus.playbackSpeed,
      isShuffle: isShuffle ?? _bluetoothStatus.isShuffle,
      repeatMode: repeatMode ?? _bluetoothStatus.repeatMode,
    );
  }

  BluetoothAudioSnapshot _parseBluetoothSnapshot(Map<dynamic, dynamic> raw) {
    final rawPaired = raw['pairedDevices'];
    final paired = <BluetoothPairedDevice>[];
    if (rawPaired is List) {
      for (final item in rawPaired) {
        if (item is! Map) continue;
        final addr = item['address']?.toString() ?? '';
        if (addr.isEmpty) continue;
        paired.add(
          BluetoothPairedDevice(
            name: item['name']?.toString() ?? addr,
            address: addr,
            isConnected: item['connected'] == true,
          ),
        );
      }
    }
    final art = raw['artworkPath']?.toString();
    return BluetoothAudioSnapshot(
      supported: raw['supported'] != false,
      enabled: raw['enabled'] == true,
      hasPermission: raw['hasPermission'] != false,
      notificationAccess: raw['notificationAccess'] != false,
      isConnected: raw['connected'] == true,
      deviceName: raw['deviceName']?.toString(),
      deviceAddress: raw['deviceAddress']?.toString(),
      pairedDevices: List<BluetoothPairedDevice>.unmodifiable(paired),
      isPlaying: raw['playing'] == true,
      title: raw['title']?.toString(),
      artist: raw['artist']?.toString(),
      album: raw['album']?.toString(),
      artworkPath: (art != null && art.isNotEmpty) ? art : null,
      positionMs: (raw['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
      playbackSpeed: (raw['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
      isShuffle: raw['shuffle'] == true,
      repeatMode: raw['repeatMode']?.toString() ?? 'off',
    );
  }

  Future<void> dispose() async {
    await _eventSub?.cancel();
    unawaited(_usbController.close());
    unawaited(_mediaChangedController.close());
    unawaited(_volumeController.close());
    unawaited(_mediaKeyController.close());
    unawaited(_screenOffController.close());
    unawaited(_autoResumeController.close());
    unawaited(_bluetoothController.close());
  }
}
