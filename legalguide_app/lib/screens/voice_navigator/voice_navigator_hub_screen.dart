import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../localization/app_strings.dart';
import '../../models/voice_navigator/service_case.dart';
import '../../models/voice_navigator/service_workflow.dart';
import '../../services/analytics_service.dart';
import '../../services/auth_service.dart';
import '../../services/locale_service.dart';
import '../../services/voice_navigator_repository.dart';
import '../../theme/app_theme.dart';
import 'case_audit_trail_screen.dart';
import 'legal_help_screen_proxy.dart';
import 'mock_application_summary_screen.dart';
import 'voice_conversation_screen.dart';

class VoiceNavigatorHubScreen extends StatefulWidget {
  const VoiceNavigatorHubScreen({super.key});

  @override
  State<VoiceNavigatorHubScreen> createState() => _VoiceNavigatorHubScreenState();
}

class _VoiceNavigatorHubScreenState extends State<VoiceNavigatorHubScreen> {
  List<ServiceWorkflow> _services = [];
  List<ServiceCase> _cases = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    AnalyticsService.trackFeature('voice_navigator');
    AuthService.currentUserId.addListener(_loadData);
    _loadData();
  }

  @override
  void dispose() {
    AuthService.currentUserId.removeListener(_loadData);
    super.dispose();
  }

  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final services = await VoiceNavigatorRepository.loadPublishedServices(syncOnline: true);
      final cases = await VoiceNavigatorRepository.loadUserCases();
      if (!mounted) return;
      setState(() {
        _services = services;
        _cases = cases;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _startNewVoiceCase({ServiceWorkflow? service, bool autoStartMic = false}) async {
    final lang = LocaleService.language.value;
    final created = await VoiceNavigatorRepository.createCase(
      service: service,
      languageMode: lang == 'te' ? 'te_en' : lang,
    );
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => VoiceConversationScreen(
          initialCase: created,
          publishedCatalog: _services,
          autoStartMic: autoStartMic,
        ),
      ),
    );
    _loadData();
  }

  Future<void> _resumeCase(ServiceCase existing) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => VoiceConversationScreen(
          initialCase: existing,
          publishedCatalog: _services,
        ),
      ),
    );
    _loadData();
  }

  IconData _iconForService(String name) {
    switch (name) {
      case 'assignment_turned_in':
        return Icons.assignment_turned_in_rounded;
      case 'credit_card':
        return Icons.credit_card_rounded;
      case 'volunteer_activism':
        return Icons.volunteer_activism_rounded;
      case 'directions_car':
        return Icons.directions_car_rounded;
      case 'article':
        return Icons.article_rounded;
      default:
        return Icons.record_voice_over_rounded;
    }
  }

  Color _colorForHex(String hex) {
    final clean = hex.replaceAll('#', '');
    final val = int.tryParse('FF$clean', radix: 16);
    return val != null ? Color(val) : AppColors.accent;
  }

  @override
  Widget build(BuildContext context) {
    final lang = LocaleService.language.value;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          tr('Citizen Voice Service Navigator'),
          style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.support_agent_rounded, color: AppColors.danger),
            tooltip: tr('Human Support'),
            onPressed: () => openLegalHelpFromNavigator(context),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.accent))
            : (_error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 42, color: AppColors.danger),
                          const SizedBox(height: 10),
                          Text(tr('Could not load services.'), style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          ElevatedButton(onPressed: _loadData, child: Text(tr('Retry'))),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                    children: [
                      // Hero Voice-First Card
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0F766E), Color(0xFF0D9488)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0F766E).withValues(alpha: 0.25),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(Icons.mic_rounded, color: Colors.white, size: 28),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tr('Speak for Citizen Services'),
                                        style: GoogleFonts.outfit(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                                      ),
                                      Text(
                                        tr('Telugu, Hindi, English & Telugu+English'),
                                        style: GoogleFonts.inter(color: Colors.white.withValues(alpha: 0.9), fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Text(
                              tr('Get verified document checklists, missing-info checks, official portals, and draft preparation summaries without typing.'),
                              style: GoogleFonts.inter(color: Colors.white.withValues(alpha: 0.92), fontSize: 12.5, height: 1.4),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                key: const ValueKey('vn_hub_start_voice_btn'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xFF0F766E),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: () => _startNewVoiceCase(autoStartMic: true),
                                icon: const Icon(Icons.mic_rounded),
                                label: Text(
                                  tr('Tap to Start Voice Guidance'),
                                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Privacy & Non-Submission Guardrail Banner
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.verified_user_rounded, color: AppColors.success, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tr('Guidance only: never makes official eligibility decisions, never submits to live government portals, and never asks for Aadhaar/PAN/bank numbers.'),
                                style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 11.5, height: 1.35),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Service-Readiness Case Files Dashboard
                      Row(
                        children: [
                          const Icon(Icons.folder_shared_rounded, size: 19, color: AppColors.accent),
                          const SizedBox(width: 8),
                          Text(
                            tr('Service-Readiness Case Files'),
                            style: GoogleFonts.outfit(color: AppColors.textPrimary, fontSize: 16.5, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_cases.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            tr('No saved preparation cases yet. Start a voice session or pick a service below.'),
                            style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12.5),
                          ),
                        )
                      else
                        for (final c in _cases.take(5)) _buildCaseCard(c),

                      const SizedBox(height: 22),

                      // Organizer-Approved Services Catalog
                      Row(
                        children: [
                          const Icon(Icons.fact_check_rounded, size: 19, color: AppColors.success),
                          const SizedBox(width: 8),
                          Text(
                            tr('Organizer-Approved Services'),
                            style: GoogleFonts.outfit(color: AppColors.textPrimary, fontSize: 16.5, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (final svc in _services)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            leading: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: _colorForHex(svc.accentColor).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(_iconForService(svc.iconName), color: _colorForHex(svc.accentColor)),
                            ),
                            title: Text(
                              svc.localizedTitle(lang),
                              style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 3),
                                Text(
                                  svc.localizedSubtitle(lang),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${svc.regionCity}, ${svc.regionState} · Verified ${svc.verifiedAt}',
                                  style: GoogleFonts.inter(fontSize: 10.5, color: AppColors.success, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                            onTap: () => _startNewVoiceCase(service: svc),
                          ),
                        ),
                    ],
                  )),
      ),
    );
  }

  Widget _buildCaseCard(ServiceCase c) {
    final color = c.readinessScore >= 85
        ? AppColors.success
        : (c.escalatedToHuman ? AppColors.danger : AppColors.accent);
    final svc = _services.where((s) => s.serviceKey == c.serviceKey).firstOrNull;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                c.caseId,
                style: GoogleFonts.inter(color: AppColors.accentDark, fontWeight: FontWeight.bold, fontSize: 11.5),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${c.readinessScore}% Ready',
                  style: GoogleFonts.inter(color: color, fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            c.serviceTitle.isNotEmpty ? c.serviceTitle : tr('Voice Service Discovery'),
            style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.play_arrow_rounded, size: 15, color: AppColors.accent),
                label: Text(tr('Continue'), style: const TextStyle(fontSize: 11.5)),
                onPressed: () => _resumeCase(c),
              ),
              if (svc != null && c.mockSummary.isNotEmpty)
                ActionChip(
                  avatar: const Icon(Icons.summarize_rounded, size: 15, color: AppColors.success),
                  label: Text(tr('Mock Summary'), style: const TextStyle(fontSize: 11.5)),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MockApplicationSummaryScreen(
                        serviceCase: c,
                        workflow: svc,
                        onEscalate: () => openLegalHelpFromNavigator(context),
                      ),
                    ),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.timeline_rounded, size: 15),
                label: Text(tr('Audit'), style: const TextStyle(fontSize: 11.5)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => CaseAuditTrailScreen(serviceCase: c)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
