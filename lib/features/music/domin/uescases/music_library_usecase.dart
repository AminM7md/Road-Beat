import '../entities/music_track_entity.dart';
import '../repositories/music_repository.dart';

class MusicLibraryUseCase {
  final MusicRepository _repository;

  const MusicLibraryUseCase(this._repository);

  Future<List<MusicTrackEntity>> loadLibrary() =>
      _repository.loadAudioLibrary();

  Future<List<MusicTrackEntity>> pickFiles() => _repository.pickAudioFiles();

  Future<List<MusicTrackEntity>> pickFolder() => _repository.pickAudioFolder();
}
