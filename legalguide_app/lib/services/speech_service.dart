import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'locale_service.dart';

enum SpeechPhase {
  idle,
  initializing,
  listening,
  stopped,
  error,
}

class SpeechErrorInfo {
  final String code;
  final String userMessage;
  final bool isPermissionError;
  final bool isNoisyOrNoMatch;
  final bool isTimeout;

  const SpeechErrorInfo({
    required this.code,
    required this.userMessage,
    this.isPermissionError = false,
    this.isNoisyOrNoMatch = false,
    this.isTimeout = false,
  });
}

class SpeechService {
  static final stt.SpeechToText _speech = stt.SpeechToText();
  static bool _isInitialized = false;
  static bool _isTransitioning = false;
  static int _activeSessionToken = 0;

  static final ValueNotifier<bool> isListeningNotifier = ValueNotifier<bool>(false);
  static final ValueNotifier<String> lastWordsNotifier = ValueNotifier<String>('');
  static final ValueNotifier<double> soundLevelNotifier = ValueNotifier<double>(0.0);
  static final ValueNotifier<SpeechPhase> phaseNotifier = ValueNotifier<SpeechPhase>(SpeechPhase.idle);
  static final ValueNotifier<SpeechErrorInfo?> errorNotifier = ValueNotifier<SpeechErrorInfo?>(null);
  static final ValueNotifier<List<double>> waveformSamplesNotifier =
      ValueNotifier<List<double>>(List<double>.filled(16, 0.08));

  /// Optional override used in automated tests to avoid platform plugin crashes.
  @visibleForTesting
  static Future<bool> Function({
    required Function(String text, bool isFinal) onResult,
    Function(String error)? onError,
    Function(double soundLevel)? onSoundLevel,
    String? localeId,
  })? testListenOverride;

  @visibleForTesting
  static Future<void> Function()? testStopOverride;

  static Future<bool> initialize() async {
    if (testListenOverride != null) return true;
    if (_isInitialized && _speech.isAvailable) return true;
    phaseNotifier.value = SpeechPhase.initializing;
    try {
      _isInitialized = await _speech.initialize(
        onStatus: (status) {
          debugPrint('SpeechService status: $status');
          if (status == 'listening') {
            isListeningNotifier.value = true;
            phaseNotifier.value = SpeechPhase.listening;
          } else if (status == 'notListening' || status == 'done') {
            isListeningNotifier.value = false;
            soundLevelNotifier.value = 0.0;
            _resetWaveform();
            if (phaseNotifier.value != SpeechPhase.error) {
              phaseNotifier.value = SpeechPhase.stopped;
            }
          }
        },
        onError: (errorNotification) {
          debugPrint(
            'SpeechService error: ${errorNotification.errorMsg} '
            '(permanent: ${errorNotification.permanent})',
          );
          final info = classifyError(errorNotification.errorMsg);
          errorNotifier.value = info;
          isListeningNotifier.value = false;
          soundLevelNotifier.value = 0.0;
          _resetWaveform();
          phaseNotifier.value = SpeechPhase.error;
        },
        debugLogging: kDebugMode,
      );
      if (!_isInitialized) {
        errorNotifier.value = const SpeechErrorInfo(
          code: 'permission_or_unavailable',
          userMessage: 'Microphone permission denied or speech recognition unavailable. You can type instead.',
          isPermissionError: true,
        );
        phaseNotifier.value = SpeechPhase.error;
      }
      return _isInitialized;
    } catch (e) {
      debugPrint('SpeechService initialize exception: $e');
      errorNotifier.value = SpeechErrorInfo(
        code: 'init_exception',
        userMessage: 'Could not initialize microphone: $e',
        isPermissionError: true,
      );
      phaseNotifier.value = SpeechPhase.error;
      return false;
    }
  }

