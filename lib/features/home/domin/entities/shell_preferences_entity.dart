import 'package:equatable/equatable.dart';

enum RoadBeatSection {
  home,
  music,
  musicFolder,
  nowPlaying,
  video,
  videoFolder,
  videoPlayer,
  videoFullscreen,
  bluetooth;

  static RoadBeatSection fromStorage(String value) {
    return RoadBeatSection.values.firstWhere(
      (e) => e.name == value,
      orElse: () => RoadBeatSection.home,
    );
  }
}

class ShellPreferencesEntity extends Equatable {
  final RoadBeatSection activeSection;

  const ShellPreferencesEntity({required this.activeSection});

  @override
  List<Object?> get props => [activeSection];
}
