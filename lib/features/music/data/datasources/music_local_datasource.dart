import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../../../../core/utils/directory_uri_resolver.dart';
import '../../../../core/utils/local_storage_service.dart';
import '../../../../core/utils/system_device_service.dart';
import '../../domin/entities/music_track_entity.dart';

class MusicLocalDataSource {
  final LocalStorageService _storage;
  final SystemDeviceService? systemDevice;

  const MusicLocalDataSource(this._storage, {this.systemDevice});

  static const Set<String> _audioExtensions = {
    '.mp3',
    '.flac',
    '.wav',
    '.m4a',
    '.aac',
    '.ogg',
    '.opus',
    '.wma',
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

  Future<List<MusicTrackEntity>> scanAudioLibrary() async {
    await _requestPermissionsIfNeeded();

    final tracksByKey = <String, MusicTrackEntity>{};
    final useNativeAndroidScanner =
        Platform.isAndroid && (systemDevice?.enablePlatformChannel ?? false);

    // 1. Unified native Android USB + MediaStore background scanner (zero UI isolate I/O!)
    if (useNativeAndroidScanner) {
      final nativeEntries =
          await systemDevice?.scanNativeMedia(isVideo: false) ?? const [];
      for (final entry in nativeEntries) {
        final key = (entry.path != null && entry.path!.isNotEmpty)
            ? p.normalize(entry.path!)
            : entry.uri;
        if (tracksByKey.containsKey(key)) continue;
        tracksByKey[key] = _fromNativeEntry(entry);
      }
    }

    // 2. Background Isolate scan for manually imported folders, desktop dirs, or test USB dirs
    final savedPaths = List<String>.from(_storage.savedAudioPaths);
    final usbStatus = await systemDevice?.getUsbStatus();
    final usbPaths = (!useNativeAndroidScanner &&
            usbStatus != null &&
            usbStatus.isConnected)
        ? List<String>.from(usbStatus.usbPaths)
        : const <String>[];
    final defaultDirs = useNativeAndroidScanner
        ? const <String>[]
        : _defaultMusicDirectories();

    if (savedPaths.isNotEmpty || usbPaths.isNotEmpty || defaultDirs.isNotEmpty) {
      final isAndroid = Platform.isAndroid;
      final scanned = await Isolate.run(
        () => _scanFilesystemInIsolate(
          savedPaths: savedPaths,
          usbPaths: usbPaths,
          defaultDirs: defaultDirs,
          isAndroid: isAndroid,
        ),
      );
      for (final track in scanned) {
        final key = p.normalize(track.filePath);
        tracksByKey.putIfAbsent(key, () => track);
      }
    }

    return tracksByKey.values.toList(growable: false);
  }

  MusicTrackEntity _fromNativeEntry(NativeMediaEntry entry) {
    final ext = entry.extension.isNotEmpty ? entry.extension : 'AUDIO';
    final isLossless = ext == 'FLAC' || ext == 'WAV';
    return MusicTrackEntity(
      id: entry.id,
      filePath: entry.uri,
      mediaStoreUri: entry.mediaStoreUri,
      title: entry.title,
      artist: entry.artist ?? 'Unknown Artist',
      album: entry.album ?? entry.folderName,
      year: entry.year,
      folderName: entry.folderName,
      folderPath: entry.folderPath.isNotEmpty
          ? entry.folderPath
          : '/usb/${entry.folderName}',
      duration: Duration(milliseconds: entry.durationMs),
      formatLabel:
          '$ext  ·  ${isLossless ? 'LOSSLESS' : (entry.fromUsb ? 'USB AUDIO' : 'ON DEVICE')}',
      artworkPath: entry.cachedThumbPath,
      artworkChecked: entry.artworkChecked,
      isFromUsb: entry.fromUsb,
      storageLabel: entry.storageLabel,
    );
  }

  Future<List<MusicTrackEntity>> pickAudioFiles() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'mp3',
        'flac',
        'wav',
        'm4a',
        'aac',
        'ogg',
        'opus',
      ],
    );
    if (files.isEmpty) {
      return scanAudioLibrary();
    }

    final saved = List<String>.from(_storage.savedAudioPaths);
    for (final f in files) {
      if (f.path != null && f.path!.isNotEmpty) {
        saved.add(f.path!);
      }
    }
    await _storage.setSavedAudioPaths(saved.toSet().toList());
    return scanAudioLibrary();
  }

  Future<List<MusicTrackEntity>> pickAudioFolder() async {
    final uri = await FilePicker.pickDirectory();
    final folderPath = resolvePickedDirectoryUri(uri);
    if (folderPath == null || folderPath.isEmpty) {
      return scanAudioLibrary();
    }

    final saved = <String>{..._storage.savedAudioPaths, folderPath}.toList();
    await _storage.setSavedAudioPaths(saved);
    return scanAudioLibrary();
  }

  static List<String> _defaultMusicDirectories() {
    final dirs = <String>[];
    if (Platform.isAndroid) {
      dirs.addAll(const [
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Download',
        '/storage/emulated/0/Podcasts',
      ]);
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'];
      if (home != null && home.isNotEmpty) {
        dirs.add(p.join(home, 'Music'));
      }
    } else if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        dirs.add(p.join(home, 'Music'));
      }
    }
    return dirs;
  }

  static List<MusicTrackEntity> _scanFilesystemInIsolate({
    required List<String> savedPaths,
    required List<String> usbPaths,
    required List<String> defaultDirs,
    required bool isAndroid,
  }) {
    final results = <String, MusicTrackEntity>{};
    final thumbCacheDir = Directory(
      p.join(Directory.systemTemp.path, 'road_beat_audio_thumbs'),
    );

    final usbCandidates = <String>{};
    for (final usbPath in usbPaths) {
      _collectAudioFilesSync(usbPath, usbCandidates, maxDepth: 6);
    }
    for (final filePath in usbCandidates) {
      final normalized = p.normalize(filePath);
      if (results.containsKey(normalized)) continue;
      final file = File(normalized);
      if (!file.existsSync()) continue;
      results[normalized] = _parseAudioFileSync(
        file,
        fromUsb: true,
        isAndroid: isAndroid,
        thumbCacheDir: thumbCacheDir,
      );
    }

    final localCandidates = <String>{};
    for (final saved in savedPaths) {
      _collectAudioFilesSync(saved, localCandidates, maxDepth: 5);
    }
    for (final dirPath in defaultDirs) {
      _collectAudioFilesSync(dirPath, localCandidates, maxDepth: 3);
    }
    for (final filePath in localCandidates) {
      final normalized = p.normalize(filePath);
      if (results.containsKey(normalized)) continue;
      final file = File(normalized);
      if (!file.existsSync()) continue;
      final fromUsb = usbPaths.any((u) => normalized.startsWith(p.normalize(u)));
      results[normalized] = _parseAudioFileSync(
        file,
        fromUsb: fromUsb,
        isAndroid: isAndroid,
        thumbCacheDir: thumbCacheDir,
      );
    }

    return results.values.toList(growable: false);
  }

  static void _collectAudioFilesSync(
    String targetPath,
    Set<String> out, {
    int maxDepth = 4,
    int currentDepth = 0,
  }) {
    if (currentDepth > maxDepth) return;
    try {
      final type = FileSystemEntity.typeSync(targetPath, followLinks: false);
      if (type == FileSystemEntityType.file) {
        if (_audioExtensions.contains(p.extension(targetPath).toLowerCase())) {
          out.add(p.normalize(targetPath));
        }
        return;
      }
      if (type == FileSystemEntityType.directory) {
        final dir = Directory(targetPath);
        for (final entity in dir.listSync(followLinks: false)) {
          if (entity is File) {
            if (_audioExtensions.contains(p.extension(entity.path).toLowerCase())) {
              out.add(p.normalize(entity.path));
            }
          } else if (entity is Directory && currentDepth < maxDepth) {
            final base = p.basename(entity.path);
            if (!base.startsWith('.')) {
              _collectAudioFilesSync(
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

  static MusicTrackEntity _parseAudioFileSync(
    File file, {
    required bool fromUsb,
    required bool isAndroid,
    required Directory thumbCacheDir,
  }) {
    final ext = p.extension(file.path).replaceFirst('.', '').toUpperCase();
    final rawName = p.basenameWithoutExtension(file.path);
    final parentPath = p.dirname(file.path);
    final parentName = p.basename(parentPath).isEmpty
        ? (fromUsb ? 'USB Music' : 'Music')
        : p.basename(parentPath);

    String title = rawName;
    String artist = 'Unknown Artist';
    String album = parentName;
    Duration duration = Duration.zero;
    int? year;
    String? artworkPath;
    int? bitrate;

    if (rawName.contains(' - ')) {
      final parts = rawName.split(' - ');
      artist = parts.first.trim();
      title = parts.sublist(1).join(' - ').trim();
    }

    if (!isAndroid) {
      try {
        final hash = file.path.codeUnits
            .fold<int>(17, (acc, c) => (acc * 37 + c) & 0x7fffffff)
            .toRadixString(16);
        final cachedCoverFile = File(p.join(thumbCacheDir.path, '$hash.img'));
        final hasCachedCover =
            cachedCoverFile.existsSync() && cachedCoverFile.lengthSync() > 0;

        final meta = readMetadata(file, getImage: !hasCachedCover);
        if (meta.title != null && meta.title!.trim().isNotEmpty) {
          title = meta.title!.trim();
        }
        if (meta.artist != null && meta.artist!.trim().isNotEmpty) {
          artist = meta.artist!.trim();
        }
        if (meta.album != null && meta.album!.trim().isNotEmpty) {
          album = meta.album!.trim();
        }
        if (meta.duration != null && meta.duration! > Duration.zero) {
          duration = meta.duration!;
        }
        if (meta.year != null && meta.year!.year > 1900) {
          year = meta.year!.year;
        }
        bitrate = meta.bitrate;

        if (hasCachedCover) {
          artworkPath = cachedCoverFile.path;
        } else if (meta.pictures.isNotEmpty &&
            meta.pictures.first.bytes.isNotEmpty) {
          thumbCacheDir.createSync(recursive: true);
          cachedCoverFile.writeAsBytesSync(meta.pictures.first.bytes);
          artworkPath = cachedCoverFile.path;
        }
      } catch (_) {}
      artworkPath ??= _findSidecarImage(file);
    }

    final isLossless = ext == 'FLAC' || ext == 'WAV';
    final qualitySuffix = isLossless
        ? 'LOSSLESS'
        : (bitrate != null && bitrate > 0
            ? '${(bitrate / 1000).round()} KBPS'
            : (fromUsb ? 'USB AUDIO' : 'LOCAL AUDIO'));

    return MusicTrackEntity(
      id: file.path,
      filePath: file.path,
      title: title,
      artist: artist,
      album: album,
      folderName: parentName,
      folderPath: parentPath,
      duration: duration,
      formatLabel: '$ext  ·  $qualitySuffix',
      year: year,
      artworkPath: artworkPath,
      artworkChecked: !isAndroid,
      isFromUsb: fromUsb,
      storageLabel: fromUsb ? 'External USB' : 'On Device',
    );
  }
}
