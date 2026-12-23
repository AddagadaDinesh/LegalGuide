import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../data/legal_awareness_data.dart';
import '../localization/app_strings.dart';
import '../models/legal_awareness_item.dart';
import '../repositories/legal_data_repository.dart';
import '../services/admin_analytics_service.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/tts_service.dart';
import '../theme/app_theme.dart';
import '../widgets/voice_search_modal.dart';

/// Dedicated parent screen for practical everyday legal topics and citizen awareness.
///
/// Dynamically renders all enabled LegalAwarenessItem entries registered in
/// [LegalAwarenessData.activeItems] in an ordered, responsive, classic card layout.
/// Dynamically updates from central SQLite database synced over the air.
class LegalAwarenessScreen extends StatefulWidget {
  const LegalAwarenessScreen({super.key});

  @override
  State<LegalAwarenessScreen> createState() => _LegalAwarenessScreenState();
}

class _LegalAwarenessScreenState extends State<LegalAwarenessScreen> {
  @override
  void initState() {
    super.initState();
    AnalyticsService.trackFeature('legal_awareness');
    LegalAwarenessData.loadActiveItems().then((_) {
      if (mounted) setState(() {});
    });
    LegalAwarenessData.awarenessVersion.addListener(_onVersionChanged);
  }

  void _onVersionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (TtsService.instance.currentlyPlayingId.value == 'legal_awareness_overview') {
      TtsService.instance.stop();
    }
    LegalAwarenessData.awarenessVersion.removeListener(_onVersionChanged);
    super.dispose();
  }

  Future<void> _openVoiceTopicJump(List<LegalAwarenessItem> items) async {
    await TtsService.instance.stop();
    if (!mounted) return;
    final spoken = await showVoiceSearchModal(
      context: context,
      hintText: tr('Say a topic like Traffic, Railway, Cyber, or Consumer...'),
    );
    if (spoken == null || spoken.trim().isEmpty || !mounted) return;
    final q = spoken.toLowerCase();
    for (final item in items) {
      if (item.title.toLowerCase().contains(q) ||
          item.description.toLowerCase().contains(q) ||
          item.id.toLowerCase().contains(q) ||
          q.split(' ').any((w) => w.length >= 4 && item.title.toLowerCase().contains(w))) {
        AnalyticsService.trackFeature('awareness_${item.id}');
        Navigator.push(context, MaterialPageRoute(builder: item.screenBuilder));
        return;
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${tr("No matching awareness topic found for")} "$spoken"')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: LocaleService.language,
      builder: (context, currentLang, _) {
        final items = LegalAwarenessData.activeItems;

        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            elevation: 0,
            scrolledUnderElevation: 1,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
              onPressed: () => Navigator.of(context).pop(),
              tooltip: tr('Back'),
            ),
            title: Text(
              tr('Legal Awareness'),
              style: GoogleFonts.outfit(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            centerTitle: false,
            actions: [
              ValueListenableBuilder<String?>(
                valueListenable: TtsService.instance.currentlyPlayingId,
                builder: (context, playingId, _) {
                  final active = playingId == 'legal_awareness_overview';
                  return IconButton(
                    icon: Icon(
                      active ? Icons.stop_rounded : Icons.volume_up_rounded,
                      color: active ? AppColors.danger : AppColors.accent,
                    ),
                    tooltip: active ? tr('Stop') : tr('Listen to overview'),
                    onPressed: () {
                      final overview = '${tr("Legal Awareness")}. '
                          '${tr("Explore important rights, rules and legal protections for everyday situations.")} '
                          '${items.map((e) => tr(e.title)).join(". ")}.';
                      TtsService.instance.toggle(
                        text: overview,
                        id: 'legal_awareness_overview',
                      );
                    },
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.mic_rounded, color: AppColors.accent),
                tooltip: tr('Speak topic name'),
                onPressed: () => _openVoiceTopicJump(items),
              ),
              if (AuthService.isAdmin)
                IconButton(
                  icon: const Icon(Icons.add_circle_outline_rounded, color: AppColors.accent),
                  tooltip: tr('Propose Awareness Topic'),
                  onPressed: () => _showProposeTopicDialog(context),
                ),
            ],
          ),
          body: SafeArea(
            child: RefreshIndicator(
              color: AppColors.accent,
              backgroundColor: AppColors.surface,
              onRefresh: () async {
                try {
                  await LegalDataRepository.syncAll();
                  await LegalAwarenessData.refreshFromDb();
                } catch (e) {
                  debugPrint('[LegalAwarenessScreen] Refresh error: $e');
                }
                if (mounted) setState(() {});
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  // Top Header Description
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20, left: 2, right: 2),
                    child: Text(
                      tr('Explore important rights, rules and legal protections for everyday situations.'),
                      style: GoogleFonts.inter(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                        height: 1.45,
                      ),
                    ),
                  ),

                  // Dynamic Categories List
                  if (items.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 44, color: AppColors.textMuted),
                            const SizedBox(height: 12),
                            Text(
                              tr('No legal awareness categories available.'),
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final item in items) ...[
                      _buildCategoryCard(item),
                      const SizedBox(height: 14),
                    ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategoryCard(LegalAwarenessItem item) {
    return Semantics(
      label: '${tr(item.title)}, ${tr(item.description)}',
      button: true,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.035),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                AnalyticsService.trackFeature('awareness_${item.id}');
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: item.screenBuilder),
                );
              },
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Icon Container
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: item.accentColor.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: item.accentColor.withValues(alpha: 0.18),
                          width: 1,
                        ),
                      ),
                      child: Center(
                        child: Icon(item.icon, color: item.accentColor, size: 24),
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Title & Description
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  tr(item.title),
                                  maxLines: 2,
                                  softWrap: true,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    color: const Color(0xFF0F172A),
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.25,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              if (item.badge != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: item.accentColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: item.accentColor.withValues(alpha: 0.3),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    item.badge!,
                                    style: GoogleFonts.inter(
                                      color: item.accentColor,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            tr(item.description),
                            maxLines: 3,
                            softWrap: true,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: const Color(0xFF64748B),
                              fontSize: 13,
                              height: 1.38,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Chevron Indicator
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFF94A3B8),
                      size: 22,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showProposeTopicDialog(BuildContext context) async {
    final titleController = TextEditingController();
    final subtitleController = TextEditingController();
    final sourceNameController = TextEditingController();
    final sourceUrlController = TextEditingController();
    final helplineController = TextEditingController();
    final helplineLabelController = TextEditingController();
    final rightsController = TextEditingController();
    final lawsController = TextEditingController();
    bool isSubmitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1E293B),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.add_task_rounded, color: Color(0xFF818CF8), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Propose Awareness Topic'),
                      style: GoogleFonts.outfit(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.info_outline_rounded, color: Color(0xFFF59E0B), size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tr('Proposed topics enter the Admin Review pipeline as Pending. Once verified and approved, publishing makes them available to all citizens.'),
                                style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 11.5, height: 1.35),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _buildDialogField(label: tr('Topic Title *'), controller: titleController, hint: 'e.g. Airport & Airline Passenger Rights'),
                      const SizedBox(height: 10),
                      _buildDialogField(label: tr('Subtitle / Overview *'), controller: subtitleController, hint: 'e.g. Flight delays, cancellations, luggage loss & passenger rights'),
                      const SizedBox(height: 10),
                      _buildDialogField(label: tr('Official Source Name *'), controller: sourceNameController, hint: 'e.g. DGCA Passenger Charter / Ministry of Civil Aviation'),
                      const SizedBox(height: 10),
                      _buildDialogField(label: tr('Official Source URL *'), controller: sourceUrlController, hint: 'https://www.dgca.gov.in/...'),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _buildDialogField(label: tr('Helpline Number'), controller: helplineController, hint: '1915'),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildDialogField(label: tr('Helpline Label'), controller: helplineLabelController, hint: 'AirSewa Portal'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _buildDialogField(label: tr('Key Rights (one per line)'), controller: rightsController, hint: 'Right to full refund if flight cancelled\nRight to free meals during delay', maxLines: 3),
                      const SizedBox(height: 10),
                      _buildDialogField(label: tr('Governing Laws / Acts'), controller: lawsController, hint: 'Aircraft Act, 1934\nDGCA CAR Section 3 Series M', maxLines: 2),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting ? null : () => Navigator.pop(dialogContext),
                  child: Text(tr('Cancel'), style: GoogleFonts.inter(color: const Color(0xFF94A3B8))),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6366F1),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final subtitle = subtitleController.text.trim();
                          final sourceName = sourceNameController.text.trim();
                          final sourceUrl = sourceUrlController.text.trim();
                          if (title.isEmpty || subtitle.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(tr('Please enter both Title and Subtitle.')),
                                backgroundColor: const Color(0xFFEF4444),
                              ),
                            );
                            return;
                          }

                          setDialogState(() => isSubmitting = true);

                          final topicId = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
                          final rightsList = rightsController.text
                              .split('\n')
                              .map((line) => line.trim())
                              .where((line) => line.isNotEmpty)
                              .map((line) => {'title': line, 'description': line})
                              .toList();
                          final lawsList = lawsController.text
                              .split('\n')
                              .map((line) => line.trim())
                              .where((line) => line.isNotEmpty)
                              .map((line) => {'act_name': line, 'section': '', 'description': line})
                              .toList();

                          final result = await AdminAnalyticsService.createAwarenessTopic({
                            'topic_id': topicId,
                            'title': title,
                            'subtitle': subtitle,
                            'official_source_name': sourceName.isNotEmpty ? sourceName : 'Official Portal',
                            'official_source_url': sourceUrl.isNotEmpty ? sourceUrl : 'https://www.india.gov.in',
                            'helpline_number': helplineController.text.trim(),
                            'helpline_label': helplineLabelController.text.trim(),
                            'rights_json': rightsList,
                            'laws_json': lawsList,
                          });

                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }

                          if (!context.mounted) return;
                          if (result['success'] == true) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr('Topic proposal submitted for review. It will become visible after admin approval and publishing.'),
                                ),
                                backgroundColor: const Color(0xFF10B981),
                                duration: const Duration(seconds: 4),
                              ),
                            );
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(result['error'] ?? tr('Failed to submit topic proposal.')),
                                backgroundColor: const Color(0xFFEF4444),
                              ),
                            );
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(tr('Submit Proposal'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildDialogField({
    required String label,
    required TextEditingController controller,
    required String hint,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 11, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          maxLines: maxLines,
          style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.inter(color: const Color(0xFF475569), fontSize: 12),
            filled: true,
            fillColor: const Color(0xFF0F172A),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF6366F1))),
          ),
        ),
      ],
    );
  }
}
