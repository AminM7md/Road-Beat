import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../home/presentation/widgets/media_artwork_widget.dart';
import '../view model/video_cubit.dart';
import '../view model/video_state.dart';
import '../widgets/video_surface.dart';

class VideoFullscreenScreen extends StatefulWidget {
  const VideoFullscreenScreen({super.key});

  @override
  State<VideoFullscreenScreen> createState() => _VideoFullscreenScreenState();
}

class _VideoFullscreenScreenState extends State<VideoFullscreenScreen> {
  bool _showOverlay = true;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: BlocBuilder<VideoCubit, VideoState>(
          buildWhen: (prev, curr) =>
              prev.currentVideo != curr.currentVideo ||
              prev.controller != curr.controller ||
              prev.isControllerInitialized != curr.isControllerInitialized ||
              prev.isUsingPlatformView != curr.isUsingPlatformView ||
              prev.aspectMode != curr.aspectMode,
          builder: (context, state) {
            final video = state.currentVideo;
            final controller = state.controller;

            final showLiveVideo =
                controller != null && state.isControllerInitialized;
            final playerStack = Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _showOverlay = !_showOverlay),
                  child: showLiveVideo
                      ? ColoredBox(
                          color: Colors.black,
                          child: KeyedSubtree(
                            key: ObjectKey(controller),
                            child: VideoSurface(
                              controller: controller,
                              mode: state.aspectMode,
                            ),
                          ),
                        )
                      : MediaArtworkWidget(
                          filePath: video?.thumbnailPath,
                          bytes: video?.thumbnailBytes,
                          type: MediaArtworkType.video,
                          titleSeed: video?.title,
                        ),
                ),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 220),
                  opacity: _showOverlay ? 1.0 : 0.0,
                  child: IgnorePointer(
                    ignoring: !_showOverlay,
                    child: Stack(
                      children: [
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: context.s(132),
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color.fromRGBO(16, 13, 25, 0.72),
                                  Color.fromRGBO(16, 13, 25, 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: context.s(compact ? 16 : 32),
                          bottom: context.s(compact ? 16 : 32),
                          child: Material(
                            color: AppColors.folderCardSurface,
                            borderRadius: BorderRadius.circular(context.s(16)),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                context.s(16),
                              ),
                              onTap: context.read<VideoCubit>().cycleAspectMode,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: context.s(16),
                                  vertical: context.s(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.aspect_ratio,
                                      color: AppColors.textPrimary,
                                      size: context.s(22),
                                    ),
                                    SizedBox(width: context.s(8)),
                                    Text(
                                      'Video: ${state.aspectMode.label}',
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: context.fs(14),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: context.s(compact ? 16 : 32),
                          top: context.s(compact ? 28 : 47),
                          right: context.s(compact ? 130 : 240),
                          child: Text(
                            video?.title ?? 'Video Playback',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: context.fs(compact ? 18 : 22),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Positioned(
                          right: context.s(compact ? 16 : 32),
                          top: context.s(compact ? 16 : 32),
                          child: Material(
                            color: AppColors.folderCardSurface,
                            borderRadius: BorderRadius.circular(context.s(16)),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                context.s(16),
                              ),
                              onTap: () => Navigator.of(context).maybePop(),
                              child: Container(
                                height: context.tap(56),
                                padding: EdgeInsets.symmetric(
                                  horizontal: context.s(16),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SvgIcon(
                                      AppAssets.vpExitFullscreen,
                                      size: 24,
                                    ),
                                    SizedBox(width: context.s(12)),
                                    Text(
                                      compact ? 'Exit' : 'Exit fullscreen',
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: context.fs(14),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
            if (showLiveVideo && state.isUsingPlatformView) {
              return playerStack;
            }
            return ClipRRect(
              borderRadius: BorderRadius.circular(context.s(24)),
              child: playerStack,
            );
          },
        ),
      ),
    );
  }
}
