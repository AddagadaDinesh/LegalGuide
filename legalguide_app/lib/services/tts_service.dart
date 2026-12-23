import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'locale_service.dart';

enum TtsPlaybackState {
  idle,
  playing,
  paused,
}

/// Shared Text-To-Speech service with Play, Pause, Resume, Stop & interruption controls.
class TtsService {
  TtsService._();
  static final TtsService instance = TtsService._();

  static const int maxDirectSpeakChars = 900;

  final FlutterTts _flutterTts = FlutterTts();
  bool _isInitialized = false;
  int _speakToken = 0;
  String? _pausedTextRemaining;

  /// ID of the content currently playing or paused, or null if idle/stopped.
  final ValueNotifier<String?> currentlyPlayingId = ValueNotifier<String?>(null);
  final ValueNotifier<TtsPlaybackState> playbackState =
      ValueNotifier<TtsPlaybackState>(TtsPlaybackState.idle);
  final ValueNotifier<String?> activeLanguage = ValueNotifier<String?>(null);

  /// Optional test overrides for deterministic widget & unit testing.
  @visibleForTesting
  Future<void> Function(String text, String? id, String resolvedLocale)? testSpeakOverride;

  @visibleForTesting
  Future<void> Function()? testStopOverride;

  @visibleForTesting
  Future<void> Function()? testPauseOverride;

  static bool isExcessivelyLong(String text) => text.trim().length > maxDirectSpeakChars;

  static String resolveLocaleTag(String text, {String? languageCode}) {
    final code = (languageCode ?? LocaleService.language.value).toLowerCase().trim();
    if (code == 'te' || code == 'te_in' || code == 'te-in') return 'te-IN';
    if (code == 'hi' || code == 'hi_in' || code == 'hi-in') return 'hi-IN';
    if (code == 'te_en' || code == 'hi_en') {
      // Detect script in text so Telugu/Hindi script speaks natively, romanized falls back cleanly
      if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(text)) return 'te-IN';
      if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) return 'hi-IN';
      return 'en-IN';
    }
    return 'en-IN';
  }

  Future<void> _init() async {
    if (_isInitialized || testSpeakOverride != null) return;
    try {
      await _flutterTts.setSpeechRate(0.48);
      await _flutterTts.setVolume(1.0);
      await _flutterTts.setPitch(1.0);

      _flutterTts.setCompletionHandler(() {
        currentlyPlayingId.value = null;
        playbackState.value = TtsPlaybackState.idle;
        _pausedTextRemaining = null;
      });

      _flutterTts.setCancelHandler(() {
        currentlyPlayingId.value = null;
        playbackState.value = TtsPlaybackState.idle;
        _pausedTextRemaining = null;
      });

      _flutterTts.setPauseHandler(() {
        if (currentlyPlayingId.value != null) {
          playbackState.value = TtsPlaybackState.paused;
        }
      });

      _flutterTts.setContinueHandler(() {
        if (currentlyPlayingId.value != null) {
          playbackState.value = TtsPlaybackState.playing;
        }
      });

      _flutterTts.setErrorHandler((dynamic msg) {
        debugPrint('TtsService error: $msg');
        currentlyPlayingId.value = null;
        playbackState.value = TtsPlaybackState.idle;
      });

      _isInitialized = true;
    } catch (e) {
      debugPrint('TtsService initialization error: $e');
    }
  }

  /// Toggle speech: stops if playing, resumes if paused, or starts speaking [text].
  Future<void> toggle({
    required String text,
    required String id,
    String? languageCode,
  }) async {
    if (currentlyPlayingId.value == id && playbackState.value == TtsPlaybackState.playing) {
      await pause();
    } else if (currentlyPlayingId.value == id && playbackState.value == TtsPlaybackState.paused) {
      await resume();
    } else {
      await speak(text, id: id, languageCode: languageCode);
    }
  }

  /// Interrupts any active speech cleanly and begins speaking [text].
  Future<void> speak(
    String text, {
    String? id,
    String? languageCode,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;

    final token = ++_speakToken;
    await _init();

    // Always interrupt previous playback before starting a new utterance
    if (currentlyPlayingId.value != null) {
      try {
        if (testStopOverride != null) {
          await testStopOverride!();
        } else {
          await _flutterTts.stop();
        }
      } catch (_) {}
    }

    if (token != _speakToken) return;

    final resolvedLocale = resolveLocaleTag(clean, languageCode: languageCode);
    activeLanguage.value = resolvedLocale;
    _pausedTextRemaining = clean;
    currentlyPlayingId.value = id ?? 'generic_tts';
    playbackState.value = TtsPlaybackState.playing;

    if (testSpeakOverride != null) {
      await testSpeakOverride!(clean, currentlyPlayingId.value, resolvedLocale);
      return;
    }

    try {
      var targetLocale = resolvedLocale;
      try {
        final avail = await _flutterTts.isLanguageAvailable(resolvedLocale);
        if (avail != true && avail != 1 && resolvedLocale != 'en-IN') {
          debugPrint('TtsService: $resolvedLocale voice pack unavailable on device, falling back to en-IN');
          targetLocale = 'en-IN';
          activeLanguage.value = targetLocale;
        }
      } catch (_) {}
      await _flutterTts.setLanguage(targetLocale);
      await _flutterTts.speak(clean);
    } catch (e) {
      debugPrint('TtsService speak error: $e');
      currentlyPlayingId.value = null;
      playbackState.value = TtsPlaybackState.idle;
    }
  }

  Future<void> pause() async {
    if (currentlyPlayingId.value == null || playbackState.value != TtsPlaybackState.playing) {
      return;
    }
    playbackState.value = TtsPlaybackState.paused;
    try {
      if (testPauseOverride != null) {
        await testPauseOverride!();
      } else {
        await _flutterTts.pause();
      }
    } catch (e) {
      debugPrint('TtsService pause fallback to stop: $e');
      await stop();
    }
  }

  Future<void> resume() async {
    final currentId = currentlyPlayingId.value;
    final text = _pausedTextRemaining;
    if (currentId == null || text == null || text.isEmpty) return;
    await speak(text, id: currentId, languageCode: activeLanguage.value);
  }

  /// Stop any active audio playback immediately (interrupt).
  Future<void> stop() async {
    _speakToken++;
    _pausedTextRemaining = null;
    try {
      if (testStopOverride != null) {
        await testStopOverride!();
      } else {
        await _flutterTts.stop();
      }
    } catch (e) {
      debugPrint('TtsService stop error: $e');
    } finally {
      currentlyPlayingId.value = null;
      playbackState.value = TtsPlaybackState.idle;
    }
  }

  Future<void> dispose() async {
    await stop();
  }

  @visibleForTesting
  void resetForTesting() {
    testSpeakOverride = null;
    testStopOverride = null;
    testPauseOverride = null;
    _speakToken = 0;
    _pausedTextRemaining = null;
    currentlyPlayingId.value = null;
    playbackState.value = TtsPlaybackState.idle;
    activeLanguage.value = null;
  }
}
