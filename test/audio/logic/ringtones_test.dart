import 'dart:io';
import 'dart:math';

import 'package:clock_app/audio/logic/ringtones.dart';
import 'package:clock_app/audio/types/directory_playback_mode.dart';
import 'package:clock_app/common/types/file_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('isAudioFile', () {
    test('detects common audio extensions', () {
      expect(isAudioFile('song.mp3'), isTrue);
      expect(isAudioFile('track.FLAC'), isTrue);
      expect(isAudioFile('melody.m4a'), isTrue);
      expect(isAudioFile('voice.opus'), isTrue);
      expect(isAudioFile('sound.wav'), isTrue);
      expect(isAudioFile('clip.ogg'), isTrue);
      expect(isAudioFile('cover.jpg'), isFalse);
      expect(isAudioFile('notes.txt'), isFalse);
    });
  });

  group('compareNatural', () {
    test('sorts numbered filenames naturally', () {
      final names = ['track 10.mp3', 'track 2.mp3', 'track 1.mp3'];
      names.sort(compareNatural);
      expect(names, ['track 1.mp3', 'track 2.mp3', 'track 10.mp3']);
    });
  });

  group('getDirectoryAudioFiles & getRingtoneUris', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('chrono_audio_test_');
      await File(p.join(tempDir.path, '10_last.mp3')).writeAsBytes([1, 2, 3]);
      await File(p.join(tempDir.path, '2_second.flac')).writeAsBytes([1, 2, 3]);
      await File(p.join(tempDir.path, '1_first.m4a')).writeAsBytes([1, 2, 3]);
      await File(p.join(tempDir.path, 'readme.txt')).writeAsString('ignore');
      final subDir = Directory(p.join(tempDir.path, 'sub'));
      await subDir.create();
      await File(p.join(subDir.path, 'nested.opus')).writeAsBytes([1, 2, 3]);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('scans recursively, filters non-audio, and sorts naturally', () async {
      final files = await getDirectoryAudioFiles(tempDir.path);
      final basenames = files.map((f) => p.basename(f.path)).toList();
      expect(basenames, [
        '1_first.m4a',
        '2_second.flac',
        '10_last.mp3',
        'nested.opus',
      ]);
    });

    test('returns sequential playlist in order', () async {
      final dirItem = FileItem('My Music', tempDir.path, FileItemType.directory);
      final uris = await getRingtoneUris(
        dirItem,
        playbackMode: DirectoryPlaybackMode.sequential,
      );
      expect(uris.length, 4);
      expect(uris[0].endsWith('1_first.m4a'), isTrue);
      expect(uris[1].endsWith('2_second.flac'), isTrue);
      expect(uris[2].endsWith('10_last.mp3'), isTrue);
      expect(uris[3].endsWith('nested.opus'), isTrue);
    });

    test('returns non-repeating shuffled playlist containing all songs',
        () async {
      final dirItem = FileItem('My Music', tempDir.path, FileItemType.directory);
      final seq = await getRingtoneUris(
        dirItem,
        playbackMode: DirectoryPlaybackMode.sequential,
      );
      final shuffled = await getRingtoneUris(
        dirItem,
        playbackMode: DirectoryPlaybackMode.shuffle,
        randomGenerator: Random(42),
      );
      expect(shuffled.length, seq.length);
      expect(shuffled.toSet(), seq.toSet());
    });
  });
}
