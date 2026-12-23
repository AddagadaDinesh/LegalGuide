import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../localization/app_strings.dart';
import '../services/locale_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../theme/app_theme.dart';

/// Shows a modern bottom sheet for voice input (Speech to Text) with live waveform,
/// editable transcript, noisy-audio/timeout recovery, and text fallback.
/// Returns the final confirmed query if accepted, or null if cancelled.
Future<String?> showVoiceSearchModal({
  required BuildContext context,
  String? hintText,
  String? initialLanguageCode,
  bool allowCodeMixed = false,
}) async {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: VoiceSearchModal(
        hintText: hintText,
        initialLanguageCode: initialLanguageCode,
        allowCodeMixed: allowCodeMixed,
      ),
    ),
  );
}

class VoiceSearchModal extends StatefulWidget {
  final String? hintText;
  final String? initialLanguageCode;
  final bool allowCodeMixed;

  const VoiceSearchModal({
    super.key,
    this.hintText,
    this.initialLanguageCode,
    this.allowCodeMixed = false,
  });

  @override
  State<VoiceSearchModal> createState() => _VoiceSearchModalState();
}

class _VoiceSearchModalState extends State<VoiceSearchModal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _pulseAnimation;
  late final TextEditingController _editController;
  late final FocusNode _editFocusNode;

  String _selectedLocale = 'en_IN';
  bool _isListening = false;
  bool _isTypingOverride = false;
  String _statusMessage = '';
  SpeechErrorInfo? _lastError;
  double _soundLevel = 0.0;

  List<Map<String, String>> get _availableLanguages => [
        const {'name': '🌐 Auto', 'code': 'auto'},
        const {'name': 'English', 'code': 'en_IN'},
        const {'name': 'తెలుగు (Telugu)', 'code': 'te_IN'},
        if (widget.allowCodeMixed) const {'name': 'తెలుగు + EN', 'code': 'te_en'},
        const {'name': 'हिन्दी (Hindi)', 'code': 'hi_IN'},
      ];

  @override
  void initState() {
    super.initState();
    _editController = TextEditingController();
    _editFocusNode = FocusNode();
    _editFocusNode.addListener(_onFocusChange);

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.24).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );

    final initLang = widget.initialLanguageCode ?? LocaleService.language.value;
    _selectedLocale = SpeechService.getLocaleIdForLanguageCode(initLang);
    if (initLang == 'te_en' && widget.allowCodeMixed) {
      _selectedLocale = 'te_en';
    }

    _startListeningFlow();
  }

  void _onFocusChange() {
    if (_editFocusNode.hasFocus && _isListening) {
      // Stop microphone automatically when user taps to edit or type manually
      SpeechService.stopListening();
      if (mounted) {
        setState(() {
          _isListening = false;
          _isTypingOverride = true;
          _statusMessage = tr('Edit your recognized query below');
        });
      }
    }
  }

  @override
  void dispose() {
    _editFocusNode.removeListener(_onFocusChange);
    _editFocusNode.dispose();
    _editController.dispose();
    _animController.dispose();
    SpeechService.stopListening();
    super.dispose();
  }

  String _getListeningPrompt() {
    if (_selectedLocale.startsWith('te')) {
      return 'వింటున్నారు... ఇప్పుడు మాట్లాడండి';
    } else if (_selectedLocale.startsWith('hi')) {
      return 'सुन रहे हैं... कृपया बोलिए';
    }
    return 'Listening... Speak now';
  }

  String _getTapToStartPrompt() {
    if (_selectedLocale.startsWith('te')) {
      return 'మాట్లాడటానికి మైక్ నొక్కండి లేదా క్రింద టైప్ చేయండి';
    } else if (_selectedLocale.startsWith('hi')) {
      return 'बोलने के लिए माइक दबाएं या नीचे टाइप करें';
    }
    return 'Tap mic to speak or edit text below';
  }

  Future<void> _startListeningFlow() async {
    if (TtsService.instance.currentlyPlayingId.value != null) {
      await TtsService.instance.stop();
      if (!mounted) return;
    }
    _animController.repeat(reverse: true);
    setState(() {
      _statusMessage = _getListeningPrompt();
      _isListening = true;
      _isTypingOverride = false;
      _lastError = null;
      _soundLevel = 0.0;
    });

    final success = await SpeechService.startListening(
      localeId: _selectedLocale,
      onSoundLevel: (level) {
        if (!mounted) return;
        setState(() {
          _soundLevel = (level.abs() / 12).clamp(0.0, 1.0);
        });
      },
      onError: (error) {
        if (!mounted) return;
        final classified = SpeechService.classifyError(error);
        _animController.stop();
        _animController.reset();
        setState(() {
          _isListening = false;
          _soundLevel = 0.0;
          _lastError = classified;
          _statusMessage = _editController.text.trim().isNotEmpty
              ? tr('Review or edit the recognized text')
              : classified.userMessage;
        });
      },
      onResult: (text, isFinal) {
        if (!mounted || _isTypingOverride) return;
        setState(() {
          _editController.text = text;
          _editController.selection = TextSelection.collapsed(offset: text.length);
          _lastError = null;
          if (isFinal) {
            _animController.stop();
            _animController.reset();
            _isListening = false;
            _statusMessage = text.trim().isNotEmpty
                ? tr('Review or edit before searching')
                : _getTapToStartPrompt();
          }
        });
      },
    );

    if (!mounted) return;
    if (!success) {
      _animController.stop();
      _animController.reset();
      setState(() {
        _isListening = false;
        _lastError ??= const SpeechErrorInfo(
          code: 'permission_or_unavailable',
          userMessage: 'Could not start microphone. Check permissions or type your query below.',
          isPermissionError: true,
        );
        _statusMessage = _lastError!.userMessage;
      });
    }
  }

  Future<void> _toggleListening() async {
    if (_isListening) {
      await SpeechService.stopListening();
      if (!mounted) return;
      _animController.stop();
      _animController.reset();
      setState(() {
        _isListening = false;
        _soundLevel = 0.0;
        _statusMessage = _editController.text.trim().isNotEmpty
            ? tr('Review or edit before searching')
            : _getTapToStartPrompt();
      });
    } else {
      FocusScope.of(context).unfocus();
      await _startListeningFlow();
    }
  }

  void _onLanguageSelected(String locale) {
    if (_selectedLocale == locale) return;
    setState(() {
      _selectedLocale = locale;
    });
    SpeechService.stopListening().then((_) {
      if (mounted) _startListeningFlow();
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _editController.text.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: const BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.mic_rounded, color: AppColors.accent, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      tr('Voice Search'),
                      style: GoogleFonts.outfit(
                        color: AppColors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                  onPressed: () {
                    SpeechService.stopListening();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _availableLanguages.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final lang = _availableLanguages[index];
                  return _buildLangChip(lang['name']!, lang['code']!);
                },
              ),
            ),
            const SizedBox(height: 18),

            // Animated Mic Circle + Live Waveform Bars
            GestureDetector(
              key: const ValueKey('voice_modal_mic_button'),
              onTap: _toggleListening,
              child: Column(
                children: [
                  SizedBox(
                    height: 106,
                    child: Center(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (_isListening)
                            AnimatedBuilder(
                              animation: _pulseAnimation,
                              builder: (context, child) {
                                final waveScale = _pulseAnimation.value + (_soundLevel * 0.35);
                                return Container(
                                  width: 78 * waveScale,
                                  height: 78 * waveScale,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.accent.withValues(alpha: 0.2),
                                  ),
                                );
                              },
                            ),
                          Container(
                            width: 74,
                            height: 74,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: _isListening
                                    ? [AppColors.accent, const Color(0xFF4F46E5)]
                                    : [AppColors.surface, AppColors.surfaceRaised],
                              ),
                              border: Border.all(
                                color: _isListening ? AppColors.accent : AppColors.border,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (_isListening ? AppColors.accent : Colors.black)
                                      .withValues(alpha: 0.18),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(
                              _isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                              color: _isListening ? Colors.white : AppColors.accent,
                              size: 36,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ValueListenableBuilder<List<double>>(
                    valueListenable: SpeechService.waveformSamplesNotifier,
                    builder: (context, samples, _) {
                      return SizedBox(
                        height: 24,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            for (final s in samples)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 90),
                                margin: const EdgeInsets.symmetric(horizontal: 2),
                                width: 4,
                                height: _isListening ? (6 + s * 18) : 5,
                                decoration: BoxDecoration(
                                  color: _isListening
                                      ? AppColors.accent.withValues(alpha: 0.85)
                                      : AppColors.border,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Status / Error / Recovery Banner
            if (_lastError != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(
                      _lastError!.isPermissionError
                          ? Icons.mic_off_rounded
                          : Icons.graphic_eq_rounded,
                      size: 16,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr(_lastError!.userMessage),
                        style: GoogleFonts.inter(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Text(
                _statusMessage.isNotEmpty
                    ? _statusMessage
                    : (_isListening ? _getListeningPrompt() : _getTapToStartPrompt()),
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  color: _isListening ? AppColors.accent : AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            const SizedBox(height: 12),

            // Editable Recognized Transcript Field (supports text fallback & corrections)
            TextField(
              key: const ValueKey('voice_modal_transcript_field'),
              controller: _editController,
              focusNode: _editFocusNode,
              maxLines: 3,
              minLines: 2,
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.inter(
                color: AppColors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                hintText: widget.hintText ?? tr('Speak or type your query here...'),
                hintStyle: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 13.5),
                labelText: tr('Recognized / Editable Text'),
                labelStyle: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12),
                filled: true,
                fillColor: AppColors.surface,
                suffixIcon: hasText
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18, color: AppColors.textMuted),
                        onPressed: () {
                          _editController.clear();
                          setState(() {});
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: hasText ? AppColors.accent.withValues(alpha: 0.5) : AppColors.border,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      SpeechService.stopListening();
                      Navigator.pop(context);
                    },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      side: const BorderSide(color: AppColors.border),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(
                      tr('Cancel'),
                      style: GoogleFonts.inter(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    key: const ValueKey('voice_modal_use_text_button'),
                    onPressed: hasText
                        ? () {
                            SpeechService.stopListening();
                            Navigator.pop(context, _editController.text.trim());
                          }
                        : null,
                    icon: const Icon(Icons.check_rounded, color: Colors.white, size: 20),
                    label: Text(
                      tr('Use Text'),
                      style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      disabledBackgroundColor: AppColors.border,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLangChip(String label, String locale) {
    final isSelected = _selectedLocale == locale;
    return GestureDetector(
      onTap: () => _onLanguageSelected(locale),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accent : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            color: isSelected ? Colors.white : AppColors.textSecondary,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
