import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/widgets/svg_icon.dart';

enum MediaArtworkType { music, video, bluetooth }

class MediaArtworkWidget extends StatelessWidget {
  final String? filePath;
  final Uint8List? bytes;
  final MediaArtworkType type;
  final String? titleSeed;
  final BorderRadius? borderRadius;
  final double? width;
  final double? height;

  const MediaArtworkWidget({
    super.key,
    this.filePath,
    this.bytes,
    this.type = MediaArtworkType.music,
    this.titleSeed,
    this.borderRadius,
    this.width,
    this.height,
  });

  int _resolveCacheWidth(BuildContext context, double? logicalWidth) {
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.5);
    final base = (logicalWidth != null && logicalWidth.isFinite && logicalWidth > 0)
        ? logicalWidth
        : 260.0;
    return (base * dpr).round().clamp(96, 640);
  }

  @override
  Widget build(BuildContext context) {
    final hasFile = filePath != null && filePath!.isNotEmpty;
    final hasBytes = bytes != null && bytes!.isNotEmpty;

    Widget child;
    if (!hasFile && !hasBytes) {
      child = _GeneratedArtworkPlaceholder(
        type: type,
        titleSeed: titleSeed,
        width: width,
        height: height,
      );
    } else if (width != null && width!.isFinite) {
      child = _buildDecodedImage(
        context,
        cacheWidth: _resolveCacheWidth(context, width),
        hasFile: hasFile,
      );
    } else {
      child = LayoutBuilder(
        builder: (context, constraints) {
          final logicalW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : width;
          return _buildDecodedImage(
            context,
            cacheWidth: _resolveCacheWidth(context, logicalW),
            hasFile: hasFile,
          );
        },
      );
    }

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }

  Widget _buildDecodedImage(
    BuildContext context, {
    required int cacheWidth,
    required bool hasFile,
  }) {
    final fallback = _GeneratedArtworkPlaceholder(
      type: type,
      titleSeed: titleSeed,
      width: width,
      height: height,
    );

    if (hasFile) {
      return Image.file(
        File(filePath!),
        key: ValueKey(filePath),
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) {
          if (bytes != null && bytes!.isNotEmpty) {
            return Image.memory(
              bytes!,
              width: width,
              height: height,
              cacheWidth: cacheWidth,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.low,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => fallback,
            );
          }
          return fallback;
        },
      );
    }

    return Image.memory(
      bytes!,
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class _GeneratedArtworkPlaceholder extends StatelessWidget {
  final MediaArtworkType type;
  final String? titleSeed;
  final double? width;
  final double? height;

  const _GeneratedArtworkPlaceholder({
    required this.type,
    this.titleSeed,
    this.width,
    this.height,
  });

  static const List<(Color, Color)> _palettes = [
    (Color(0xFF2B1C44), Color(0xFF161024)),
    (Color(0xFF242042), Color(0xFF131122)),
    (Color(0xFF331D47), Color(0xFF171024)),
    (Color(0xFF1F2740), Color(0xFF121322)),
  ];

  @override
  Widget build(BuildContext context) {
    final hash = (titleSeed ?? '').codeUnits.fold<int>(
      switch (type) {
        MediaArtworkType.video => 3,
        MediaArtworkType.bluetooth => 7,
        MediaArtworkType.music => 0,
      },
      (acc, c) => (acc * 31 + c) & 0x7fffffff,
    );
    final palette = _palettes[hash % _palettes.length];
    final iconAsset = switch (type) {
      MediaArtworkType.video => AppAssets.cardVideoBadge,
      MediaArtworkType.bluetooth => AppAssets.cardBluetoothBadge,
      MediaArtworkType.music => AppAssets.cardMusicBadge,
    };

    final small = (width != null && width! <= 80) ||
        (height != null && height! <= 80);

    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.$1, palette.$2],
          ),
        ),
        child: Center(
          child: Container(
            width: small ? 32 : 52,
            height: small ? 32 : 52,
            decoration: BoxDecoration(
              color: AppColors.railActivePill.withValues(alpha: 0.55),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: SvgIcon(iconAsset, size: small ? 16 : 26),
          ),
        ),
      ),
    );
  }
}
