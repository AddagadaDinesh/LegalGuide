import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../localization/app_strings.dart';
import '../../models/voice_navigator/service_case.dart';
import '../../models/voice_navigator/service_workflow.dart';
import '../../services/tts_service.dart';
import '../../theme/app_theme.dart';

class DocumentChecklistCard extends StatelessWidget {
  final ServiceChecklistItem item;
  final String languageMode;

  const DocumentChecklistCard({
    super.key,
    required this.item,
    required this.languageMode,
  });

  @override
  Widget build(BuildContext context) {
    final Color statusColor;
    final String statusLabel;
    final IconData statusIcon;

    if (item.status == 'likely_ready') {
      statusColor = AppColors.success;
      statusLabel = tr('Ready');
      statusIcon = Icons.check_circle_rounded;
    } else if (item.status == 'missing') {
      statusColor = AppColors.warning;
      statusLabel = tr('Missing');
      statusIcon = Icons.warning_amber_rounded;
    } else {
      statusColor = AppColors.accent;
      statusLabel = tr('Required');
      statusIcon = Icons.description_rounded;
    }

    final textToShow = item.localizedLabel(languageMode);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: statusColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(statusIcon, color: statusColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        statusLabel,
                        style: GoogleFonts.inter(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.volume_up_rounded, size: 18, color: AppColors.accent),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      tooltip: tr('Listen'),
                      onPressed: () => TtsService.instance.toggle(
                        text: '$textToShow. ${item.notes}',
                        id: 'doc_${item.docKey}',
                        languageCode: languageMode,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  textToShow,
                  style: GoogleFonts.inter(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                if (item.notes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.notes,
                    style: GoogleFonts.inter(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class OfficialSourceCard extends StatelessWidget {
  final ServiceOfficialSource source;

  const OfficialSourceCard({super.key, required this.source});

  Future<void> _openPortal(BuildContext context) async {
    final uri = Uri.tryParse(source.url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${tr("Visit official portal")}: ${source.url}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_rounded, size: 12, color: AppColors.success),
                    const SizedBox(width: 4),
                    Text(
                      tr('ORGANIZER-APPROVED OFFICIAL SOURCE'),
                      style: GoogleFonts.inter(
                        color: AppColors.success,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (source.verifiedDate.isNotEmpty)
                Text(
                  source.verifiedDate,
                  style: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 10.5),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            source.portalName,
            style: GoogleFonts.outfit(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (source.department.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              source.department,
              style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
          if (source.referenceNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              source.referenceNote,
              style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 12.5, height: 1.35),
            ),
          ],
          const SizedBox(height: 8),
          InkWell(
            onTap: () => _openPortal(context),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.open_in_new_rounded, size: 14, color: AppColors.success),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      source.url,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: AppColors.success,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
