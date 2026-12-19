import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../localization/app_strings.dart';
import '../models/category.dart';
import '../models/law.dart';
import '../models/legal_section.dart';
import '../repositories/legal_data_repository.dart';
import '../services/analytics_service.dart';
import '../services/locale_service.dart';
import '../theme/app_theme.dart';
import 'section_detail_screen.dart';

class LawListScreen extends StatefulWidget {
  final Category category;
  final bool embedded;

  const LawListScreen({super.key, required this.category, this.embedded = false});

  @override
  State<LawListScreen> createState() => _LawListScreenState();
}

class _LawListScreenState extends State<LawListScreen> {
  late Future<List<Law>> _lawsFuture;
  late Future<List<LegalSection>> _sectionsFuture;

  @override
  void initState() {
    super.initState();
    _lawsFuture = LegalDataRepository.loadLaws(categoryId: widget.category.id);
    _sectionsFuture = LegalDataRepository.loadSections();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: LocaleService.language,
      builder: (context, lang, _) {
        final style = categoryStyleFor(widget.category.name);
        final body = Container(
          color: AppColors.bg,
          child: FutureBuilder<List<Law>>(
            future: _lawsFuture,
            builder: (context, lawSnapshot) {
              if (lawSnapshot.connectionState == ConnectionState.waiting) {
                return Center(
                  child: CircularProgressIndicator(color: style.color),
                );
              }

              final laws = lawSnapshot.data ?? [];

              if (laws.isEmpty) {
                return Center(
                  child: Text(
                    '${tr("No laws found for")} ${widget.category.displayName}',
                    style: GoogleFonts.inter(color: AppColors.textSecondary),
                  ),
                );
              }

              return FutureBuilder<List<LegalSection>>(
                future: _sectionsFuture,
                builder: (context, sectionSnapshot) {
                  final allSections = sectionSnapshot.data ?? [];

                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: laws.length,
                    itemBuilder: (context, index) {
                      final law = laws[index];
                      final lawSections = allSections
                          .where((s) => s.lawId == law.id)
                          .toList();

                      return Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.card),
                          border: Border.all(color: AppColors.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ExpansionTile(
                          shape: const Border(),
                          onExpansionChanged: (expanded) {
                            if (expanded) {
                              AnalyticsService.trackLawView(law.id, law.name);
                            }
                          },
                          iconColor: style.color,
                          collapsedIconColor: AppColors.textSecondary,
                          title: Text(
                            law.displayName,
                            style: GoogleFonts.outfit(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 15.5,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Text(
                              law.displayShortName.isNotEmpty
                                  ? '${law.displayShortName} • ${law.displayDescription}'
                                  : law.displayDescription,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          children: [
                            Divider(color: AppColors.border, height: 1),
                            if (lawSections.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  tr('No sections loaded for this law.'),
                                  style: GoogleFonts.inter(
                                    color: AppColors.textMuted,
                                    fontSize: 13,
                                  ),
                                ),
                              )
                            else
                              ListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: lawSections.length,
                                itemBuilder: (context, secIndex) {
                                  final sec = lawSections[secIndex];
                                  final stStyle = legalSectionStatusStyleFor(sec.status);
                                  return Material(
                                    color: Colors.transparent,
                                    child: ListTile(
                                      contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 6,
                                      ),
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${sec.sectionNumber} - ${sec.displayTitle}',
                                              style: GoogleFonts.inter(
                                                color: style.color,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: stStyle.color.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              sec.statusDisplayLabel,
                                              style: GoogleFonts.inter(
                                                color: stStyle.color,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      subtitle: Text(
                                        sec.displaySimpleExplanation,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          color: AppColors.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                      trailing: const Icon(
                                        Icons.chevron_right_rounded,
                                        color: AppColors.textMuted,
                                      ),
                                      onTap: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                SectionDetailScreen(section: sec),
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        );

        if (widget.embedded) {
          return body;
        }

        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            elevation: 0,
            title: Text(
              widget.category.displayName,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: body,
        );
      },
    );
  }
}