  static SpeechErrorInfo classifyError(String rawError) {
    final lower = rawError.toLowerCase();
    if (lower.contains('permission') || lower.contains('denied')) {
      return const SpeechErrorInfo(
        code: 'permission_denied',
        userMessage: 'Microphone permission is required for voice input. Allow mic access or type below.',
        isPermissionError: true,
      );
    }
    if (lower.contains('timeout') || lower.contains('speech_timeout')) {
      return const SpeechErrorInfo(
        code: 'timeout',
        userMessage: 'Listening timed out due to silence or background noise. Tap the mic to retry or edit text.',
        isTimeout: true,
        isNoisyOrNoMatch: true,
      );
    }
    if (lower.contains('no_match') || lower.contains('not recognized')) {
      return const SpeechErrorInfo(
        code: 'no_match',
        userMessage: 'Speech was unclear or noisy. Speak closer to the mic, switch language, or type below.',
        isNoisyOrNoMatch: true,
      );
    }
    if (lower.contains('network')) {
      return const SpeechErrorInfo(
        code: 'network',
        userMessage: 'Network speech engine unavailable. Check internet or edit/type your query below.',
      );
    }
    if (lower.contains('busy')) {
      return const SpeechErrorInfo(
        code: 'busy',
        userMessage: 'Microphone is finishing another session. Please try again in a moment.',
      );
    }
    return SpeechErrorInfo(
      code: rawError,
      userMessage: 'Could not hear clearly. Tap the mic to try again or type instead.',
      isNoisyOrNoMatch: true,
    );
  }

  static bool get isListening => isListeningNotifier.value || _speech.isListening;
  static bool get isAvailable => testListenOverride != null || _speech.isAvailable;

  static Future<List<stt.LocaleName>> getLocales() async {
    final ready = await initialize();
    if (!ready || testListenOverride != null) return [];
    try {
      return await _speech.locales();
    } catch (e) {
      debugPrint('Error getting locales: $e');
      return [];
    }
  }

  static Future<String> getSystemLocaleId() async {
    final ready = await initialize();
    if (!ready || testListenOverride != null) return 'en_IN';
    try {
      final systemLocale = await _speech.systemLocale();
      return systemLocale?.localeId ?? 'en_IN';
    } catch (_) {
      return 'en_IN';
    }
  }

  /// Resolves clean speech locale for English, Telugu, Hindi, or Code-Mixed modes.
  static String getLocaleIdForLanguageCode(String? langCode) {
    final code = (langCode ?? LocaleService.language.value).toLowerCase().trim();
    if (code == 'te' || code == 'te_in') return 'te_IN';
    if (code == 'te_en') return 'te_IN'; // Primary Telugu ASR with English loanword recognition
    if (code == 'hi' || code == 'hi_in' || code == 'hi_en') return 'hi_IN';
    if (code == 'auto') return 'auto';
    return 'en_IN';
  }

  static String getLocaleIdForCurrentLanguage() {
    return getLocaleIdForLanguageCode(LocaleService.language.value);
  }

  static void _pushWaveformSample(double rawLevel) {
    final normalized = ((rawLevel.abs()) / 12.0).clamp(0.08, 1.0);
    final next = List<double>.from(waveformSamplesNotifier.value);
    if (next.isNotEmpty) {
      next.removeAt(0);
    }
    next.add(normalized);
    waveformSamplesNotifier.value = next;
  }

  static void _resetWaveform() {
    waveformSamplesNotifier.value = List<double>.filled(16, 0.08);
  }

