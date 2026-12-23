import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../localization/app_strings.dart';
import '../../models/voice_navigator/service_case.dart';
import '../../models/voice_navigator/service_workflow.dart';
import '../../services/analytics_service.dart';
import '../../services/auth_service.dart';
import '../../services/speech_service.dart';
import '../../services/tts_service.dart';
import '../../services/voice_navigator_repository.dart';
import '../../theme/app_theme.dart';
import '../../widgets/voice_navigator/navigator_progress_stepper.dart';
import '../../widgets/voice_navigator/voice_mic_waveform.dart';
import 'case_audit_trail_screen.dart';
import '../legal_help_screen.dart';
import 'mock_application_summary_screen.dart';
import 'service_checklist_sources_screen.dart';

class VoiceConversationScreen extends StatefulWidget {
  final ServiceCase initialCase;
  final List<ServiceWorkflow> publishedCatalog;
  final bool autoStartMic;

  const VoiceConversationScreen({
    super.key,
    required this.initialCase,
    required this.publishedCatalog,
    this.autoStartMic = false,
  });

  @override
  State<VoiceConversationScreen> createState() => _VoiceConversationScreenState();
}

class _VoiceConversationScreenState extends State<VoiceConversationScreen> {
  late ServiceCase _case;
  late String _languageMode;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isListening = false;
  bool _isProcessing = false;
  double _soundLevel = 0.0;
  SpeechErrorInfo? _speechError;

  static const _languageOptions = [
    ('en', 'English'),
    ('te', 'తెలుగు'),
    ('te_en', 'తెలుగు + EN'),
    ('hi', 'हिन्दी'),
  ];

