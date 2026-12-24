import 'dart:async';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:clock_app/alarm/types/alarm.dart';
import 'package:clock_app/audio/logic/ringtones.dart';
import 'package:clock_app/audio/types/ringtone_manager.dart';
import 'package:clock_app/developer/logic/logger.dart';
import 'package:clock_app/timer/types/timer.dart';
import 'package:just_audio/just_audio.dart';
import 'package:vibration/vibration.dart';

Random random = Random();

class RingtonePlayer {
  static AudioPlayer? _alarmPlayer;
  static AudioPlayer? _timerPlayer;
  static AudioPlayer? _mediaPlayer;
  static AudioPlayer? activePlayer;
  static StreamSubscription<int?>? _indexSubscription;
  static StreamSubscription<ProcessingState>? _processingStateSubscription;
  static StreamSubscription<PlaybackEvent>? _playbackEventSubscription;
  static bool _vibratorIsAvailable = false;
  static bool _stopRisingVolume = false;

  static Future<void> initialize() async {
    _alarmPlayer ??= AudioPlayer(handleInterruptions: true);
    _timerPlayer ??= AudioPlayer(handleInterruptions: true);
    _mediaPlayer ??= AudioPlayer(handleInterruptions: true);
    _mediaPlayer?.setAndroidAudioAttributes(
      const AndroidAudioAttributes(
        contentType: AndroidAudioContentType.music,
        usage: AndroidAudioUsage.media,
      ),
    );
    _vibratorIsAvailable = (await Vibration.hasVibrator()) ?? false;
  }

  static Future<void> _cancelSubscriptions() async {
    await _indexSubscription?.cancel();
    _indexSubscription = null;
    await _processingStateSubscription?.cancel();
    _processingStateSubscription = null;
    await _playbackEventSubscription?.cancel();
    _playbackEventSubscription = null;
  }

  static Future<void> playUri(String ringtoneUri,
      {bool vibrate = false,
      LoopMode loopMode = LoopMode.one,
      AndroidAudioUsage channel = AndroidAudioUsage.alarm}) async {
    activePlayer = _mediaPlayer;
    await _playPlaylist([ringtoneUri], vibrate: vibrate, loopMode: loopMode);
  }

  static Future<void> playAlarm(Alarm alarm,
      {LoopMode loopMode = LoopMode.one}) async {
    await activePlayer?.stop();
    await _cancelSubscriptions();
    _alarmPlayer = AudioPlayer(handleInterruptions: false);
    await _alarmPlayer?.setAndroidAudioAttributes(AndroidAudioAttributes(
      usage: alarm.audioChannel,
      contentType: AndroidAudioContentType.music,
    ));
    activePlayer = _alarmPlayer;
    List<String> uris = await getRingtoneUris(
      alarm.ringtone,
      playbackMode: alarm.directoryPlaybackMode,
    );

    logger.t(
        "Playing alarm with ${uris.length} uri(s) (${alarm.directoryPlaybackMode.name}), first: ${uris.first}");

    await _playPlaylist(
      uris,
      vibrate: alarm.vibrate,
      loopMode: uris.length > 1 ? LoopMode.all : loopMode,
      volume: alarm.volume / 100,
      secondsToMaxVolume: alarm.risingVolumeDuration.inSeconds,
      startAtRandomPos: alarm.shouldStartMelodyAtRandomPos,
    );
  }

  static Future<void> playTimer(ClockTimer timer,
      {LoopMode loopMode = LoopMode.one}) async {
    await activePlayer?.stop();
    await _cancelSubscriptions();
    await _timerPlayer?.setAndroidAudioAttributes(AndroidAudioAttributes(
      usage: timer.audioChannel,
      contentType: AndroidAudioContentType.music,
    ));
    activePlayer = _timerPlayer;
    List<String> uris = await getRingtoneUris(
      timer.ringtone,
      playbackMode: timer.directoryPlaybackMode,
    );

    logger.t(
        "Playing timer with ${uris.length} uri(s) (${timer.directoryPlaybackMode.name}), first: ${uris.first}");

    await _playPlaylist(
      uris,
      vibrate: timer.vibrate,
      loopMode: uris.length > 1 ? LoopMode.all : loopMode,
      volume: timer.volume / 100,
      secondsToMaxVolume: timer.risingVolumeDuration.inSeconds,
    );
  }

