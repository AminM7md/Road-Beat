import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../view model/video_state.dart';

class VideoSurface extends StatelessWidget {
  const VideoSurface({super.key, required this.controller, required this.mode});

  final VideoPlayerController controller;
  final VideoAspectMode mode;

  @override
  Widget build(BuildContext context) {
    final aspect = controller.value.aspectRatio > 0
        ? controller.value.aspectRatio
        : 16 / 9;
    if (mode == VideoAspectMode.stretch) {
      return SizedBox.expand(child: VideoPlayer(controller));
    }
    if (mode == VideoAspectMode.fit) {
      return Center(
        child: AspectRatio(aspectRatio: aspect, child: VideoPlayer(controller)),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportAspect = constraints.maxWidth / constraints.maxHeight;
        final width = aspect > viewportAspect
            ? constraints.maxHeight * aspect
            : constraints.maxWidth;
        final height = width / aspect;
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.center,
            minWidth: width,
            maxWidth: width,
            minHeight: height,
            maxHeight: height,
            child: SizedBox(
              width: width,
              height: height,
              child: VideoPlayer(controller),
            ),
          ),
        );
      },
    );
  }
}
