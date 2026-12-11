import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/app_icon_button.dart';
import '../../../../core/widgets/svg_icon.dart';
import '../../../home/presentation/widgets/interactive_progress_bar.dart';
import '../../../home/presentation/widgets/media_artwork_widget.dart';
import '../../../music/presentation/view model/music_cubit.dart';
import '../../../music/presentation/widgets/music_cards.dart';
import '../../../video/presentation/view model/video_cubit.dart';
import '../view model/bluetooth_cubit.dart';
import '../view model/bluetooth_state.dart';

void _showBluetoothDevicesDialog(BuildContext context) {
  final btCubit = context.read<BluetoothCubit>();
  btCubit.refreshStatus();

  showDialog<void>(
    context: context,
    builder: (dialogContext) => BlocProvider<BluetoothCubit>.value(
      value: btCubit,
      child: BlocBuilder<BluetoothCubit, BluetoothState>(
        builder: (context, state) {
          final devices = state.pairedDevices;
          return AlertDialog(
            backgroundColor: AppColors.folderCardSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                const SvgIcon(AppAssets.navBluetoothActive, size: 22),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Bluetooth Phones',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (state.isConnecting)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  ),
              ],
            ),
            content: SizedBox(
              width: 380,
              child: !state.hasPermission
                  ? const Text(
                      'Allow Bluetooth permission so Road Beat can connect to your paired phone and read track artwork.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    )
                  : devices.isEmpty
                  ? const Text(
                      'No paired phones found yet. Open Bluetooth Settings to pair your phone with the car screen.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: devices.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final dev = devices[i];
                          return Material(
                            color: dev.isConnected
                                ? AppColors.railActivePill
                                : AppColors.mediaCardSurface,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                btCubit.connectDevice(dev.address);
                                Navigator.of(dialogContext).pop();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    SvgIcon(
                                      dev.isConnected
                                          ? AppAssets.navBluetoothActive
                                          : AppAssets.navBluetoothInactive,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            dev.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: AppColors.textPrimary,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            dev.isConnected
                                                ? 'Connected · A2DP Audio'
                                                : 'Tap to connect',
                                            style: TextStyle(
                                              color: dev.isConnected
                                                  ? AppColors.accent
                                                  : AppColors.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      dev.isConnected
                                          ? Icons.check_circle_rounded
                                          : Icons.chevron_right_rounded,
                                      color: dev.isConnected
                                          ? AppColors.accent
                                          : AppColors.textSecondary,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
            actions: [
              if (!state.hasPermission)
                FilledButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    btCubit.requestPermissions();
                  },
                  child: const Text('Allow Bluetooth'),
                ),
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  btCubit.openBluetoothSettings();
                },
                child: const Text('Pair / Settings'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class BluetoothView extends StatelessWidget {
  const BluetoothView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BluetoothCubit, BluetoothState>(
      builder: (context, state) {
        final compact = context.isCompact;
        final artwork = RepaintBoundary(
          child: _BluetoothMusicLine(isPlaying: state.isPlaying),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _BluetoothHeader(state: state),
            SizedBox(
              height: context.s(
                compact
                    ? 14
                    : (MediaQuery.sizeOf(context).height < 460 ? 10 : 22),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compactLayout = context.isCompact;
                  final landscape =
                      constraints.maxWidth > constraints.maxHeight;
                  final dense = constraints.maxHeight < context.s(400);

                  if (compactLayout && !landscape) {
                    return Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: AspectRatio(aspectRatio: 1, child: artwork),
                          ),
                        ),
                        SizedBox(height: context.s(dense ? 8 : 16)),
                        _BluetoothInfoPanel(
                          state: state,
                          compact: true,
                          dense: dense,
                        ),
                      ],
                    );
                  }

                  final narrowWide = constraints.maxWidth < context.s(820);
                  return Row(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.39,
                        ),
                        child: Center(
                          child: AspectRatio(aspectRatio: 1, child: artwork),
                        ),
                      ),
                      SizedBox(width: context.s(narrowWide ? 20 : 38)),
                      Expanded(
                        child: _BluetoothInfoPanel(
                          state: state,
                          compact: compactLayout,
                          dense: dense,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BluetoothMusicLine extends StatefulWidget {
  const _BluetoothMusicLine({required this.isPlaying});

  final bool isPlaying;

  @override
  State<_BluetoothMusicLine> createState() => _BluetoothMusicLineState();
}

class _BluetoothMusicLineState extends State<_BluetoothMusicLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    if (widget.isPlaying) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _BluetoothMusicLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(context.s(22)),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF171B31), Color(0xFF10111D), Color(0xFF21152D)],
          ),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _BluetoothLinePainter(
              phase: _controller.value * 2 * math.pi,
              active: widget.isPlaying,
              color: AppColors.accent,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _BluetoothLinePainter extends CustomPainter {
  const _BluetoothLinePainter({
    required this.phase,
    required this.active,
    required this.color,
  });

  final double phase;
  final bool active;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final amplitude = size.height * (active ? 0.23 : 0.07);
    final path = Path();
    for (var i = 0; i <= 72; i++) {
      final x = size.width * i / 72;
      final t = i / 72 * 2 * math.pi;
      final envelope = 0.35 + 0.65 * math.sin(t / 2).abs();
      final y = centerY + amplitude * envelope *
          (0.62 * math.sin(t * 3 - phase) + 0.28 * math.sin(t * 7 + phase * 1.4));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: active ? 0.95 : 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide * 0.006
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final centerPaint = Paint()..color = Colors.white.withValues(alpha: 0.06);
    canvas.drawLine(Offset(0, centerY), Offset(size.width, centerY), centerPaint);
  }

  @override
  bool shouldRepaint(covariant _BluetoothLinePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.active != active ||
      oldDelegate.color != color;
}

class _BluetoothHeader extends StatelessWidget {
  const _BluetoothHeader({required this.state});

  final BluetoothState state;

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final btCubit = context.read<BluetoothCubit>();
    final statusLabel = state.isConnected
        ? state.connectedDeviceLabel
        : (state.enabled ? 'No phone connected' : 'Bluetooth');

    Widget actionPill({
      required String label,
      required IconData icon,
      required VoidCallback onTap,
      bool highlighted = false,
    }) {
      return Material(
        color: highlighted
            ? AppColors.railActivePill
            : AppColors.folderCardSurface,
        borderRadius: BorderRadius.circular(context.s(14)),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.s(14)),
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: context.tap(40)),
            padding: EdgeInsets.symmetric(
              horizontal: context.s(compact ? 11 : 14),
              vertical: context.s(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: context.s(16),
                  color: highlighted ? AppColors.accent : AppColors.textPrimary,
                ),
                SizedBox(width: context.s(6)),
                Text(
                  label,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: context.fs(compact ? 11.5 : 12.5),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        Container(
          width: context.s(compact ? 42 : 48),
          height: context.s(compact ? 42 : 48),
          decoration: BoxDecoration(
            color: state.isConnected
                ? AppColors.railActivePill
                : AppColors.backButtonSurface,
            borderRadius: BorderRadius.circular(context.s(15)),
          ),
          alignment: Alignment.center,
          child: SvgIcon(
            state.isConnected
                ? AppAssets.navBluetoothActive
                : AppAssets.navBluetoothInactive,
            size: 22,
          ),
        ),
        SizedBox(width: context.s(14)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'BLUETOOTH AUDIO',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textNowPlayingLabel,
                  fontSize: context.fs(12.5),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
              SizedBox(height: context.s(2)),
              Text(
                statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: state.isConnected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  fontSize: context.fs(compact ? 13.5 : 15),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (state.isConnected && !state.notificationAccess && !compact) ...[
          actionPill(
            label: 'Cover Art Access',
            icon: Icons.image_outlined,
            highlighted: true,
            onTap: btCubit.openMediaAccessSettings,
          ),
          SizedBox(width: context.s(10)),
        ],
        actionPill(
          label: compact
              ? 'Phones'
              : 'Phones (${state.pairedDevices.length})',
          icon: Icons.smartphone_rounded,
          highlighted: state.isConnected,
          onTap: () => _showBluetoothDevicesDialog(context),
        ),
        SizedBox(width: context.s(8)),
        actionPill(
          label: compact ? 'Pair' : 'Pair New',
          icon: Icons.settings_bluetooth_rounded,
          onTap: btCubit.openBluetoothSettings,
        ),
      ],
    );
  }
}

class _BluetoothInfoPanel extends StatelessWidget {
  const _BluetoothInfoPanel({
    required this.state,
    required this.compact,
    this.dense = false,
  });

  final BluetoothState state;
  final bool compact;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<BluetoothCubit>();
    final titleRow = Row(
      children: [
        Expanded(
          child: Text(
            state.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textBright,
              fontSize: context.fs(
                dense ? (compact ? 20 : 28) : (compact ? 25 : 40),
              ),
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ),
        SizedBox(width: context.s(12)),
        EqualizerBarsWidget(isPlaying: state.isPlaying),
      ],
    );

    final artist = Text(
      state.displayArtist,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: AppColors.textArtist,
        fontSize: context.fs(dense ? 15 : (compact ? 17 : 23)),
        fontWeight: FontWeight.w500,
      ),
    );

    final album = Text(
      state.displayAlbum,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: AppColors.textAlbumMeta,
        fontSize: context.fs(dense ? 11 : (compact ? 13 : 15)),
      ),
    );

    void seekTo(double fraction) {
      final totalMs = state.duration.inMilliseconds;
      if (totalMs > 0) {
        cubit.seek(Duration(milliseconds: (totalMs * fraction).round()));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Wrap(
          spacing: context.s(8),
          runSpacing: context.s(6),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              height: context.s(dense ? 22 : 29),
              padding: EdgeInsets.symmetric(horizontal: context.s(14)),
              decoration: BoxDecoration(
                color: AppColors.qualityPillSurface,
                borderRadius: BorderRadius.circular(context.s(14)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      state.qualityBadgeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textQuality,
                        fontSize: context.fs(10),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (state.isConnected && !state.notificationAccess && compact)
              InkWell(
                borderRadius: BorderRadius.circular(context.s(14)),
                onTap: cubit.openMediaAccessSettings,
                child: Container(
                  height: context.s(dense ? 22 : 29),
                  padding: EdgeInsets.symmetric(horizontal: context.s(12)),
                  decoration: BoxDecoration(
                    color: AppColors.railActivePill,
                    borderRadius: BorderRadius.circular(context.s(14)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.image_outlined,
                        size: context.s(13),
                        color: AppColors.accent,
                      ),
                      SizedBox(width: context.s(5)),
                      Text(
                        'Allow Cover Art',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: context.fs(10),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: context.s(dense ? 6 : (compact ? 12 : 16))),
        if (compact) ...[
          titleRow,
          SizedBox(height: context.s(6)),
          artist,
          SizedBox(height: context.s(6)),
          album,
          SizedBox(height: context.s(14)),
        ] else
          Expanded(
            child: LayoutBuilder(
              builder: (context, metaBox) => Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: metaBox.maxWidth > 0 ? metaBox.maxWidth : 1,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleRow,
                        SizedBox(height: context.s(dense ? 4 : 8)),
                        artist,
                        SizedBox(height: context.s(dense ? 4 : 8)),
                        album,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        InteractiveProgressBar(
          progress: state.progressFraction,
          trackHeight: dense ? 4 : 6,
          hitHeight: dense ? 22 : 36,
          trackColor: AppColors.seekTrack,
          activeColor: AppColors.accentButton,
          thumbColor: AppColors.seekThumb,
          thumbSize: dense ? 12 : 16,
          onChanged: state.duration > Duration.zero ? seekTo : null,
        ),
        Row(
          children: [
            Text(
              state.duration > Duration.zero
                  ? formatDurationClock(state.position, padMinutes: true)
                  : '--:--',
              style: TextStyle(
                color: AppColors.textTime,
                fontSize: context.fs(dense ? 11 : 13),
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            Text(
              state.duration > Duration.zero
                  ? formatDurationClock(state.duration, padMinutes: true)
                  : '--:--',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: context.fs(dense ? 11 : 13),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        SizedBox(height: context.s(dense ? 6 : 12)),
        LayoutBuilder(
          builder: (context, constraints) {
            final tightButtons =
                dense || compact || constraints.maxWidth < context.s(380);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppIconButton(
                  asset: AppAssets.npPrev,
                  iconSize: dense ? 18 : (tightButtons ? 22 : 28),
                  size: dense ? 40 : (tightButtons ? 48 : 68),
                  width: dense ? 44 : (tightButtons ? 52 : 76),
                  cornerRadius: dense ? 20 : (tightButtons ? 24 : 34),
                  onTap: cubit.playPrevious,
                ),
                AppIconButton(
                  asset: state.isPlaying
                      ? AppAssets.npPause
                      : AppAssets.trackPlayDark,
                  iconSize: dense ? 20 : (tightButtons ? 24 : 28),
                  size: dense ? 48 : (tightButtons ? 60 : 88),
                  background: AppColors.accentButton,
                  onTap: () async {
                    await context.read<MusicCubit>().suspendForBluetooth();
                    if (!context.mounted) return;
                    await context.read<VideoCubit>().suspendForBluetooth();
                    if (!context.mounted) return;
                    await cubit.togglePlayPause();
                  },
                ),
                AppIconButton(
                  asset: AppAssets.npNext,
                  iconSize: dense ? 18 : (tightButtons ? 22 : 28),
                  size: dense ? 40 : (tightButtons ? 48 : 68),
                  width: dense ? 44 : (tightButtons ? 52 : 76),
                  cornerRadius: dense ? 20 : (tightButtons ? 24 : 34),
                  onTap: cubit.playNext,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class BluetoothPlayingDock extends StatelessWidget {
  const BluetoothPlayingDock({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: BlocBuilder<BluetoothCubit, BluetoothState>(
        buildWhen: (prev, curr) =>
            prev.isConnected != curr.isConnected ||
            prev.deviceName != curr.deviceName ||
            prev.artworkPath != curr.artworkPath ||
            prev.isPlaying != curr.isPlaying ||
            prev.volume != curr.volume ||
            prev.isMuted != curr.isMuted,
        builder: (context, state) => context.isCompact
            ? _CompactBluetoothDock(state: state)
            : _WideBluetoothDock(state: state),
      ),
    );
  }
}

class _ConnectedPhoneBlock extends StatelessWidget {
  const _ConnectedPhoneBlock({required this.state, required this.compact});

  final BluetoothState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final art = MediaArtworkWidget(
      filePath: state.artworkPath,
      type: MediaArtworkType.bluetooth,
      titleSeed: state.connectedDeviceLabel,
      width: context.s(compact ? 48 : 64),
      height: context.s(compact ? 48 : 64),
      borderRadius: BorderRadius.circular(context.s(12)),
    );

    final titles = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compact)
          Text(
            'PHONE SOURCE',
            style: TextStyle(
              color: AppColors.textUpNextLabel,
              fontSize: context.fs(10),
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        Text(
          state.isConnected
              ? state.connectedDeviceLabel
              : 'Tap to connect phone',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textQueueTitle,
            fontSize: context.fs(compact ? 15 : 18),
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: context.s(3)),
        Text(
          state.isConnected
              ? (state.isPlaying
                    ? 'Direct A2DP audio active · Tap to switch'
                    : 'Connected · Ready for phone audio')
              : 'Select a paired phone or pair a new device',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: context.fs(compact ? 12 : 13.5),
          ),
        ),
      ],
    );

    return InkWell(
      borderRadius: BorderRadius.circular(context.s(14)),
      onTap: () => _showBluetoothDevicesDialog(context),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: context.s(8)),
        child: Row(
          children: [
            if (!compact) ...[
              Text(
                'PHONE SOURCE',
                style: TextStyle(
                  color: AppColors.textUpNextLabel,
                  fontSize: context.fs(11),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              SizedBox(width: context.s(24)),
            ],
            art,
            SizedBox(width: context.s(compact ? 12 : 18)),
            Expanded(child: titles),
          ],
        ),
      ),
    );
  }
}

class _WideBluetoothDock extends StatelessWidget {
  const _WideBluetoothDock({required this.state});

  final BluetoothState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<BluetoothCubit>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final showSlider = constraints.maxWidth / context.s(1) >= 900;

        return Container(
          height: context.s(102),
          padding: EdgeInsets.symmetric(horizontal: context.s(20)),
          decoration: BoxDecoration(
            color: AppColors.dockBackground,
            borderRadius: BorderRadius.circular(context.s(22)),
          ),
          child: Row(
            children: [
              Expanded(
                child: _ConnectedPhoneBlock(state: state, compact: false),
              ),
              SizedBox(width: context.s(12)),
              AppIconButton(
                asset: AppAssets.npVolume,
                size: 56,
                opacity: state.isMuted ? 0.45 : 1.0,
                onTap: cubit.toggleMute,
              ),
              SizedBox(width: context.s(8)),
              AppIconButton(
                asset: AppAssets.npMinus,
                iconSize: 22,
                size: 56,
                background: AppColors.volumeStepSurface,
                onTap: () => cubit.stepVolume(-0.1),
              ),
              if (showSlider) ...[
                SizedBox(width: context.s(18)),
                SizedBox(
                  width: context.s(112),
                  child: InteractiveProgressBar(
                    progress: state.effectiveVolume,
                    trackHeight: 5,
                    hitHeight: 28,
                    trackColor: AppColors.nowPlayingVolumeTrack,
                    activeColor: AppColors.accent,
                    onChanged: cubit.setVolume,
                  ),
                ),
                SizedBox(width: context.s(18)),
              ] else
                SizedBox(width: context.s(8)),
              AppIconButton(
                asset: AppAssets.npPlus,
                iconSize: 22,
                size: 56,
                background: AppColors.volumeStepSurface,
                onTap: () => cubit.stepVolume(0.1),
              ),
              if (showSlider) ...[
                SizedBox(width: context.s(12)),
                Text(
                  'VOL',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: context.fs(11),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CompactBluetoothDock extends StatelessWidget {
  const _CompactBluetoothDock({required this.state});

  final BluetoothState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<BluetoothCubit>();

    return Container(
      padding: EdgeInsets.symmetric(horizontal: context.s(12)),
      decoration: BoxDecoration(
        color: AppColors.dockBackground,
        borderRadius: BorderRadius.circular(context.s(20)),
      ),
      child: Row(
        children: [
          Expanded(child: _ConnectedPhoneBlock(state: state, compact: true)),
          AppIconButton(
            asset: AppAssets.npVolume,
            size: 44,
            opacity: state.isMuted ? 0.45 : 1.0,
            onTap: cubit.toggleMute,
          ),
          AppIconButton(
            asset: AppAssets.npMinus,
            iconSize: 20,
            size: 44,
            background: AppColors.volumeStepSurface,
            onTap: () => cubit.stepVolume(-0.1),
          ),
          SizedBox(width: context.s(6)),
          AppIconButton(
            asset: AppAssets.npPlus,
            iconSize: 20,
            size: 44,
            background: AppColors.volumeStepSurface,
            onTap: () => cubit.stepVolume(0.1),
          ),
        ],
      ),
    );
  }
}
