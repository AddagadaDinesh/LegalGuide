import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../localization/app_strings.dart';
import '../../models/voice_navigator/service_case.dart';
import '../../models/voice_navigator/service_workflow.dart';
import '../../services/tts_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/voice_navigator/checklist_official_cards.dart';

class ServiceChecklistSourcesScreen extends StatelessWidget {
  final ServiceCase serviceCase;
  final ServiceWorkflow workflow;

  const ServiceChecklistSourcesScreen({
    super.key,
    required this.serviceCase,
    required this.workflow,
  });

  @override
  Widget build(BuildContext context) {
    final lang = serviceCase.languageMode;
    final checklist = serviceCase.checklist;
    final missingCount = checklist.where((c) => c.status == 'missing').length;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        final playing = TtsService.instance.currentlyPlayingId.value ?? '';
        if (didPop && (playing.startsWith('checklist_') || playing.startsWith('doc_'))) {
          TtsService.instance.stop();
        }
      },
      child: Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          tr('Document Checklist & Sources'),
          style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          ValueListenableBuilder<String?>(
            valueListenable: TtsService.instance.currentlyPlayingId,
            builder: (context, playingId, _) {
              final active = playingId == 'checklist_${serviceCase.caseId}';
              return IconButton(
                icon: Icon(active ? Icons.stop_rounded : Icons.volume_up_rounded, color: AppColors.accent),
                tooltip: active ? tr('Stop') : tr('Read Checklist Aloud'),
                onPressed: () {
                  final text = checklist.map((e) => e.localizedLabel(lang)).join('. ');
                  TtsService.instance.toggle(
                    text: '${workflow.localizedTitle(lang)}. ${tr("Required Documents")}: $text',
                    id: 'checklist_${serviceCase.caseId}',
                    languageCode: lang,
                  );
                },
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.accent.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  workflow.localizedTitle(lang),
                  style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 6),
                Text(
                  missingCount > 0
                      ? '$missingCount ${tr("document(s) flagged missing based on your answers. Gather them before applying.")}'
                      : tr('Personalized deterministic document checklist based on your current inputs.'),
                  style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12.5, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            tr('Personalized Document Checklist'),
            style: GoogleFonts.outfit(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          if (checklist.isEmpty)
            Text(tr('Answer the workflow questions to generate your personalized checklist.'), style: GoogleFonts.inter(color: AppColors.textSecondary))
          else
            for (final item in checklist)
              DocumentChecklistCard(item: item, languageMode: lang),

          const SizedBox(height: 18),
          Text(
            tr('Verified Official Sources'),
            style: GoogleFonts.outfit(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            tr('Verified organizer-approved government portals only — separate from conversational AI guidance.'),
            style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 10),
          for (final src in workflow.officialSources) OfficialSourceCard(source: src),

          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceRaised,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              workflow.safetyDisclaimer,
              style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 11.5, fontStyle: FontStyle.italic),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
