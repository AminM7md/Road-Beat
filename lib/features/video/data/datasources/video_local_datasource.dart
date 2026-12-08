import 'dart:io';
import 'dart:isolate';

import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../../../../core/utils/directory_uri_resolver.dart';
import '../../../../core/utils/local_storage_service.dart';
import '../../../../core/utils/system_device_service.dart';
import '../../domin/entities/video_item_entity.dart';

class VideoLocalDataSource {
  final LocalStorageService _storage;
  final SystemDeviceService? systemDevice;
  FcNativeVideoThumbnail? _thumbnailPlugin;

  VideoLocalDataSource(this._storage, {this.systemDevice});

  static const Set<String> _videoExtensions = {
    '.mp4',
    '.mkv',
    '.mov',
    '.avi',
    '.webm',
    '.m4v',
    '.3gp',
    '.ts',
  };

  static const List<String> _sidecarExtensions = [
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
  ];

  Future<void> _requestPermissionsIfNeeded() async {
    await systemDevice?.ensureMediaPermissions();
  }

  Future<List<VideoItemEntity>> scanVideoLibrary() async {
    await _requestPermissionsIfNeeded();

    final videosByKey = <String, VideoItemEntity>{};
    final useNativeAndroidScanner =
        Platform.isAndroid && (systemDevice?.enablePlatformChannel ?? false);

    // 1. Unified native Android USB + MediaStore background scanner (zero UI isolate I/O!)
    if (useNativeAndroidScanner) {
      final nativeEntries =
          await systemDevice?.scanNativeMedia(isVideo: true) ?? const [];
      for (final entry in nativeEntries) {
        final key = (entry.path != null && entry.path!.isNotEmpty)
            ? p.normalize(entry.path!)
            : entry.uri;
        if (videosByKey.containsKey(key)) continue;
        videosByKey[key] = _fromNativeEntry(entry);
      }
    }

    // 2. Background Isolate scan for manually imported folders, desktop dirs, or test USB dirs
    final savedPaths = List<String>.from(_storage.savedVideoPaths);
    final usbStatus = await systemDevice?.getUsbStatus();
    final usbPaths = (!useNativeAndroidScanner &&
            usbStatus != null &&
            usbStatus.isConnected)
        ? List<String>.from(usbStatus.usbPaths)
        : const <String>[];
    final defaultDirs = useNativeAndroidScanner
        ? const <String>[]
        : _defaultVideoDirectories();

    if (savedPaths.isNotEmpty || usbPaths.isNotEmpty || defaultDirs.isNotEmpty) {
      final scanned = await Isolate.run(
        () => _scanFilesystemInIsolate(
          savedPaths: savedPaths,
          usbPaths: usbPaths,
          defaultDirs: defaultDirs,
        ),
      );

      for (final video in scanned) {
        final key = p.normalize(video.filePath);
        if (videosByKey.containsKey(key)) continue;
        if (!Platform.isAndroid && video.thumbnailPath == null) {
          final extractedPath = await _extractDesktopThumbnailToCache(
            video.filePath,
          );
          videosByKey[key] = video.copyWith(
            thumbnailPath: extractedPath,
            thumbnailChecked: true,
          );
        } else {
          videosByKey[key] = video;
        }
      }
    }

    return videosByKey.values.toList(growable: false);
  }

  VideoItemEntity _fromNativeEntry(NativeMediaEntry entry) {
    return VideoItemEntity(
      id: entry.id,
      filePath: entry.uri,
      mediaStoreUri: entry.mediaStoreUri,
      title: entry.title,
      folderName: entry.folderName,
      folderPath: entry.folderPath.isNotEmpty
          ? entry.folderPath
          : '/usb/${entry.folderName}',
      duration: Duration(milliseconds: entry.durationMs),
      format: entry.extension.isNotEmpty ? entry.extension : 'MP4',
      resolutionLabel: entry.resolutionLabel ?? 'HD',
      thumbnailPath: entry.cachedThumbPath,
      thumbnailChecked: entry.artworkChecked,
      isFromUsb: entry.fromUsb,
      storageLabel: entry.storageLabel,
    );
  }

  Future<String?> _extractDesktopThumbnailToCache(String videoPath) async {
    try {
      final thumbDir = Directory(
        p.join(Directory.systemTemp.path, 'road_beat_video_thumbs'),
      );
      if (!thumbDir.existsSync()) {
        thumbDir.createSync(recursive: true);
      }
      final hash = videoPath.codeUnits
          .fold<int>(19, (acc, c) => (acc * 37 + c) & 0x7fffffff)
          .toRadixString(16);
      final outPath = p.join(thumbDir.path, '$hash.jpg');
      final outFile = File(outPath);
      if (outFile.existsSync() && outFile.lengthSync() > 0) {
        return outPath;
      }
      final plugin = _thumbnailPlugin ??= FcNativeVideoThumbnail();
      final saved = await plugin.saveThumbnailToFile(
        srcFile: videoPath,
        destFile: outPath,
        width: 480,
        height: 270,
        format: 'jpeg',
        quality: 82,
      );
      if (saved && outFile.existsSync() && outFile.lengthSync() > 0) {
        return outPath;
      }
    } catch (_) {}
    return null;
  }

