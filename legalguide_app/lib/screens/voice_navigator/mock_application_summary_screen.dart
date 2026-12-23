import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../localization/app_strings.dart';
import '../../models/voice_navigator/service_case.dart';
import '../../models/voice_navigator/service_workflow.dart';
import '../../services/tts_service.dart';
import '../../theme/app_theme.dart';

class MockApplicationSummaryScreen extends StatelessWidget {
  final ServiceCase serviceCase;
  final ServiceWorkflow workflow;
  final VoidCallback onEscalate;

  const MockApplicationSummaryScreen({
    super.key,
    required this.serviceCase,
    required this.workflow,
    required this.onEscalate,
  });

  String _plainTextReferral() {
    final summary = serviceCase.mockSummary;
    final ref = summary['referral_code']?.toString() ?? 'LG-REF-${serviceCase.caseId}';
    final ready = (summary['ready_or_required_documents'] as List?)?.join('\n - ') ?? '';
    final missing = (summary['missing_documents'] as List?)?.join('\n - ') ?? '';
    return 'DRAFT PREPARATION SUMMARY (NOT SUBMITTED TO ANY GOVT PORTAL)\n'
        'Referral Ref: $ref\n'
        'Service: ${workflow.title}\n'
        'Region: ${workflow.regionCity}, ${workflow.regionState}\n'
        'Readiness Score: ${serviceCase.readinessScore}%\n'
        'Collected Preparation Details (Non-PII): ${serviceCase.collectedSlots}\n'
        'Ready / Required Docs:\n - $ready\n'
        '${missing.isNotEmpty ? 'Missing Docs:\n - $missing\n' : ''}'
        'Official Portals:\n${workflow.officialSources.map((s) => ' - ${s.portalName}: ${s.url}').join('\n')}';
  }

  @override
  Widget build(BuildContext context) {
    final summary = serviceCase.mockSummary;
    final refCode = summary['referral_code']?.toString() ?? 'LG-REF-${serviceCase.caseId}';
    final readyDocs = (summary['ready_or_required_documents'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final missingDocs = (summary['missing_documents'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final nextSteps = (summary['next_official_steps'] as List?)?.map((e) => e.toString()).toList() ?? [];

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && TtsService.instance.currentlyPlayingId.value == 'summary_${serviceCase.caseId}') {
          TtsService.instance.stop();
        }
      },
      child: Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          tr('Mock Summary & Referral'),
          style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.volume_up_rounded, color: AppColors.accent),
            tooltip: tr('Read Summary Aloud'),
            onPressed: () {
              TtsService.instance.toggle(
                text: '${tr("Draft Preparation Summary")}. ${workflow.localizedTitle(serviceCase.languageMode)}. '
                    '${tr("Readiness")}: ${serviceCase.readinessScore}%. '
                    '${tr("This is a preparation summary and has not been submitted to any government portal.")}',
                id: 'summary_${serviceCase.caseId}',
                languageCode: serviceCase.languageMode,
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.copy_rounded, color: AppColors.accent),
            tooltip: tr('Copy Referral Summary'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _plainTextReferral()));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('Mock preparation summary copied'))),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Mandatory Non-Submission & Non-Eligibility Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.danger.withValues(alpha: 0.45), width: 1.3),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_rounded, color: AppColors.danger, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('DRAFT PREPARATION SUMMARY — NOT SUBMITTED TO GOVT'),
                        style: GoogleFonts.inter(
                          color: AppColors.danger,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('This referral sheet helps you prepare documents before visiting MeeSeva or an official government portal. LegalGuide does not verify official eligibility or submit forms.'),
                        style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 12, height: 1.38),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Referral Header Card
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
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        refCode,
                        style: GoogleFonts.inter(color: AppColors.accentDark, fontWeight: FontWeight.bold, fontSize: 11.5),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${tr("Readiness")}: ${serviceCase.readinessScore}%',
                      style: GoogleFonts.inter(
                        color: serviceCase.readinessScore >= 85 ? AppColors.success : AppColors.warning,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  workflow.localizedTitle(serviceCase.languageMode),
                  style: GoogleFonts.outfit(color: AppColors.textPrimary, fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  '${workflow.regionCity}, ${workflow.regionState} · ${workflow.category}',
                  style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12.5),
                ),
                if (serviceCase.collectedSlots.isNotEmpty) ...[
                  const Divider(height: 22),
                  Text(
                    tr('Collected Non-Sensitive Preparation Details'),
                    style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  for (final entry in serviceCase.collectedSlots.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Text('${entry.key}: ', style: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 12.5)),
                          Expanded(
                            child: Text(
                              entry.value.toString(),
                              style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (missingDocs.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Missing Documents to Obtain First'),
                    style: GoogleFonts.inter(color: AppColors.warning, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  for (final d in missingDocs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('• $d', style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 12.5)),
                    ),
                ],
              ),
            ),
          ],

          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Document Checklist Snapshot'),
                  style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 8),
                for (final d in readyDocs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.check_circle_outline_rounded, size: 16, color: AppColors.success),
                        const SizedBox(width: 8),
                        Expanded(child: Text(d, style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 12.5))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (nextSteps.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Recommended Official Next Steps'),
                    style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  for (final step in nextSteps)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('• $step', style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12.5, height: 1.4)),
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final src in workflow.officialSources)
                        ActionChip(
                          avatar: const Icon(Icons.open_in_new_rounded, size: 15, color: AppColors.success),
                          label: Text(src.portalName, style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600)),
                          onPressed: () async {
                            final uri = Uri.tryParse(src.url);
                            if (uri != null && await canLaunchUrl(uri)) {
                              await launchUrl(uri, mode: LaunchMode.externalApplication);
                            }
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          const SizedBox(height: 18),

          OutlinedButton.icon(
            onPressed: onEscalate,
            icon: const Icon(Icons.support_agent_rounded, color: AppColors.danger),
            label: Text(
              tr('Need Human Support / Escalate Case'),
              style: GoogleFonts.inter(color: AppColors.danger, fontWeight: FontWeight.w700),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