  /// Start listening safely, preventing concurrent microphone sessions.
  static Future<bool> startListening({
    required Function(String text, bool isFinal) onResult,
    Function(String error)? onError,
    Function(double soundLevel)? onSoundLevel,
    String? localeId,
    Duration listenFor = const Duration(seconds: 35),
    Duration pauseFor = const Duration(seconds: 4),
  }) async {
    if (_isTransitioning) {
      onError?.call('busy');
      return false;
    }
    _isTransitioning = true;
    errorNotifier.value = null;

    try {
      // Ensure any prior session is cleanly stopped before starting a new one
      if (isListening) {
        await stopListening();
        await Future.delayed(const Duration(milliseconds: 140));
      }

      final sessionToken = ++_activeSessionToken;

      if (testListenOverride != null) {
        lastWordsNotifier.value = '';
        isListeningNotifier.value = true;
        phaseNotifier.value = SpeechPhase.listening;
        return await testListenOverride!(
          onResult: (text, isFinal) {
            if (sessionToken != _activeSessionToken) return;
            lastWordsNotifier.value = text;
            onResult(text, isFinal);
            if (isFinal) {
              isListeningNotifier.value = false;
              soundLevelNotifier.value = 0.0;
              _resetWaveform();
              phaseNotifier.value = SpeechPhase.stopped;
            }
          },
          onError: onError,
          onSoundLevel: (level) {
            if (sessionToken != _activeSessionToken) return;
            soundLevelNotifier.value = level;
            _pushWaveformSample(level);
            onSoundLevel?.call(level);
          },
          localeId: localeId,
        );
      }

      final ready = await initialize();
      if (!ready) {
        final msg = errorNotifier.value?.code ?? 'permission_denied';
        onError?.call(msg);
        return false;
      }

      final requested = getLocaleIdForLanguageCode(localeId);
      final targetLocale = (requested == 'auto' || requested.isEmpty)
          ? await getSystemLocaleId()
          : requested;

      var effectiveLocale = targetLocale;
      try {
        final locales = await _speech.locales();
        if (locales.isNotEmpty) {
          final exactMatch = locales.any((l) => l.localeId.toLowerCase() == targetLocale.toLowerCase());
          if (!exactMatch) {
            final langPrefix = targetLocale.split('_').first.toLowerCase();
            final prefixMatch = locales.firstWhere(
              (l) => l.localeId.toLowerCase().startsWith(langPrefix),
              orElse: () => locales.firstWhere(
                (l) => l.localeId.toLowerCase().startsWith('en'),
                orElse: () => locales.first,
              ),
            );
            effectiveLocale = prefixMatch.localeId;
          }
        }
      } catch (e) {
        debugPrint('Locale resolution fallback: $e');
      }

      if (sessionToken != _activeSessionToken) return false;

      debugPrint('SpeechService starting listening with locale: $effectiveLocale');
      lastWordsNotifier.value = '';
      isListeningNotifier.value = true;
      phaseNotifier.value = SpeechPhase.listening;

      await _speech.listen(
        onResult: (result) {
          if (sessionToken != _activeSessionToken) return;
          lastWordsNotifier.value = result.recognizedWords;
          onResult(result.recognizedWords, result.finalResult);
          if (result.finalResult) {
            isListeningNotifier.value = false;
            soundLevelNotifier.value = 0.0;
            _resetWaveform();
            phaseNotifier.value = SpeechPhase.stopped;
          }
        },
        // ignore: deprecated_member_use
        listenFor: listenFor,
        // ignore: deprecated_member_use
        pauseFor: pauseFor,
        // ignore: deprecated_member_use
        localeId: effectiveLocale,
        onSoundLevelChange: (level) {
          if (sessionToken != _activeSessionToken) return;
          soundLevelNotifier.value = level;
          _pushWaveformSample(level);
          onSoundLevel?.call(level);
        },
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.dictation,
          onDevice: false,
        ),
      );
      return true;
    } catch (e) {
      isListeningNotifier.value = false;
      phaseNotifier.value = SpeechPhase.error;
      final info = classifyError(e.toString());
      errorNotifier.value = info;
      debugPrint('Error starting speech listen: $e');
      onError?.call(info.code);
      return false;
    } finally {
      _isTransitioning = false;
    }
  }

  static Future<void> stopListening() async {
    _activeSessionToken++;
    try {
      if (testStopOverride != null) {
        await testStopOverride!();
      } else if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
    isListeningNotifier.value = false;
    soundLevelNotifier.value = 0.0;
    _resetWaveform();
    if (phaseNotifier.value == SpeechPhase.listening) {
      phaseNotifier.value = SpeechPhase.stopped;
    }
  }

  static Future<void> cancelListening() async {
    _activeSessionToken++;
    try {
      if (testStopOverride != null) {
        await testStopOverride!();
      } else if (_speech.isListening) {
        await _speech.cancel();
      }
    } catch (_) {}
    isListeningNotifier.value = false;
    lastWordsNotifier.value = '';
    soundLevelNotifier.value = 0.0;
    _resetWaveform();
    phaseNotifier.value = SpeechPhase.idle;
  }

  static Future<void> disposeResources() async {
    await cancelListening();
    errorNotifier.value = null;
  }

  @visibleForTesting
  static void resetForTesting() {
    testListenOverride = null;
    testStopOverride = null;
    _activeSessionToken = 0;
    _isTransitioning = false;
    isListeningNotifier.value = false;
    lastWordsNotifier.value = '';
    soundLevelNotifier.value = 0.0;
    errorNotifier.value = null;
    phaseNotifier.value = SpeechPhase.idle;
    _resetWaveform();
  }
}
