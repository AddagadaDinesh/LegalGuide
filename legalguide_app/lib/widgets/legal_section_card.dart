import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../localization/app_strings.dart';
import '../models/legal_section.dart';
import '../theme/app_theme.dart';

class LegalSectionCard extends StatelessWidget {
  final LegalSection section;
  final String lawShortName;
  final String breadcrumb;
  final bool isBookmarked;
  final bool isFrequentlyViewed;
  final VoidCallback onBookmarkToggle;
  final VoidCallback onTap;
  final Color accentColor;

  const LegalSectionCard({
    super.key,
    required this.section,
    required this.lawShortName,
    required this.breadcrumb,
    required this.isBookmarked,
    required this.isFrequentlyViewed,
    required this.onBookmarkToggle,
    required this.onTap,
    this.accentColor = AppColors.accent,
  });

  Widget _tag(String text, {Color? bg, Color? fg}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg ?? AppColors.border,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          color: fg ?? AppColors.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final statusStyle = legalSectionStatusStyleFor(section.status);
    final displayLawShort = lawShortName.isNotEmpty ? lawShortName : section.lawShortName;
    final displayActOrBreadcrumb = breadcrumb.isNotEmpty ? breadcrumb : section.lawName;
    final amendNote = section.amendmentInfo.trim();
    final prevRef = (section.previousVersionRef ?? '').trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: section.isCurrent ? AppColors.border : statusStyle.color.withValues(alpha: 0.35),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: section.isCurrent ? accentColor : statusStyle.color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (displayLawShort.isNotEmpty)
                                    _tag(displayLawShort, bg: accentColor.withValues(alpha: 0.14), fg: accentColor),
                                  _tag(section.sectionNumber),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: statusStyle.color.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: statusStyle.color.withValues(alpha: 0.35), width: 0.8),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(statusStyle.icon, size: 12, color: statusStyle.color),
                                        const SizedBox(width: 4),
                                        Text(
                                          section.statusDisplayLabel,
                                          style: GoogleFonts.inter(
                                            color: statusStyle.color,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (section.badge.isNotEmpty)
                                    _tag(section.badge, bg: const Color(0xFF064E3B), fg: const Color(0xFF6EE7B7)),
                                  if (isFrequentlyViewed)
                                    _tag(tr('Frequent'), bg: const Color(0xFF854D0E), fg: const Color(0xFFFDE68A)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              icon: Icon(
                                isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                                color: AppColors.accent,
                                size: 20,
                              ),
                              onPressed: onBookmarkToggle,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Text(
                          section.displayTitle,
                          style: GoogleFonts.outfit(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            height: 1.25,
                          ),
                        ),
                        if (displayActOrBreadcrumb.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            displayActOrBreadcrumb,
                            style: GoogleFonts.inter(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        const SizedBox(height: 9),
                        Text(
                          tr('IN SIMPLE WORDS'),
                          style: GoogleFonts.inter(
                            color: accentColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          section.displaySimpleExplanation,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
                        ),
                        if (amendNote.isNotEmpty || prevRef.isNotEmpty) ...[
                          const SizedBox(height: 9),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: statusStyle.color.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: statusStyle.color.withValues(alpha: 0.25)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (amendNote.isNotEmpty)
                                  Text(
                                    amendNote,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      color: AppColors.textPrimary,
                                      fontSize: 11.5,
                                      height: 1.35,
                                    ),
                                  ),
                                if (prevRef.isNotEmpty) ...[
                                  if (amendNote.isNotEmpty) const SizedBox(height: 3),
                                  Text(
                                    prevRef,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      color: statusStyle.color,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
