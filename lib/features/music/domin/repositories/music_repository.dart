import '../entities/music_track_entity.dart';

abstract class MusicRepository {
  Future<List<MusicTrackEntity>> loadAudioLibrary();
  Future<List<MusicTrackEntity>> pickAudioFiles();
  Future<List<MusicTrackEntity>> pickAudioFolder();
}
