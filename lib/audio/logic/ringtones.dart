import 'dart:io';
import 'dart:math';

import 'package:clock_app/audio/types/directory_playback_mode.dart';
import 'package:clock_app/common/data/paths.dart';
import 'package:clock_app/common/types/file_item.dart';
import 'package:clock_app/common/utils/list_storage.dart';
import 'package:clock_app/developer/logic/logger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_system_ringtones/flutter_system_ringtones.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart';

const Set<String> _audioExtensions = {
  '.mp3',
  '.wav',
  '.ogg',
  '.flac',
  '.m4a',
  '.aac',
  '.opus',
  '.wma',
  '.amr',
  '.mid',
  '.midi',
  '.aiff',
  '.aif',
  '.oga',
  '.mka',
  '.mp2',
  '.3gp',
  '.weba',
};

final RegExp _naturalSortRegExp = RegExp(r'(\d+|\D+)');

bool isAudioFile(String filePath) {
  final mimeType = lookupMimeType(filePath);
  if (mimeType != null && mimeType.startsWith('audio/')) {
    return true;
  }
  return _audioExtensions.contains(extension(filePath).toLowerCase());
}

int compareNatural(String a, String b) {
  final aMatches =
      _naturalSortRegExp.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final bMatches =
      _naturalSortRegExp.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();

  final minLength = min(aMatches.length, bMatches.length);
  for (int i = 0; i < minLength; i++) {
    final partA = aMatches[i];
    final partB = bMatches[i];
    if (partA == partB) continue;

    final numA = int.tryParse(partA);
    final numB = int.tryParse(partB);
    if (numA != null && numB != null) {
      final numCmp = numA.compareTo(numB);
      if (numCmp != 0) return numCmp;
    }

    return partA.compareTo(partB);
  }
  return aMatches.length.compareTo(bMatches.length);
}

Future<List<File>> getDirectoryAudioFiles(String directoryPath) async {
  final directory = Directory(directoryPath);
  if (!await directory.exists()) {
    return [];
  }

  final List<File> audioFiles = [];
  try {
    await for (final entity
        in directory.list(recursive: true, followLinks: false)) {
      if (entity is File && isAudioFile(entity.path)) {
        audioFiles.add(entity);
      }
    }
  } catch (e) {
    logger.e("Error scanning audio directory $directoryPath: $e");
  }

  audioFiles.sort((a, b) => compareNatural(
        relative(a.path, from: directoryPath),
        relative(b.path, from: directoryPath),
      ));
  return audioFiles;
}

Future<List<FileItem>> getSystemRingtones() async {
  final ringtones = (await FlutterSystemRingtones.getAlarmSounds())
      .map((ringtone) => FileItem(
          ringtone.title, ringtone.uri, FileItemType.audio,
          isDeletable: false))
      .toList();

  // If no ringtones are found, add a default one
  if (ringtones.isEmpty) {
    ByteData data = await rootBundle.load("assets/ringtones/default.mp3");
    List<int> bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);

    String path = join(getRingtonesDirectoryPathSync(), "default.mp3");
    await File(path).writeAsBytes(bytes);

    ringtones
        .add(FileItem("Default", path, FileItemType.audio, isDeletable: false));
  }
  return ringtones;
}

Future<String> getDefaultRingtoneUri() async {
  return (await loadList<FileItem>("ringtones"))
      .firstWhere((ringtone) => ringtone.type == FileItemType.audio)
      .uri;
}

Future<int> getRandomRingtoneIndex() async {
  final ringtonesCount = (await loadList<FileItem>("ringtones")).length;
  Random random = Random();
  return random.nextInt(ringtonesCount);
}

Future<List<int>> getNRandomRingtoneIndices(int n) async {
  final ringtonesCount = (await loadList<FileItem>("ringtones")).length;
  Random random = Random();
  List<int> indices = [];
  while (indices.length < n) {
    int index = random.nextInt(ringtonesCount);
    indices.add(index);
  }
  return indices;
}

const methodChannel = MethodChannel('com.vicolo.chrono/documents');

Future<List<String>> getRingtoneUris(
  FileItem fileItem, {
  DirectoryPlaybackMode playbackMode = DirectoryPlaybackMode.sequential,
  Random? randomGenerator,
}) async {
  switch (fileItem.type) {
    case FileItemType.directory:
      try {
        final audioFiles = await getDirectoryAudioFiles(fileItem.uri);

        if (audioFiles.isNotEmpty) {
          logger.t(
              "${audioFiles.length} audio files found in directory ${fileItem.uri}");
          final uris = audioFiles.map((file) => file.uri.toString()).toList();
          if (playbackMode == DirectoryPlaybackMode.shuffle) {
            uris.shuffle(randomGenerator ?? Random());
          }
          return uris;
        } else {
          logger.t(
              "No audio files found in directory ${fileItem.uri}, using default");
          // Choose a default ringtone if directory doesn't have any audio
          return [await getDefaultRingtoneUri()];
        }
      } catch (e) {
        logger.e("Error loading melody from directory: $e");
        return [await getDefaultRingtoneUri()];
      }

    case FileItemType.audio:
      return [fileItem.uri];

    default:
      return [await getDefaultRingtoneUri()];
  }
}

Future<String> getRingtoneUri(FileItem fileItem) async {
  final uris = await getRingtoneUris(
    fileItem,
    playbackMode: DirectoryPlaybackMode.shuffle,
  );
  return uris.first;
}
