import 'package:equatable/equatable.dart';

import '../../../../core/utils/system_device_service.dart';
import '../../../music/presentation/view model/music_state.dart';

class BluetoothState extends Equatable {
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
  final Duration position;
  final Duration duration;
  final double playbackSpeed;
  final bool isShuffle;
  final AudioRepeatMode repeatMode;
  final double volume;
  final bool isMuted;
  final bool isConnecting;

  const BluetoothState({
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
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.playbackSpeed = 1.0,
    this.isShuffle = false,
    this.repeatMode = AudioRepeatMode.off,
    this.volume = 0.65,
    this.isMuted = false,
    this.isConnecting = false,
  });

  double get progressFraction {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  double get effectiveVolume => isMuted ? 0.0 : volume.clamp(0.0, 1.0);

  String get connectedDeviceLabel {
    final reported = deviceName?.trim();
    if (reported != null &&
        reported.isNotEmpty &&
        reported.toLowerCase() != 'bluetooth phone' &&
        reported.toLowerCase() != 'phone') {
      return reported;
    }
    for (final device in pairedDevices) {
      if (device.isConnected && device.name.trim().isNotEmpty) {
        return device.name.trim();
      }
    }
    return reported?.isNotEmpty == true ? reported! : 'Connected phone';
  }

  String get displayTitle {
    final trackTitle = title?.trim();
    if (trackTitle != null && trackTitle.isNotEmpty) return trackTitle;
    if (!hasPermission) return 'Bluetooth permission needed';
    if (!enabled && !isConnected) return 'Bluetooth is ready';
    if (isConnected) return 'Bluetooth audio';
    return 'Connect your phone';
  }

  String get displayArtist {
    final trackArtist = artist?.trim();
    if (trackArtist != null && trackArtist.isNotEmpty) return trackArtist;
    if (isConnected) return connectedDeviceLabel;
    return 'Bluetooth Audio (A2DP)';
  }

  String get displayAlbum {
    if (album != null && album!.trim().isNotEmpty) {
      final dev = connectedDeviceLabel;
      return '${album!.trim()}  ·  $dev';
    }
    if (!hasPermission) {
      return 'Allow Bluetooth access to stream audio & cover art from your phone';
    }
    if (isConnected) {
      return notificationAccess
          ? (title?.trim().isNotEmpty == true
                ? 'Streaming to car speakers'
                : 'Track details unavailable from $connectedDeviceLabel')
          : 'Tap "Cover Art Access" above if phone album image is hidden';
    }
    return 'Pair or select your phone to hear audio on the car screen';
  }

  String get qualityBadgeLabel {
    if (isConnected && isPlaying) {
      return 'BLUETOOTH  ·  A2DP LIVE';
    }
    if (isConnected) {
      return 'BLUETOOTH  ·  CONNECTED';
    }
    return 'BLUETOOTH  ·  READY';
  }

  BluetoothState copyWith({
    bool? supported,
    bool? enabled,
    bool? hasPermission,
    bool? notificationAccess,
    bool? isConnected,
    String? deviceName,
    bool clearDeviceName = false,
    String? deviceAddress,
    bool clearDeviceAddress = false,
    List<BluetoothPairedDevice>? pairedDevices,
    bool? isPlaying,
    String? title,
    bool clearTitle = false,
    String? artist,
    bool clearArtist = false,
    String? album,
    bool clearAlbum = false,
    String? artworkPath,
    bool clearArtworkPath = false,
    Duration? position,
    Duration? duration,
    double? playbackSpeed,
    bool? isShuffle,
    AudioRepeatMode? repeatMode,
    double? volume,
    bool? isMuted,
    bool? isConnecting,
  }) {
    return BluetoothState(
      supported: supported ?? this.supported,
      enabled: enabled ?? this.enabled,
      hasPermission: hasPermission ?? this.hasPermission,
      notificationAccess: notificationAccess ?? this.notificationAccess,
      isConnected: isConnected ?? this.isConnected,
      deviceName: clearDeviceName ? null : (deviceName ?? this.deviceName),
      deviceAddress: clearDeviceAddress
          ? null
          : (deviceAddress ?? this.deviceAddress),
      pairedDevices: pairedDevices ?? this.pairedDevices,
      isPlaying: isPlaying ?? this.isPlaying,
      title: clearTitle ? null : (title ?? this.title),
      artist: clearArtist ? null : (artist ?? this.artist),
      album: clearAlbum ? null : (album ?? this.album),
      artworkPath: clearArtworkPath ? null : (artworkPath ?? this.artworkPath),
      position: position ?? this.position,
      duration: duration ?? this.duration,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      isShuffle: isShuffle ?? this.isShuffle,
      repeatMode: repeatMode ?? this.repeatMode,
      volume: volume ?? this.volume,
      isMuted: isMuted ?? this.isMuted,
      isConnecting: isConnecting ?? this.isConnecting,
    );
  }

  @override
  List<Object?> get props => [
    supported,
    enabled,
    hasPermission,
    notificationAccess,
    isConnected,
    deviceName,
    deviceAddress,
    pairedDevices,
    isPlaying,
    title,
    artist,
    album,
    artworkPath,
    position,
    duration,
    playbackSpeed,
    isShuffle,
    repeatMode,
    volume,
    isMuted,
    isConnecting,
  ];
}
