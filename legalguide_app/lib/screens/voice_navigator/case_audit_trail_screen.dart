import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../localization/app_strings.dart';
import '../../models/voice_navigator/service_case.dart';
import '../../theme/app_theme.dart';

class CaseAuditTrailScreen extends StatelessWidget {
  final ServiceCase serviceCase;

  const CaseAuditTrailScreen({super.key, required this.serviceCase});

  IconData _iconForEvent(String eventType) {
    switch (eventType) {
      case 'case_created':
        return Icons.folder_open_rounded;
      case 'service_matched':
        return Icons.verified_rounded;
      case 'language_switched':
        return Icons.translate_rounded;
      case 'pii_redacted':
        return Icons.privacy_tip_rounded;
      case 'missing_detected':
        return Icons.help_outline_rounded;
      case 'summary_generated':
        return Icons.assignment_turned_in_rounded;
      case 'unsupported_refused':
        return Icons.block_rounded;
      case 'human_escalated':
        return Icons.support_agent_rounded;
      case 'noisy_audio_fallback':
        return Icons.graphic_eq_rounded;
      default:
        return Icons.timeline_rounded;
    }
  }

  Color _colorForEvent(String eventType) {
    switch (eventType) {
      case 'service_matched':
      case 'summary_generated':
        return AppColors.success;
      case 'unsupported_refused':
      case 'human_escalated':
        return AppColors.danger;
      case 'missing_detected':
      case 'noisy_audio_fallback':
      case 'pii_redacted':
        return AppColors.warning;
      default:
        return AppColors.accent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = serviceCase.auditEntries.reversed.toList();

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          tr('Workflow Progress & Audit Trail'),
          style: GoogleFonts.outfit(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${tr("Case ID")}: ${serviceCase.caseId}',
                        style: GoogleFonts.inter(color: AppColors.accentDark, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${tr("Status")}: ${serviceCase.status} · ${tr("Readiness")}: ${serviceCase.readinessScore}%',
                        style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12),
                      ),
                      if (serviceCase.redactedPiiCount > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${tr("Sensitive IDs automatically redacted")}: ${serviceCase.redactedPiiCount}',
                          style: GoogleFonts.inter(color: AppColors.warning, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (entries.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(tr('No workflow events recorded yet.'), style: GoogleFonts.inter(color: AppColors.textSecondary)),
              ),
            )
          else
            for (final entry in entries) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: _colorForEvent(entry.eventType).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(_iconForEvent(entry.eventType), size: 17, color: _colorForEvent(entry.eventType)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                entry.eventType.toUpperCase(),
                                style: GoogleFonts.inter(
                                  color: _colorForEvent(entry.eventType),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                entry.createdAt.toLocal().toString().substring(0, 16),
                                style: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 10.5),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            entry.detail,
                            style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 12.5, height: 1.35),
                          ),
                        ],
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