  @override
  void initState() {
    super.initState();
    _case = widget.initialCase;
    _languageMode = _case.languageMode;
    AnalyticsService.trackFeature('voice_navigator');
    AuthService.currentUserId.addListener(_onAccountChanged);

    if (widget.autoStartMic) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toggleMic();
      });
    }
  }

  void _onAccountChanged() {
    if (!mounted) return;
    TtsService.instance.stop();
    SpeechService.stopListening();
    // Protect user data isolation whenever active session changes (including logout -> guest)
    final activeUid = AuthService.currentUserId.value ?? 'guest';
    if (activeUid != _case.userId) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  void dispose() {
    AuthService.currentUserId.removeListener(_onAccountChanged);
    TtsService.instance.stop();
    SpeechService.stopListening();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  ServiceWorkflow? get _activeService {
    if (_case.serviceKey.isEmpty) return null;
    for (final s in widget.publishedCatalog) {
      if (s.serviceKey == _case.serviceKey) return s;
    }
    return null;
  }

  String _listeningPrompt() {
    switch (_languageMode) {
      case 'te':
        return 'వింటున్నారు... తెలుగులో మాట్లాడండి';
      case 'te_en':
        return 'వింటున్నారు... తెలుగు లేదా English లో మాట్లాడండి';
      case 'hi':
        return 'सुन रहे हैं... हिन्दी या English में बोलिए';
      default:
        return 'Listening... Speak your citizen service question';
    }
  }

  Future<void> _toggleMic() async {
    await TtsService.instance.stop(); // Interrupt TTS before opening mic
    if (_isListening) {
      await SpeechService.stopListening();
      if (!mounted) return;
      setState(() {
        _isListening = false;
        _soundLevel = 0.0;
      });
      return;
    }

    setState(() {
      _isListening = true;
      _speechError = null;
      _soundLevel = 0.0;
    });

    final ok = await SpeechService.startListening(
      localeId: _languageMode,
      onSoundLevel: (level) {
        if (!mounted) return;
        setState(() => _soundLevel = (level.abs() / 12).clamp(0.0, 1.0));
      },
      onError: (err) {
        if (!mounted) return;
        setState(() {
          _isListening = false;
          _soundLevel = 0.0;
          _speechError = SpeechService.classifyError(err);
        });
      },
      onResult: (text, isFinal) {
        if (!mounted) return;
        setState(() {
          _inputController.text = text;
          _inputController.selection = TextSelection.collapsed(offset: text.length);
          if (isFinal) {
            _isListening = false;
            _soundLevel = 0.0;
          }
        });
      },
    );

    if (!ok && mounted) {
      setState(() {
        _isListening = false;
        _speechError ??= SpeechService.classifyError('permission_denied');
      });
    }
  }

  Future<void> _submitMessage([String? presetText]) async {
    final text = (presetText ?? _inputController.text).trim();
    if (text.isEmpty || _isProcessing) return;

    await SpeechService.stopListening();
    await TtsService.instance.stop();

    setState(() {
      _isListening = false;
      _isProcessing = true;
      _speechError = null;
    });

    if (presetText == null) {
      _inputController.clear();
    }

    try {
      final outcome = await VoiceNavigatorRepository.processTurn(
        currentCase: _case,
        rawInput: text,
        languageMode: _languageMode,
        catalogOverride: widget.publishedCatalog,
      );

      if (!mounted) return;
      setState(() {
        _case = outcome.updatedCase;
        _isProcessing = false;
      });
      _scrollToBottom();

      // Speak concise navigator response automatically when voice-first flow is used cleanly,
      // guarding against overly long answers.
      if (!TtsService.isExcessivelyLong(outcome.replyText)) {
        TtsService.instance.speak(
          outcome.replyText,
          id: 'vn_turn_${_case.turns.length}',
          languageCode: _languageMode,
        );
      }

      if (outcome.redactedPiiCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${tr("Privacy Notice: Automatically redacted")} ${outcome.redactedPiiCount} ${tr("sensitive ID/account number(s).")}',
            ),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${tr("Error processing request")}: $e')),
        );
      }
    }
  }

  void _switchLanguage(String newCode) {
    if (_languageMode == newCode) return;
    SpeechService.stopListening();
    TtsService.instance.stop();
    setState(() {
      _languageMode = newCode;
      _isListening = false;
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _showEscalationSheet() async {
    final svc = _activeService;
    final contacts = svc?.escalationContacts ?? const [];
    final reasonController = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.support_agent_rounded, color: AppColors.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Human Support & Escalation'),
                      style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr('LegalGuide does not determine official eligibility. Escalate to verified government helpdesks or free legal aid if your case is urgent, rejected, or unclear.'),
                style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12.5, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: InputDecoration(
                  labelText: tr('Reason for human help (do not enter Aadhaar/PAN)'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              for (final c in contacts)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const Icon(Icons.phone_in_talk_rounded, color: AppColors.accent),
                    title: Text(c.label, style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    subtitle: Text(c.reason, style: GoogleFonts.inter(fontSize: 12)),
                    trailing: Text(
                      c.number.isNotEmpty ? c.number : tr('Portal'),
                      style: GoogleFonts.inter(color: AppColors.accentDark, fontWeight: FontWeight.bold),
                    ),
                    onTap: () async {
                      final target = c.number.isNotEmpty ? Uri(scheme: 'tel', path: c.number) : Uri.tryParse(c.portalUrl);
                      if (target != null && await canLaunchUrl(target)) {
                        await launchUrl(target, mode: LaunchMode.externalApplication);
                      }
                    },
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const LegalHelpScreen()));
                      },
                      child: Text(tr('All Helplines')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
                      onPressed: () async {
                        final reason = reasonController.text.trim().isNotEmpty
                            ? reasonController.text.trim()
                            : 'Citizen requested human helpdesk review';
                        Navigator.pop(ctx);
                        final updated = await VoiceNavigatorRepository.escalateCase(
                          currentCase: _case,
                          reason: reason,
                        );
                        if (mounted) {
                          setState(() => _case = updated);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(tr('Case marked for human escalation in Audit Trail.'))),
                          );
                        }
                      },
                      child: Text(tr('Log Escalation'), style: const TextStyle(color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeSvc = _activeService;
    final nextQuestion = _case.missingFields.isNotEmpty
        ? ServiceQuestion.fromJson(_case.missingFields.first)
        : null;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              activeSvc?.localizedTitle(_languageMode) ?? tr('Voice Service Navigator'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15.5),
            ),
            Text(
              '${tr("Case")}: ${_case.caseId}',
              style: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 11),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.timeline_rounded, color: AppColors.accent),
            tooltip: tr('Audit Trail'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => CaseAuditTrailScreen(serviceCase: _case)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.support_agent_rounded, color: AppColors.danger),
            tooltip: tr('Human Support'),
            onPressed: _showEscalationSheet,
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. Live Language Switcher Bar (EN | TE | TE+EN | HI)
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  const Icon(Icons.translate_rounded, size: 16, color: AppColors.accent),
                  const SizedBox(width: 8),
                  for (final opt in _languageOptions) ...[
                    ChoiceChip(
                      key: ValueKey('vn_lang_${opt.$1}'),
                      label: Text(opt.$2),
                      selected: _languageMode == opt.$1,
                      onSelected: (_) => _switchLanguage(opt.$1),
                      selectedColor: AppColors.accent,
                      backgroundColor: AppColors.bg,
                      labelStyle: GoogleFonts.inter(
                        color: _languageMode == opt.$1 ? Colors.white : AppColors.textPrimary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ),

          // 2. Step Progress + Readiness Bar
          NavigatorProgressStepper(
            currentStep: _case.currentStep,
            readinessScore: _case.readinessScore,
            missingCount: _case.missingFields.length,
          ),

          // 3. Action Strip when service is matched
          if (activeSvc != null)
            Container(
              color: AppColors.surfaceRaised,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ServiceChecklistSourcesScreen(
                            serviceCase: _case,
                            workflow: activeSvc,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.checklist_rounded, size: 16),
                      label: Text('${tr("Checklist")} (${_case.checklist.length})', style: const TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent),
                      onPressed: () async {
                        final updated = await VoiceNavigatorRepository.generateDraftSummary(
                          currentCase: _case,
                          service: activeSvc,
                        );
                        if (!context.mounted) return;
                        setState(() => _case = updated);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => MockApplicationSummaryScreen(
                              serviceCase: updated,
                              workflow: activeSvc,
                              onEscalate: _showEscalationSheet,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.summarize_rounded, size: 16, color: Colors.white),
                      label: Text(tr('Mock Summary'), style: const TextStyle(fontSize: 11.5, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),

          // 4. Conversational Timeline
          Expanded(
            child: _case.turns.isEmpty
                ? _buildEmptyVoiceGuide()
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(14),
                    itemCount: _case.turns.length,
                    itemBuilder: (context, index) => _buildTurnCard(_case.turns[index]),
                  ),
          ),

          // 5. Missing-Info One-Tap Reply Chips
          if (nextQuestion != null && nextQuestion.options.isNotEmpty)
            Container(
              width: double.infinity,
              color: AppColors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nextQuestion.localizedPrompt(_languageMode),
                    style: GoogleFonts.inter(color: AppColors.accentDark, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final opt in nextQuestion.options)
                        ActionChip(
                          label: Text(opt.replaceAll('_', ' ')),
                          onPressed: () => _submitMessage(opt.replaceAll('_', ' ')),
                        ),
                    ],
                  ),
                ],
              ),
            ),

          // 6. Voice-First Mic + Waveform + Editable Text Fallback Dock
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  VoiceMicWaveform(
                    isListening: _isListening,
                    soundLevel: _soundLevel,
                    errorInfo: _speechError,
                    statusPrompt: _isListening
                        ? _listeningPrompt()
                        : tr('Tap mic to speak or edit text below'),
                    onToggleMic: _toggleMic,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('vn_text_input'),
                          controller: _inputController,
                          style: GoogleFonts.inter(fontSize: 13.5, color: AppColors.textPrimary),
                          decoration: InputDecoration(
                            hintText: tr('Speak or type/correct transcript here...'),
                            hintStyle: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 12.5),
                            filled: true,
                            fillColor: AppColors.bg,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(20),
                              borderSide: const BorderSide(color: AppColors.border),
                            ),
                          ),
                          onSubmitted: (_) => _submitMessage(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CircleAvatar(
                        backgroundColor: AppColors.accent,
                        child: IconButton(
                          key: const ValueKey('vn_send_button'),
                          icon: _isProcessing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                          onPressed: _isProcessing ? null : () => _submitMessage(),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyVoiceGuide() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.record_voice_over_rounded, color: AppColors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Voice-First Citizen Service Navigator'),
                      style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr('Speak naturally in English, Telugu, Telugu+English, or Hindi. Never share Aadhaar, PAN, or bank numbers.'),
                style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('Income certificate kavali'),
                    onPressed: () => _submitMessage('Income certificate kavali Hyderabad lo'),
                  ),
                  ActionChip(
                    label: const Text('Ration card update'),
                    onPressed: () => _submitMessage('Ration card member add cheyyali'),
                  ),
                  ActionChip(
                    label: const Text('Senior citizen pension'),
                    onPressed: () => _submitMessage('Senior citizen pension documents needed'),
                  ),
                  ActionChip(
                    label: const Text('Birth certificate'),
                    onPressed: () => _submitMessage('Birth certificate guidance within 21 days'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTurnCard(ServiceTurn turn) {
    if (turn.role == 'user') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
          decoration: BoxDecoration(
            color: AppColors.accentDark,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                turn.rawTranscript,
                style: GoogleFonts.inter(color: Colors.white, fontSize: 13.5),
              ),
              if (turn.isNoisyRecovered) ...[
                const SizedBox(height: 4),
                Text(
                  tr('Cleaned from noisy/mixed audio'),
                  style: GoogleFonts.inter(color: Colors.white70, fontSize: 10, fontStyle: FontStyle.italic),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final sources = (turn.verifiedFacts['official_sources'] as List?) ?? const [];
    final ttsId = 'vn_msg_${turn.id}';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Clear AI Guidance label
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tr('AI Guided Prompt — Not Official Decision'),
                  style: GoogleFonts.inter(color: AppColors.accentDark, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
              const Spacer(),
              ValueListenableBuilder<String?>(
                valueListenable: TtsService.instance.currentlyPlayingId,
                builder: (context, playingId, _) {
                  return ValueListenableBuilder<TtsPlaybackState>(
                    valueListenable: TtsService.instance.playbackState,
                    builder: (context, state, _) {
                      final active = playingId == ttsId;
                      final isPlaying = active && state == TtsPlaybackState.playing;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: Icon(
                              isPlaying ? Icons.pause_rounded : Icons.volume_up_rounded,
                              size: 18,
                              color: AppColors.accentDark,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => TtsService.instance.toggle(
                              text: turn.rawTranscript,
                              id: ttsId,
                              languageCode: turn.languageCode,
                            ),
                          ),
                          if (active) ...[
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(Icons.stop_rounded, size: 18, color: AppColors.danger),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () => TtsService.instance.stop(),
                            ),
                          ],
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            turn.rawTranscript,
            style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 13.5, height: 1.4),
          ),
          if (sources.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.success.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_rounded, size: 15, color: AppColors.success),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${tr("Verified Reference")}: ${(sources.first as Map)['portal_name'] ?? 'Official Portal'}',
                      style: GoogleFonts.inter(color: AppColors.success, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
