import '../entities/shell_preferences_entity.dart';
import '../repositories/home_repository.dart';

class HomePreferencesUseCase {
  final HomeRepository _repository;

  const HomePreferencesUseCase(this._repository);

  ShellPreferencesEntity load() => _repository.loadShellPreferences();

  Future<void> setSection(RoadBeatSection section) =>
      _repository.saveActiveSection(section);
}