  Future<List<VideoItemEntity>> pickVideoFiles() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'mp4',
        'mkv',
        'mov',
        'avi',
        'webm',
        'm4v',
        '3gp',
        'ts',
      ],
    );
    if (files.isEmpty) {
      return scanVideoLibrary();
    }

    final saved = List<String>.from(_storage.savedVideoPaths);
    for (final f in files) {
      if (f.path != null && f.path!.isNotEmpty) {
        saved.add(f.path!);
      }
    }
    await _storage.setSavedVideoPaths(saved.toSet().toList());
    return scanVideoLibrary();
  }

  Future<List<VideoItemEntity>> pickVideoFolder() async {
    final uri = await FilePicker.pickDirectory();
    final folderPath = resolvePickedDirectoryUri(uri);
    if (folderPath == null || folderPath.isEmpty) {
      return scanVideoLibrary();
    }

    final saved = <String>{..._storage.savedVideoPaths, folderPath}.toList();
    await _storage.setSavedVideoPaths(saved);
    return scanVideoLibrary();
  }

  static List<String> _defaultVideoDirectories() {
    final dirs = <String>[];
    if (Platform.isAndroid) {
      dirs.addAll(const [
        '/storage/emulated/0/Movies',
        '/storage/emulated/0/DCIM/Camera',
        '/storage/emulated/0/Download',
      ]);
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'];
      if (home != null && home.isNotEmpty) {
        dirs.add(p.join(home, 'Videos'));
      }
    } else if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        dirs.add(p.join(home, 'Movies'));
        dirs.add(p.join(home, 'Videos'));
      }
    }
    return dirs;
  }

  static List<VideoItemEntity> _scanFilesystemInIsolate({
    required List<String> savedPaths,
    required List<String> usbPaths,
    required List<String> defaultDirs,
  }) {
    final results = <String, VideoItemEntity>{};

    final usbCandidates = <String>{};
    for (final usbPath in usbPaths) {
      _collectVideoFilesSync(usbPath, usbCandidates, maxDepth: 6);
    }
    for (final filePath in usbCandidates) {
      final normalized = p.normalize(filePath);
      if (results.containsKey(normalized)) continue;
      final file = File(normalized);
      if (!file.existsSync()) continue;
      results[normalized] = _parseVideoFileSync(file, fromUsb: true);
    }

    final localCandidates = <String>{};
    for (final saved in savedPaths) {
      _collectVideoFilesSync(saved, localCandidates, maxDepth: 5);
    }
    for (final dirPath in defaultDirs) {
      _collectVideoFilesSync(dirPath, localCandidates, maxDepth: 3);
    }
    for (final filePath in localCandidates) {
      final normalized = p.normalize(filePath);
      if (results.containsKey(normalized)) continue;
      final file = File(normalized);
      if (!file.existsSync()) continue;
      final fromUsb = usbPaths.any((u) => normalized.startsWith(p.normalize(u)));
      results[normalized] = _parseVideoFileSync(file, fromUsb: fromUsb);
    }

    return results.values.toList(growable: false);
  }

  static void _collectVideoFilesSync(
    String targetPath,
    Set<String> out, {
    int maxDepth = 4,
    int currentDepth = 0,
  }) {
    if (currentDepth > maxDepth) return;
    try {
      final type = FileSystemEntity.typeSync(targetPath, followLinks: false);
      if (type == FileSystemEntityType.file) {
        if (_videoExtensions.contains(p.extension(targetPath).toLowerCase())) {
          out.add(p.normalize(targetPath));
        }
        return;
      }
      if (type == FileSystemEntityType.directory) {
        final dir = Directory(targetPath);
        for (final entity in dir.listSync(followLinks: false)) {
          if (entity is File) {
            if (_videoExtensions.contains(p.extension(entity.path).toLowerCase())) {
              out.add(p.normalize(entity.path));
            }
          } else if (entity is Directory && currentDepth < maxDepth) {
            final base = p.basename(entity.path);
            if (!base.startsWith('.')) {
              _collectVideoFilesSync(
                entity.path,
                out,
                maxDepth: maxDepth,
                currentDepth: currentDepth + 1,
              );
            }
          }
        }
      }
    } catch (_) {}
  }

  static String? _findSidecarImage(File mediaFile) {
    final dir = mediaFile.parent;
    final base = p.basenameWithoutExtension(mediaFile.path);
    for (final ext in _sidecarExtensions) {
      final candidate = File(p.join(dir.path, '$base$ext'));
      if (candidate.existsSync()) {
        return candidate.path;
      }
    }
    return null;
  }

  static VideoItemEntity _parseVideoFileSync(
    File file, {
    required bool fromUsb,
  }) {
    final ext = p.extension(file.path).replaceFirst('.', '').toUpperCase();
    final title = p.basenameWithoutExtension(file.path);
    final parentPath = p.dirname(file.path);
    final parentName = p.basename(parentPath).isEmpty
        ? (fromUsb ? 'USB Videos' : 'Videos')
        : p.basename(parentPath);
    final sidecar = _findSidecarImage(file);

    return VideoItemEntity(
      id: file.path,
      filePath: file.path,
      title: title,
      folderName: parentName,
      folderPath: parentPath,
      duration: Duration.zero,
      format: ext.isEmpty ? 'MP4' : ext,
      resolutionLabel: 'HD',
      thumbnailPath: sidecar,
      thumbnailChecked: sidecar != null,
      isFromUsb: fromUsb,
      storageLabel: fromUsb ? 'External USB' : 'On Device',
    );
  }
}
