import '../../domin/entities/shell_preferences_entity.dart';
import '../../domin/repositories/home_repository.dart';
import '../datasources/home_local_datasource.dart';

class HomeRepositoryImpl implements HomeRepository {
  final HomeLocalDataSource _dataSource;

  const HomeRepositoryImpl(this._dataSource);

  @override
  ShellPreferencesEntity loadShellPreferences() =>
      _dataSource.readPreferences();

  @override
  Future<void> saveActiveSection(RoadBeatSection section) =>
      _dataSource.writeActiveSection(section);
}
