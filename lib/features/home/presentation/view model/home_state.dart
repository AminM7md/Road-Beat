import 'package:equatable/equatable.dart';

import '../../domin/entities/shell_preferences_entity.dart';

class HomeState extends Equatable {
  final RoadBeatSection activeSection;
  final RoadBeatSection previousSection;
  final bool isUsbConnected;
  final List<String> connectedUsbNames;
  final List<String> connectedUsbPaths;
  final bool usbNeedsAccess;
  final int usbScanRevision;

  const HomeState({
    this.activeSection = RoadBeatSection.home,
    this.previousSection = RoadBeatSection.home,
    this.isUsbConnected = false,
    this.connectedUsbNames = const [],
    this.connectedUsbPaths = const [],
    this.usbNeedsAccess = false,
    this.usbScanRevision = 0,
  });

  int get activeRailIndex {
    switch (activeSection) {
      case RoadBeatSection.home:
        return 0;
      case RoadBeatSection.music:
      case RoadBeatSection.musicFolder:
      case RoadBeatSection.nowPlaying:
        return 1;
      case RoadBeatSection.video:
      case RoadBeatSection.videoFolder:
      case RoadBeatSection.videoPlayer:
      case RoadBeatSection.videoFullscreen:
        return 2;
      case RoadBeatSection.bluetooth:
        return 3;
    }
  }

  String get statusBarLabel {
    switch (activeRailIndex) {
      case 1:
        return 'ROAD BEAT / AUDIO';
      case 2:
        return 'ROAD BEAT / VIDEO';
      case 3:
        return 'ROAD BEAT / BLUETOOTH';
      default:
        return 'LOCAL MEDIA';
    }
  }

  HomeState copyWith({
    RoadBeatSection? activeSection,
    RoadBeatSection? previousSection,
    bool? isUsbConnected,
    List<String>? connectedUsbNames,
    List<String>? connectedUsbPaths,
    bool? usbNeedsAccess,
    int? usbScanRevision,
  }) {
    return HomeState(
      activeSection: activeSection ?? this.activeSection,
      previousSection: previousSection ?? this.previousSection,
      isUsbConnected: isUsbConnected ?? this.isUsbConnected,
      connectedUsbNames: connectedUsbNames ?? this.connectedUsbNames,
      connectedUsbPaths: connectedUsbPaths ?? this.connectedUsbPaths,
      usbNeedsAccess: usbNeedsAccess ?? this.usbNeedsAccess,
      usbScanRevision: usbScanRevision ?? this.usbScanRevision,
    );
  }

  @override
  List<Object?> get props => [
    activeSection,
    previousSection,
    isUsbConnected,
    connectedUsbNames,
    connectedUsbPaths,
    usbNeedsAccess,
    usbScanRevision,
  ];
}
