import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../localization/app_strings.dart';
import '../../services/speech_service.dart';
import '../../theme/app_theme.dart';

class VoiceMicWaveform extends StatefulWidget {
  final bool isListening;
  final double soundLevel;
  final String statusPrompt;
  final SpeechErrorInfo? errorInfo;
  final VoidCallback onToggleMic;

  const VoiceMicWaveform({
    super.key,
    required this.isListening,
    required this.soundLevel,
    required this.statusPrompt,
    required this.onToggleMic,
    this.errorInfo,
  });

  @override
  State<VoiceMicWaveform> createState() => _VoiceMicWaveformState();
}

class _VoiceMicWaveformState extends State<VoiceMicWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _pulse = Tween<double>(begin: 1.0, end: 1.24).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    if (widget.isListening) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant VoiceMicWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isListening && !oldWidget.isListening) {
      _pulseController.repeat(reverse: true);
    } else if (!widget.isListening && oldWidget.isListening) {
      _pulseController.stop();
      _pulseController.reset();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          key: const ValueKey('vn_mic_button'),
          onTap: widget.onToggleMic,
          child: SizedBox(
            height: 92,
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (widget.isListening)
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, child) {
                        final scale = _pulse.value + (widget.soundLevel.clamp(0.0, 1.0) * 0.35);
                        return Container(
                          width: 72 * scale,
                          height: 72 * scale,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.accent.withValues(alpha: 0.22),
                          ),
                        );
                      },
                    ),
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: widget.isListening
                          ? const LinearGradient(colors: [Color(0xFFDC2626), Color(0xFFEF4444)])
                          : AppColors.accentGradient,
                      boxShadow: [
                        BoxShadow(
                          color: (widget.isListening ? AppColors.danger : AppColors.accent)
                              .withValues(alpha: 0.32),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      widget.isListening ? Icons.stop_rounded : Icons.mic_rounded,
                      color: Colors.white,
                      size: 32,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ValueListenableBuilder<List<double>>(
          valueListenable: SpeechService.waveformSamplesNotifier,
          builder: (context, samples, _) {
            return SizedBox(
              height: 22,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final s in samples)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 90),
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      width: 4,
                      height: widget.isListening ? (6 + s * 16) : 5,
                      decoration: BoxDecoration(
                        color: widget.isListening
                            ? AppColors.accent
                            : AppColors.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        if (widget.errorInfo != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(
                  widget.errorInfo!.isPermissionError
                      ? Icons.mic_off_rounded
                      : Icons.graphic_eq_rounded,
                  size: 15,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tr(widget.errorInfo!.userMessage),
                    style: GoogleFonts.inter(
                      color: AppColors.textPrimary,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Text(
            widget.statusPrompt,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: widget.isListening ? AppColors.danger : AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}
