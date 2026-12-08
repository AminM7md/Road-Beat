import '../entities/shell_preferences_entity.dart';

abstract class HomeRepository {
  ShellPreferencesEntity loadShellPreferences();
  Future<void> saveActiveSection(RoadBeatSection section);
}