  static Future<void> setVolume(double volume) async {
    logger.t("Setting volume to $volume");
    _stopRisingVolume = true;
    await activePlayer?.setVolume(volume);
  }

  static Future<void> _playPlaylist(
    List<String> ringtoneUris, {
    bool vibrate = false,
    LoopMode loopMode = LoopMode.one,
    double volume = 1.0,
    int secondsToMaxVolume = 0,
    bool startAtRandomPos = false,
  }) async {
    if (ringtoneUris.isEmpty) return;

    try {
      _stopRisingVolume = false;
      await _cancelSubscriptions();

      RingtoneManager.lastPlayedRingtoneUri = ringtoneUris.first;
      if (_vibratorIsAvailable && vibrate) {
        Vibration.vibrate(pattern: [500, 1000], repeat: 0);
      }

      final player = activePlayer;
      if (player == null) return;

      await player.stop();
      await player.setLoopMode(loopMode);

      final AudioSource source = ringtoneUris.length == 1
          ? AudioSource.uri(Uri.parse(ringtoneUris.first))
          : ConcatenatingAudioSource(
              useLazyPreparation: true,
              children: ringtoneUris
                  .map((uri) => AudioSource.uri(Uri.parse(uri)))
                  .toList(),
            );

      int consecutiveErrors = 0;
      _indexSubscription = player.currentIndexStream.listen((index) {
        if (index != null && index >= 0 && index < ringtoneUris.length) {
          consecutiveErrors = 0;
          RingtoneManager.lastPlayedRingtoneUri = ringtoneUris[index];
        }
      });

      _processingStateSubscription =
          player.processingStateStream.listen((state) {
        if (state == ProcessingState.completed && loopMode == LoopMode.off) {
          RingtoneManager.lastPlayedRingtoneUri = "";
        }
      });

      _playbackEventSubscription = player.playbackEventStream.listen(
        (_) {},
        onError: (Object e, StackTrace st) {
          logger.e("Playback error in playlist: $e");
          if (ringtoneUris.length > 1 &&
              consecutiveErrors < ringtoneUris.length) {
            consecutiveErrors++;
            if (player.hasNext) {
              player.seekToNext().then((_) => player.play());
            } else if (loopMode == LoopMode.all) {
              player.seek(Duration.zero, index: 0).then((_) => player.play());
            }
          }
        },
      );

      Duration? duration = await player.setAudioSource(source);
      logger.t("Duration: $duration");

      if (duration != null && startAtRandomPos) {
        double randomNumber = random.nextInt(100) / 100.0;
        logger.t("Starting at random position: $randomNumber");
        player.seek(duration * randomNumber);
      }

      // Gradually increase the volume
      if (secondsToMaxVolume > 0) {
        await player.setVolume(0);
        for (int i = 0; i <= 10; i++) {
          Future.delayed(
            Duration(milliseconds: i * (secondsToMaxVolume * 100)),
            () {
              if (!_stopRisingVolume) {
                player.setVolume((i / 10) * volume);
              }
            },
          );
        }
      } else {
        await player.setVolume(volume);
      }

      // Don't use await here as this will only return after the audio is done
      player.play();
    } catch (e) {
      logger.e("Error playing ${ringtoneUris.first}: $e");
    }
  }

  static Future<void> pause() async {
    await activePlayer?.pause();
    if (_vibratorIsAvailable) {
      await Vibration.cancel();
    }
  }

  static Future<void> stop() async {
    _stopRisingVolume = true;
    await _cancelSubscriptions();
    await activePlayer?.stop();
    final session = await AudioSession.instance;
    await session.setActive(false);
    if (_vibratorIsAvailable) {
      await Vibration.cancel();
    }
    RingtoneManager.lastPlayedRingtoneUri = "";
    _stopRisingVolume = false;
  }
}
