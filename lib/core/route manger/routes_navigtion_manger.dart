import 'package:material_ui/material_ui.dart';
import '../../features/home/presentation/view/home_screen.dart';
import '../../features/video/presentation/view/video_fullscreen_screen.dart';
import 'routes.dart';

class RoutesNavigationManager {
  RoutesNavigationManager._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case Routes.videoFullscreen:
        return PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (_, _, _) => const VideoFullscreenScreen(),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        );
      case Routes.music:
        return _shellRoute(settings, initialSection: 'music');
      case Routes.musicFolder:
        return _shellRoute(settings, initialSection: 'musicFolder');
      case Routes.nowPlaying:
        return _shellRoute(settings, initialSection: 'nowPlaying');
      case Routes.video:
        return _shellRoute(settings, initialSection: 'video');
      case Routes.videoFolder:
        return _shellRoute(settings, initialSection: 'videoFolder');
      case Routes.videoPlayer:
        return _shellRoute(settings, initialSection: 'videoPlayer');
      case Routes.bluetooth:
        return _shellRoute(settings, initialSection: 'bluetooth');
      case Routes.home:
      default:
        return _shellRoute(settings);
    }
  }

  static Route<dynamic> _shellRoute(
    RouteSettings settings, {
    String? initialSection,
  }) {
    return PageRouteBuilder<void>(
      settings: settings,
      pageBuilder: (_, _, _) => HomeScreen(initialSection: initialSection),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }
}
