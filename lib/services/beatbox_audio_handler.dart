import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'jiosaavn_service.dart';

/// Foreground media service running inside audio_service + audio_session.
/// Hosts two alternating AudioPlayers for equal-power crossfade and manages
/// the 3-tier smart queue (Next in Queue, Next from Source, Autoplay).
class BeatBoxAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  // Dual AudioPlayers + per-player Android audio effects for alternating crossfade
  final ja.AndroidEqualizer _eqA = ja.AndroidEqualizer();
  final ja.AndroidEqualizer _eqB = ja.AndroidEqualizer();
  final ja.AndroidLoudnessEnhancer _loudA = ja.AndroidLoudnessEnhancer();
  final ja.AndroidLoudnessEnhancer _loudB = ja.AndroidLoudnessEnhancer();

  late final ja.AudioPlayer _playerA;
  late final ja.AudioPlayer _playerB;
  bool _usingPlayerA = true;

  ja.AudioPlayer get _activePlayer => _usingPlayerA ? _playerA : _playerB;
  ja.AudioPlayer get _standbyPlayer => _usingPlayerA ? _playerB : _playerA;

  // Observable state for Flutter UI
  final ValueNotifier<int> stateTick = ValueNotifier<int>(0);

  // 3-Tier Queue State
  SongItem? currentSong;
  final List<SongItem> nextInQueue = []; // Tier 1: explicit Play Next / Add to Queue
  final List<SongItem> nextFromSource = []; // Tier 2: remaining album/playlist songs
  String sourceLabel = 'Queue';
  final List<SongItem> _history = [];

  bool autoplayEnabled = false; // Tier 3: OFF by default

  // Playback & Effect Settings
  int crossfadeSeconds = 5; // 0 (Off) to 12s
  bool shuffle = false;
  bool repeat = false;
  double playbackSpeed = 1.0;
  double playbackPitch = 1.0;
  bool skipSilence = false;
  String eqPreset = 'Flat';
  double volumeBoostDb = 0.0;

  bool isPlaying = false;
  bool isLoading = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  String? lastError;

  // Crossfade state
  Timer? _crossfadeTimer;
  bool _isCrossfading = false;
  String? _crossfadeTriggeredForSongId;
  bool _advancingTrack = false;

  // External hooks provided by app state
  String? Function(String songId)? resolveOfflinePath;
  List<SongItem> Function()? getLikedSongs;
  List<SongItem> Function()? getHistorySongs;
  List<String> Function()? getBlockedArtists;
  void Function(SongItem song)? onSongStarted;
  void Function(int seconds)? onListeningTick;

  DateTime? _lastListenTick;
  bool _resumeAfterInterruption = false;

  BeatBoxAudioHandler() {
    _playerA = ja.AudioPlayer(
      handleAudioSessionActivation: false,
      audioPipeline: ja.AudioPipeline(
        androidAudioEffects: [_eqA, _loudA],
      ),
    );
    _playerB = ja.AudioPlayer(
      handleAudioSessionActivation: false,
      audioPipeline: ja.AudioPipeline(
        androidAudioEffects: [_eqB, _loudB],
      ),
    );

    _eqA.setEnabled(true).catchError((_) {});
    _eqB.setEnabled(true).catchError((_) {});
    _loudA.setEnabled(false).catchError((_) {});
    _loudB.setEnabled(false).catchError((_) {});

    _initAudioSession();
    _attachPlayerListeners(_playerA, isA: true);
    _attachPlayerListeners(_playerB, isA: false);
  }

  void _notifyUI() {
    stateTick.value++;
  }

  Future<void> _initAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    // Pause automatically on Bluetooth disconnect / headphone unplug
    session.becomingNoisyEventStream.listen((_) {
      if (isPlaying) {
        pause();
      }
    });

    // Handle phone calls & temporary interruptions
    session.interruptionEventStream.listen((event) {
      if (event.begin) {
        switch (event.type) {
          case AudioInterruptionType.duck:
            _activePlayer.setVolume(0.3);
            break;
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            if (isPlaying) {
              _resumeAfterInterruption = true;
              pause();
            }
            break;
        }
      } else {
        switch (event.type) {
          case AudioInterruptionType.duck:
            if (!_isCrossfading) {
              _activePlayer.setVolume(1.0);
            }
            break;
          case AudioInterruptionType.pause:
            if (_resumeAfterInterruption) {
              _resumeAfterInterruption = false;
              play();
            }
            break;
          case AudioInterruptionType.unknown:
            _resumeAfterInterruption = false;
            break;
        }
      }
    });
  }

  void _attachPlayerListeners(ja.AudioPlayer player, {required bool isA}) {
    player.positionStream.listen((pos) {
      if (_usingPlayerA != isA) return;
      position = pos;

      if (isPlaying) {
        final now = DateTime.now();
        if (_lastListenTick == null) {
          _lastListenTick = now;
        } else if (now.difference(_lastListenTick!).inSeconds >= 5) {
          _lastListenTick = now;
          onListeningTick?.call(5);
        }
      } else {
        _lastListenTick = null;
      }

      // Trigger equal-power crossfade inside the foreground media service
      if (crossfadeSeconds > 0 &&
          isPlaying &&
          !_isCrossfading &&
          !repeat &&
          currentSong != null &&
          duration.inSeconds > crossfadeSeconds + 3 &&
          _crossfadeTriggeredForSongId != currentSong!.id) {
        final remainingMs = (duration - pos).inMilliseconds;
        if (remainingMs <= crossfadeSeconds * 1000 && remainingMs > 250) {
          _crossfadeTriggeredForSongId = currentSong!.id;
          unawaited(_triggerAutoAdvance(useCrossfade: true));
        }
      }

      _notifyUI();
    });

    player.durationStream.listen((dur) {
      if (_usingPlayerA != isA || dur == null) return;
      duration = dur;
      if (currentSong != null) {
        mediaItem.add(_toMediaItem(currentSong!, actualDuration: dur));
      }
      _notifyUI();
    });

    player.playerStateStream.listen((state) {
      if (_usingPlayerA != isA) return;
      isPlaying = state.playing;
      isLoading = state.processingState == ja.ProcessingState.loading ||
          state.processingState == ja.ProcessingState.buffering;

      _broadcastPlaybackState();
      _notifyUI();

      if (state.processingState == ja.ProcessingState.completed &&
          !_isCrossfading &&
          !_advancingTrack) {
        if (repeat) {
          seek(Duration.zero);
          play();
        } else {
          unawaited(_triggerAutoAdvance(useCrossfade: false));
        }
      }
    });

    player.playbackEventStream.listen(
      (_) {
        if (_usingPlayerA == isA) _broadcastPlaybackState();
      },
      onError: (Object e, StackTrace st) {
        if (_usingPlayerA != isA) return;
        isLoading = false;
        lastError = 'Playback error: ${e.toString()}';
        _broadcastPlaybackState();
        _notifyUI();
      },
    );
  }

  MediaItem _toMediaItem(SongItem song, {Duration? actualDuration}) {
    return MediaItem(
      id: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album.isNotEmpty ? song.album : 'BeatBox',
      artUri: song.thumbnail.isNotEmpty ? Uri.parse(song.thumbnail) : null,
      duration: actualDuration ??
          (song.durationSeconds > 0
              ? Duration(seconds: song.durationSeconds)
              : null),
    );
  }

  void _broadcastPlaybackState() {
    final jaState = _activePlayer.processingState;
    final audioProcessing = const {
      ja.ProcessingState.idle: AudioProcessingState.idle,
      ja.ProcessingState.loading: AudioProcessingState.loading,
      ja.ProcessingState.buffering: AudioProcessingState.buffering,
      ja.ProcessingState.ready: AudioProcessingState.ready,
      ja.ProcessingState.completed: AudioProcessingState.completed,
    }[jaState]!;

    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: audioProcessing,
        playing: isPlaying,
        updatePosition: position,
        bufferedPosition: _activePlayer.bufferedPosition,
        speed: playbackSpeed,
      ),
    );
  }

  static String normalizeTitle(String title) {
    return title
        .toLowerCase()
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
        .replaceAll(
          RegExp(
            r'\b(remix|lofi|slowed|reverb|unplugged|cover|karaoke|instrumental|version)\b',
          ),
          '',
        )
        .replaceAll(RegExp(r'[^a-z0-9 ]'), '')
        .trim();
  }

  Future<ja.AudioSource> _buildSource(SongItem song) async {
    final offlinePath = resolveOfflinePath?.call(song.id) ?? song.localPath;
    if (offlinePath != null && await File(offlinePath).exists()) {
      return ja.AudioSource.file(offlinePath);
    }
    return ja.AudioSource.uri(Uri.parse(song.streamUrl));
  }

  Future<void> _applyEffectsToPlayer(ja.AudioPlayer player, ja.AndroidEqualizer eq,
      ja.AndroidLoudnessEnhancer loud) async {
    try {
      await player.setSpeed(playbackSpeed);
      await player.setPitch(playbackPitch);
      await player.setSkipSilenceEnabled(skipSilence);
      await _applyEqCurve(eq, eqPreset);
      await loud.setEnabled(volumeBoostDb > 0);
      await loud.setTargetGain(volumeBoostDb);
    } catch (_) {}
  }

  Future<void> _applyEqCurve(ja.AndroidEqualizer eq, String preset) async {
    try {
      final params = await eq.parameters;
      final bands = params.bands;
      const curves = <String, List<double>>{
        'Flat': [0, 0, 0, 0, 0],
        'Bass Boost': [5, 3, 0, 0, 1],
        'Pop': [-1, 2, 4, 2, -1],
        'Rock': [4, 2, -1, 3, 4],
        'Vocal': [-2, 0, 4, 3, 1],
      };
      final gains = curves[preset] ?? [0, 0, 0, 0, 0];
      for (int i = 0; i < bands.length && i < gains.length; i++) {
        await bands[i]
            .setGain(gains[i].clamp(params.minDecibels, params.maxDecibels));
      }
    } catch (_) {}
  }

  Future<void> cancelCrossfade() async {
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    if (_isCrossfading) {
      _isCrossfading = false;
      try {
        await _standbyPlayer.stop();
        await _standbyPlayer.setVolume(1.0);
      } catch (_) {}
    }
    try {
      await _activePlayer.setVolume(1.0);
    } catch (_) {}
  }

  /// Play a selected song from a specific source (Search, Playlist, Liked, Home).
  /// Search mode plays ONLY the selected song without dumping search results.
  Future<void> playFromSource(
    SongItem selected,
    List<SongItem> sourceList, {
    required String label,
    bool isFromSearch = false,
  }) async {
    if (currentSong?.id == selected.id) {
      if (isPlaying) {
        await pause();
      } else {
        await play();
      }
      return;
    }

    await cancelCrossfade();

    if (currentSong != null) {
      _history.add(currentSong!);
      if (_history.length > 40) _history.removeAt(0);
    }

    // Bucket 2: Remaining songs from album/playlist (EMPTY when playing from Search!)
    nextFromSource.clear();
    sourceLabel = label;

    if (!isFromSearch && sourceList.length > 1) {
      final idx = sourceList.indexWhere((s) => s.id == selected.id);
      if (idx >= 0) {
        final after = sourceList.sublist(idx + 1);
        final before = sourceList.sublist(0, idx);
        final ordered = [...after, ...before];
        final seenIds = <String>{selected.id};
        for (final s in ordered) {
          if (seenIds.add(s.id) &&
              !nextInQueue.any((q) => q.id == s.id)) {
            nextFromSource.add(s);
          }
        }
      }
    }

    await _startSongNow(selected);
  }

  Future<void> _startSongNow(SongItem song) async {
    await cancelCrossfade();
    _advancingTrack = false;
    _crossfadeTriggeredForSongId = null;

    currentSong = song;
    isLoading = true;
    lastError = null;
    position = Duration.zero;
    duration = Duration(seconds: song.durationSeconds);

    mediaItem.add(_toMediaItem(song));
    _notifyUI();
    onSongStarted?.call(song);

    try {
      final session = await AudioSession.instance;
      await session.setActive(true);

      await _standbyPlayer.stop();
      await _activePlayer.stop();
      await _activePlayer.setVolume(1.0);

      final eq = _usingPlayerA ? _eqA : _eqB;
      final loud = _usingPlayerA ? _loudA : _loudB;
      await _applyEffectsToPlayer(_activePlayer, eq, loud);

      final src = await _buildSource(song);
      await _activePlayer
          .setAudioSource(src)
          .timeout(const Duration(seconds: 15));
      unawaited(_activePlayer.play());
    } catch (e) {
      isLoading = false;
      lastError = 'Could not play "${song.title}": ${e.toString()}';
      _notifyUI();
    }
  }

  /// Resolves the next song according to the 3-tier priority rules:
  /// 1) nextInQueue (explicit Play Next / Add to Queue)
  /// 2) nextFromSource (remaining album/playlist songs)
  /// 3) Autoplay (ONLY if autoplayEnabled == true)
  Future<SongItem?> _popNextSong() async {
    if (nextInQueue.isNotEmpty) {
      return nextInQueue.removeAt(0);
    }

    if (nextFromSource.isNotEmpty) {
      if (shuffle && nextFromSource.length > 1) {
        final r = Random().nextInt(nextFromSource.length);
        return nextFromSource.removeAt(r);
      }
      return nextFromSource.removeAt(0);
    }

    if (autoplayEnabled && currentSong != null) {
      return await _fetchOneAutoplaySong(currentSong!);
    }

    return null;
  }

  Future<SongItem?> _fetchOneAutoplaySong(SongItem seed) async {
    final blocked = (getBlockedArtists?.call() ?? [])
        .map((e) => e.toLowerCase())
        .toList();
    final recentIds = <String>{
      seed.id,
      ..._history.reversed.take(15).map((s) => s.id),
    };
    final recentTitles = <String>{
      normalizeTitle(seed.title),
      ..._history.reversed.take(8).map((s) => normalizeTitle(s.title)),
    };

    bool isValidCandidate(SongItem c) {
      if (recentIds.contains(c.id)) return false;
      if (recentTitles.contains(normalizeTitle(c.title))) return false;
      final a = c.artist.toLowerCase();
      if (blocked.any((b) => a.contains(b))) return false;
      return true;
    }

    // 1. Try same artist from JioSaavn
    try {
      final primaryArtist = seed.artist.split(',').first.trim();
      if (primaryArtist.isNotEmpty && primaryArtist != 'Live FM') {
        final artistSongs =
            await JioSaavnService.searchSongs('$primaryArtist hits');
        final matches = artistSongs.where(isValidCandidate).toList();
        if (matches.isNotEmpty) {
          matches.shuffle();
          return matches.first;
        }
      }
    } catch (_) {}

    // 2. Fallback to user's liked songs or listening history (never random unrelated)
    final pool = [
      ...(getLikedSongs?.call() ?? <SongItem>[]),
      ...(getHistorySongs?.call() ?? <SongItem>[]),
    ].where(isValidCandidate).toList();

    if (pool.isNotEmpty) {
      pool.shuffle();
      return pool.first;
    }
    return null;
  }

  Future<void> _triggerAutoAdvance({required bool useCrossfade}) async {
    if (_advancingTrack) return;
    _advancingTrack = true;

    try {
      final next = await _popNextSong();
      if (next == null) {
        // Queue ended and Autoplay is OFF
        isPlaying = false;
        _notifyUI();
        _broadcastPlaybackState();
        return;
      }

      if (currentSong != null) {
        _history.add(currentSong!);
        if (_history.length > 40) _history.removeAt(0);
      }

      if (useCrossfade && crossfadeSeconds > 0) {
        await _runEqualPowerCrossfade(next);
      } else {
        await _startSongNow(next);
      }
    } finally {
      _advancingTrack = false;
    }
  }

  /// Dual-Player Equal-Power Crossfade:
  /// Outgoing = cos(t * pi/2), Incoming = sin(t * pi/2) for constant perceived loudness.
  Future<void> _runEqualPowerCrossfade(SongItem nextSong) async {
    await cancelCrossfade();
    _isCrossfading = true;

    final outgoing = _activePlayer;
    final incoming = _standbyPlayer;
    final incomingEq = _usingPlayerA ? _eqB : _eqA;
    final incomingLoud = _usingPlayerA ? _loudB : _loudA;

    try {
      await incoming.stop();
      await incoming.setVolume(0.0);
      await _applyEffectsToPlayer(incoming, incomingEq, incomingLoud);

      final src = await _buildSource(nextSong);
      await incoming.setAudioSource(src).timeout(const Duration(seconds: 12));

      // Flip active player immediately so UI & controls track the incoming song
      _usingPlayerA = !_usingPlayerA;
      currentSong = nextSong;
      _crossfadeTriggeredForSongId = null;
      position = Duration.zero;
      duration = Duration(seconds: nextSong.durationSeconds);
      isLoading = false;

      mediaItem.add(_toMediaItem(nextSong));
      onSongStarted?.call(nextSong);
      unawaited(incoming.play());
      _notifyUI();

      final totalSteps = max(10, crossfadeSeconds * 10);
      int step = 0;

      final completer = Completer<void>();
      _crossfadeTimer = Timer.periodic(
        const Duration(milliseconds: 100),
        (timer) async {
          if (!_isCrossfading) {
            timer.cancel();
            if (!completer.isCompleted) completer.complete();
            return;
          }
          step++;
          final t = (step / totalSteps).clamp(0.0, 1.0);
          final angle = t * (pi / 2);
          final outGain = cos(angle).clamp(0.0, 1.0);
          final inGain = sin(angle).clamp(0.0, 1.0);

          try {
            await outgoing.setVolume(outGain);
            await incoming.setVolume(inGain);
          } catch (_) {}

          if (step >= totalSteps) {
            timer.cancel();
            _isCrossfading = false;
            try {
              await outgoing.stop();
              await outgoing.setVolume(1.0);
              await incoming.setVolume(1.0);
            } catch (_) {}
            if (!completer.isCompleted) completer.complete();
          }
        },
      );

      await completer.future;
    } catch (_) {
      await cancelCrossfade();
      await _startSongNow(nextSong);
    }
  }

  // Tier 1 Queue Management (Deduplicated)
  bool addPlayNext(SongItem song) {
    if (currentSong?.id == song.id) return false;
    final norm = normalizeTitle(song.title);
    nextInQueue.removeWhere(
        (s) => s.id == song.id || normalizeTitle(s.title) == norm);
    nextFromSource.removeWhere((s) => s.id == song.id);
    nextInQueue.insert(0, song);
    _notifyUI();
    return true;
  }

  bool addToQueue(SongItem song) {
    if (currentSong?.id == song.id) return false;
    final norm = normalizeTitle(song.title);
    if (nextInQueue.any((s) => s.id == song.id || normalizeTitle(s.title) == norm)) {
      return false;
    }
    nextFromSource.removeWhere((s) => s.id == song.id);
    nextInQueue.add(song);
    _notifyUI();
    return true;
  }

  void removeNextInQueueAt(int index) {
    if (index >= 0 && index < nextInQueue.length) {
      nextInQueue.removeAt(index);
      _notifyUI();
    }
  }

  void clearNextInQueue() {
    nextInQueue.clear();
    _notifyUI();
  }

  void reorderNextInQueue(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    final item = nextInQueue.removeAt(oldIndex);
    nextInQueue.insert(newIndex, item);
    _notifyUI();
  }

  // Standard BaseAudioHandler Overrides (called from Lock Screen, Notification, Bluetooth, and App UI)
  @override
  Future<void> play() async {
    await cancelCrossfade();
    final session = await AudioSession.instance;
    await session.setActive(true);
    unawaited(_activePlayer.play());
  }

  @override
  Future<void> pause() async {
    await cancelCrossfade();
    await _activePlayer.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    await cancelCrossfade();
    await _activePlayer.seek(position);
    this.position = position;
    _broadcastPlaybackState();
    _notifyUI();
  }

  @override
  Future<void> skipToNext() async {
    await cancelCrossfade();
    await _triggerAutoAdvance(useCrossfade: false);
  }

  @override
  Future<void> skipToPrevious() async {
    await cancelCrossfade();
    if (position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    if (_history.isNotEmpty) {
      final prev = _history.removeLast();
      if (currentSong != null) {
        nextInQueue.insert(0, currentSong!);
      }
      await _startSongNow(prev);
    } else {
      await seek(Duration.zero);
    }
  }

  @override
  Future<void> stop() async {
    await cancelCrossfade();
    await _playerA.stop();
    await _playerB.stop();
    return super.stop();
  }

  // Audio Effect Setters
  Future<void> setCrossfadeSeconds(int sec) async {
    crossfadeSeconds = sec.clamp(0, 12);
    _notifyUI();
  }

  Future<void> setAutoplay(bool enabled) async {
    autoplayEnabled = enabled;
    _notifyUI();
  }

  Future<void> setShuffleEnabled(bool enabled) async {
    shuffle = enabled;
    _notifyUI();
  }

  Future<void> setRepeatEnabled(bool enabled) async {
    repeat = enabled;
    _notifyUI();
  }

  Future<void> setSpeed(double speed) async {
    playbackSpeed = speed;
    await _activePlayer.setSpeed(speed);
    _broadcastPlaybackState();
    _notifyUI();
  }

  Future<void> setPitch(double pitch) async {
    playbackPitch = pitch;
    await _activePlayer.setPitch(pitch);
    _notifyUI();
  }

  Future<void> setSkipSilence(bool enabled) async {
    skipSilence = enabled;
    await _activePlayer.setSkipSilenceEnabled(enabled);
    _notifyUI();
  }

  Future<void> setEqPreset(String preset) async {
    eqPreset = preset;
    await _applyEqCurve(_usingPlayerA ? _eqA : _eqB, preset);
    _notifyUI();
  }

  Future<void> setVolumeBoost(double db) async {
    volumeBoostDb = db;
    final loud = _usingPlayerA ? _loudA : _loudB;
    try {
      await loud.setEnabled(db > 0);
      await loud.setTargetGain(db);
    } catch (_) {}
    _notifyUI();
  }
}
