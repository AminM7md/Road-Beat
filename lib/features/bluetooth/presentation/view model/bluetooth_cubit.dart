import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/utils/system_device_service.dart';
import '../../../music/presentation/view model/music_state.dart';
import 'bluetooth_state.dart';

class BluetoothCubit extends Cubit<BluetoothState> {
  final SystemDeviceService _systemDevice;
  StreamSubscription<BluetoothAudioSnapshot>? _btSub;
  StreamSubscription<SystemVolumeSnapshot>? _volumeSub;
  Timer? _progressTimer;
  final Stopwatch _positionClock = Stopwatch();
  Duration _positionAnchor = Duration.zero;

  BluetoothCubit({SystemDeviceService? systemDevice})
    : _systemDevice =
          systemDevice ?? SystemDeviceService(enablePlatformChannel: false),
      super(const BluetoothState()) {
    _btSub = _systemDevice.bluetoothStream.listen(_applySnapshot);
    _volumeSub = _systemDevice.volumeStream.listen((snap) {
      if (!isClosed) {
        emit(state.copyWith(volume: snap.volume, isMuted: snap.isMuted));
      }
    });
  }

  Future<void> initialize() async {
    final sysVol = await _systemDevice.getSystemVolume();
    if (!isClosed) {
      emit(state.copyWith(volume: sysVol.volume, isMuted: sysVol.isMuted));
    }
    await refreshStatus();
  }

  Future<void> onTabActivated(bool active) async {
    if (active) {
      await _systemDevice.ensureBluetoothPermissions();
    }
    await _systemDevice.setBluetoothAudioActive(active);
    if (active) {
      await refreshStatus();
    }
  }

  Future<void> requestPermissions() async {
    await _systemDevice.ensureBluetoothPermissions();
    await refreshStatus();
  }

  Future<void> refreshStatus() async {
    final snap = await _systemDevice.getBluetoothStatus();
    _applySnapshot(snap);
  }

  void _applySnapshot(BluetoothAudioSnapshot snap) {
    if (isClosed) return;
    emit(
      state.copyWith(
        supported: snap.supported,
        enabled: snap.enabled,
        hasPermission: snap.hasPermission,
        notificationAccess: snap.notificationAccess,
        isConnected: snap.isConnected,
        deviceName: snap.deviceName,
        clearDeviceName: snap.deviceName == null,
        deviceAddress: snap.deviceAddress,
        clearDeviceAddress: snap.deviceAddress == null,
        pairedDevices: snap.pairedDevices,
        isPlaying: snap.isPlaying,
        title: snap.title,
        clearTitle: snap.title == null,
        artist: snap.artist,
        clearArtist: snap.artist == null,
        album: snap.album,
        clearAlbum: snap.album == null,
        artworkPath: snap.artworkPath,
        clearArtworkPath: snap.artworkPath == null,
        position: Duration(milliseconds: snap.positionMs.clamp(0, 86400000)),
        duration: Duration(milliseconds: snap.durationMs.clamp(0, 86400000)),
        playbackSpeed: snap.playbackSpeed <= 0 ? 1.0 : snap.playbackSpeed,
        isShuffle: snap.isShuffle,
        repeatMode: AudioRepeatMode.fromStorage(snap.repeatMode),
      ),
    );
    _anchorPosition(state.position);
    _syncProgressTimer();
  }

  void _anchorPosition(Duration position) {
    _positionAnchor = position;
    _positionClock
      ..reset()
      ..start();
  }

  void _syncProgressTimer() {
    final shouldTick =
        state.isPlaying && state.duration > Duration.zero && !isClosed;
    if (!shouldTick) {
      _progressTimer?.cancel();
      _progressTimer = null;
      _positionClock.stop();
      return;
    }
    if (_progressTimer != null && _progressTimer!.isActive) return;
    _anchorPosition(state.position);
    _progressTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (isClosed || !state.isPlaying || state.duration <= Duration.zero) {
        _progressTimer?.cancel();
        _progressTimer = null;
        return;
      }
      final elapsedMs = (_positionClock.elapsedMilliseconds * state.playbackSpeed).round();
      final nextMs = (_positionAnchor.inMilliseconds + elapsedMs).clamp(
        0,
        state.duration.inMilliseconds,
      );
      emit(state.copyWith(position: Duration(milliseconds: nextMs)));
    });
  }

  Future<void> togglePlayPause() async {
    final targetPlaying = !state.isPlaying;
    emit(state.copyWith(isPlaying: targetPlaying));
    if (targetPlaying) _anchorPosition(state.position);
    _syncProgressTimer();
    await _systemDevice.sendBluetoothCommand(targetPlaying ? 'play' : 'pause');
  }

  Future<void> pauseIfPlaying() async {
    if (!state.isPlaying) return;
    emit(state.copyWith(isPlaying: false));
    _syncProgressTimer();
    await _systemDevice.sendBluetoothCommand('pause');
  }

  Future<void> playNext() async {
    await _systemDevice.sendBluetoothCommand('next');
  }

  Future<void> playPrevious() async {
    if (state.position > const Duration(seconds: 4) &&
        state.duration > Duration.zero) {
      await seek(Duration.zero);
      return;
    }
    await _systemDevice.sendBluetoothCommand('previous');
  }

  Future<void> seek(Duration position) async {
    final clampedMs = state.duration > Duration.zero
        ? position.inMilliseconds.clamp(0, state.duration.inMilliseconds)
        : position.inMilliseconds.clamp(0, 86400000);
    emit(state.copyWith(position: Duration(milliseconds: clampedMs)));
    _anchorPosition(Duration(milliseconds: clampedMs));
    await _systemDevice.sendBluetoothCommand('seek', positionMs: clampedMs);
  }

  Future<void> toggleShuffle() async {
    emit(state.copyWith(isShuffle: !state.isShuffle));
    await _systemDevice.sendBluetoothCommand('toggle_shuffle');
  }

  Future<void> cycleRepeatMode() async {
    final nextMode = switch (state.repeatMode) {
      AudioRepeatMode.off => AudioRepeatMode.all,
      AudioRepeatMode.all => AudioRepeatMode.one,
      AudioRepeatMode.one => AudioRepeatMode.off,
    };
    emit(state.copyWith(repeatMode: nextMode));
    await _systemDevice.sendBluetoothCommand('cycle_repeat');
  }

  Future<void> connectDevice(String address) async {
    if (address.isEmpty) return;
    emit(state.copyWith(isConnecting: true));
    await _systemDevice.ensureBluetoothPermissions();
    await _systemDevice.connectBluetoothDevice(address);
    if (!isClosed) {
      emit(state.copyWith(isConnecting: false));
    }
    await refreshStatus();
  }

  Future<void> openBluetoothSettings() async {
    await _systemDevice.openBluetoothSettings();
  }

  Future<void> openMediaAccessSettings() async {
    await _systemDevice.openMediaAccessSettings();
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

  @override
  Future<void> close() async {
    _progressTimer?.cancel();
    await _btSub?.cancel();
    await _volumeSub?.cancel();
    return super.close();
  }
}
