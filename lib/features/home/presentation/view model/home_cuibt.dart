import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/utils/system_device_service.dart';
import '../../domin/entities/shell_preferences_entity.dart';
import '../../domin/uescases/home_preferences_usecase.dart';
import 'home_state.dart';

class HomeCubit extends Cubit<HomeState> {
  final HomePreferencesUseCase _preferencesUseCase;
  final SystemDeviceService _systemDevice;
  StreamSubscription<UsbDeviceStatus>? _usbSub;
  StreamSubscription<void>? _mediaChangedSub;

  HomeCubit(this._preferencesUseCase, {SystemDeviceService? systemDevice})
    : _systemDevice =
          systemDevice ?? SystemDeviceService(enablePlatformChannel: false),
      super(const HomeState()) {
    final saved = _preferencesUseCase.load();
    final restoredSection =
        saved.activeSection == RoadBeatSection.videoFullscreen
        ? RoadBeatSection.videoPlayer
        : saved.activeSection;
    emit(
      HomeState(
        activeSection: restoredSection,
        previousSection: _defaultParentFor(restoredSection),
      ),
    );
    _initUsbListener();
  }

  Stream<MediaKeyCommand> get mediaKeyStream => _systemDevice.mediaKeyStream;

  void _initUsbListener() {
    _usbSub = _systemDevice.usbStatusStream.listen(_applyUsbStatus);
    _mediaChangedSub = _systemDevice.mediaChangedStream.listen((_) {
      if (!isClosed) {
        emit(state.copyWith(usbScanRevision: state.usbScanRevision + 1));
      }
    });
    unawaited(refreshUsbStatus());
  }

  Future<void> refreshUsbStatus() async {
    final status = await _systemDevice.getUsbStatus();
    _applyUsbStatus(status);
  }

  Future<void> requestUsbAccess() async {
    await _systemDevice.requestUsbAccessIfNeeded(force: true);
    await refreshUsbStatus();
  }

  void _applyUsbStatus(UsbDeviceStatus status) {
    if (isClosed) return;
    final connectionChanged = status.isConnected != state.isUsbConnected;
    final namesChanged = !listEquals(status.usbNames, state.connectedUsbNames);
    final pathsChanged = !listEquals(status.usbPaths, state.connectedUsbPaths);
    final accessChanged = status.needsAccess != state.usbNeedsAccess;
    final shouldRescan =
        connectionChanged || pathsChanged || status.forceRescan;

    if (!connectionChanged &&
        !namesChanged &&
        !pathsChanged &&
        !accessChanged &&
        !shouldRescan) {
      return;
    }

    emit(
      state.copyWith(
        isUsbConnected: status.isConnected,
        connectedUsbNames: status.usbNames,
        connectedUsbPaths: status.usbPaths,
        usbNeedsAccess: status.needsAccess,
        usbScanRevision: shouldRescan
            ? state.usbScanRevision + 1
            : state.usbScanRevision,
      ),
    );
  }

  void setInitialSectionIfProvided(String? sectionName) {
    if (sectionName == null || sectionName.isEmpty) return;
    final section = RoadBeatSection.fromStorage(sectionName);
    navigateTo(section);
  }

  Future<void> navigateTo(RoadBeatSection section) async {
    if (state.activeSection == section) return;
    final prev = state.activeSection == RoadBeatSection.videoFullscreen
        ? state.previousSection
        : state.activeSection;
    emit(state.copyWith(activeSection: section, previousSection: prev));
    await _preferencesUseCase.setSection(section);
  }

  Future<void> goBackFromSubScreen() async {
    final RoadBeatSection target;
    switch (state.activeSection) {
      case RoadBeatSection.musicFolder:
        target = RoadBeatSection.music;
        break;
      case RoadBeatSection.videoFolder:
        target = RoadBeatSection.video;
        break;
      case RoadBeatSection.videoPlayer:
        target = state.previousSection == RoadBeatSection.videoFolder
            ? RoadBeatSection.videoFolder
            : RoadBeatSection.video;
        break;
      case RoadBeatSection.nowPlaying:
        target =
            (state.previousSection == RoadBeatSection.musicFolder ||
                state.previousSection == RoadBeatSection.home)
            ? state.previousSection
            : RoadBeatSection.music;
        break;
      case RoadBeatSection.videoFullscreen:
        target = RoadBeatSection.videoPlayer;
        break;
      default:
        target = RoadBeatSection.home;
    }
    emit(
      state.copyWith(
        activeSection: target,
        previousSection: _defaultParentFor(target),
      ),
    );
    await _preferencesUseCase.setSection(target);
  }

  RoadBeatSection _defaultParentFor(RoadBeatSection section) {
    switch (section) {
      case RoadBeatSection.musicFolder:
      case RoadBeatSection.nowPlaying:
        return RoadBeatSection.music;
      case RoadBeatSection.videoFolder:
      case RoadBeatSection.videoPlayer:
      case RoadBeatSection.videoFullscreen:
        return RoadBeatSection.video;
      default:
        return RoadBeatSection.home;
    }
  }

  @override
  Future<void> close() async {
    await _usbSub?.cancel();
    await _mediaChangedSub?.cancel();
    return super.close();
  }
}
