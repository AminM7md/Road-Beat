import '../../../../core/utils/local_storage_service.dart';
import '../../domin/entities/shell_preferences_entity.dart';

class HomeLocalDataSource {
  final LocalStorageService _storage;

  const HomeLocalDataSource(this._storage);

  ShellPreferencesEntity readPreferences() {
    return ShellPreferencesEntity(
      activeSection: RoadBeatSection.fromStorage(_storage.lastView),
    );
  }

  Future<void> writeActiveSection(RoadBeatSection section) =>
      _storage.setLastView(section.name);
}
