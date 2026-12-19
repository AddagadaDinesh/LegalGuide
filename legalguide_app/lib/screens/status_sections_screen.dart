import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../localization/app_strings.dart';
import '../models/category.dart';
import '../models/law.dart';
import '../models/legal_section.dart';
import '../repositories/legal_data_repository.dart';
import '../services/analytics_service.dart';
import '../services/bookmark_service.dart';
import '../services/locale_service.dart';
import '../services/view_count_service.dart';
import '../theme/app_theme.dart';
import '../utils/section_lookup.dart';
import '../widgets/legal_section_card.dart';
import 'section_detail_screen.dart';

/// Dedicated screen displaying only legal sections belonging to a single
/// status ('current', 'amended', 'historical', 'repealed'), grouped by Law / Act.
class StatusSectionsScreen extends StatefulWidget {
  final String statusKey;
  final int? categoryId;

  const StatusSectionsScreen({
    super.key,
    required this.statusKey,
    this.categoryId,
  });

  @override
  State<StatusSectionsScreen> createState() => _StatusSectionsScreenState();
}

class _StatusSectionsScreenState extends State<StatusSectionsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _loading = true;
  List<LegalSection> _sections = [];
  SectionLookup? _lookup;
  Set<int> _bookmarkedIds = {};
  Map<int, int> _viewCounts = {};

  @override
  void initState() {
    super.initState();
    AnalyticsService.trackFeature('status_group_${widget.statusKey}');
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final results = await Future.wait([
      LegalDataRepository.loadCategories(),
      LegalDataRepository.loadLaws(),
      LegalDataRepository.loadSections(status: widget.statusKey),
      BookmarkService.getBookmarkedIds(),
      ViewCountService.getAllCounts(),
    ]);

    if (!mounted) return;
    final categories = results[0] as List<Category>;
    final laws = results[1] as List<Law>;
    final rawSections = results[2] as List<LegalSection>;
    final bookmarks = results[3] as Set<int>;
    final counts = results[4] as Map<int, int>;
    final lookup = SectionLookup(laws, categories);

    final targetStatus = widget.statusKey.trim().toLowerCase();
    final filtered = rawSections.where((s) {
      if (s.status.trim().toLowerCase() != targetStatus) return false;
      if (widget.categoryId != null) {
        final cat = lookup.categoryFor(s);
        if (cat?.id != widget.categoryId) return false;
      }
      return true;
    }).toList();

    setState(() {
      _sections = filtered;
      _lookup = lookup;
      _bookmarkedIds = bookmarks;
      _viewCounts = counts;
      _loading = false;
    });
  }

  List<LegalSection> get _filteredSections {
    final lookup = _lookup;
    if (lookup == null) return [];
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _sections;
    return _sections.where((s) {
      final lawName = lookup.lawFor(s)?.displayName.toLowerCase() ?? s.lawName.toLowerCase();
      final lawShort = lookup.lawShortNameFor(s).toLowerCase();
      return s.sectionNumber.toLowerCase().contains(q) ||
          s.displayTitle.toLowerCase().contains(q) ||
          s.title.toLowerCase().contains(q) ||
          s.displaySimpleExplanation.toLowerCase().contains(q) ||
          s.amendmentInfo.toLowerCase().contains(q) ||
          (s.previousVersionRef?.toLowerCase().contains(q) ?? false) ||
          lawName.contains(q) ||
          lawShort.contains(q);
    }).toList();
  }

  Future<void> _toggleBookmark(int sectionId) async {
    await BookmarkService.toggle(sectionId);
    final bookmarks = await BookmarkService.getBookmarkedIds();
    if (mounted) setState(() => _bookmarkedIds = bookmarks);
  }

  Future<void> _openSection(LegalSection section) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SectionDetailScreen(section: section)),
    );
    final bookmarks = await BookmarkService.getBookmarkedIds();
    final counts = await ViewCountService.getAllCounts();
    if (mounted) {
      setState(() {
        _bookmarkedIds = bookmarks;
        _viewCounts = counts;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = legalSectionStatusStyleFor(widget.statusKey);

    return ValueListenableBuilder<String>(
      valueListenable: LocaleService.language,
      builder: (context, lang, _) {
        final lookup = _lookup;
        final filtered = _filteredSections;

        // Group filtered sections by Law ID preserving encounter order
        final groupedByLaw = <int, List<LegalSection>>{};
        for (final sec in filtered) {
          groupedByLaw.putIfAbsent(sec.lawId, () => []).add(sec);
        }

        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              tr(style.title),
              style: GoogleFonts.outfit(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          body: SafeArea(
            child: _loading || lookup == null
                ? Center(child: CircularProgressIndicator(color: style.color))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    children: [
                      // Status Explanation Banner
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: style.color.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: style.color.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: style.color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(style.icon, color: style.color, size: 24),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr(style.title),
                                    style: GoogleFonts.outfit(
                                      color: style.color,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    tr(style.explanation),
                                    style: GoogleFonts.inter(
                                      color: AppColors.textPrimary,
                                      fontSize: 13,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${filtered.length} ${tr(filtered.length == 1 ? "section" : "sections")} · ${groupedByLaw.length} ${tr(groupedByLaw.length == 1 ? "Act" : "Acts")}',
                                    style: GoogleFonts.inter(
                                      color: style.color,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Search within this status group
                      TextField(
                        controller: _searchController,
                        style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 14),
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: tr('Search acts, section numbers, titles...'),
                          hintStyle: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 13),
                          prefixIcon: Icon(Icons.search_rounded, color: style.color),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18, color: AppColors.textMuted),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: AppColors.surface,
                          contentPadding: const EdgeInsets.symmetric(vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            borderSide: BorderSide(color: style.color, width: 1.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      if (groupedByLaw.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 36),
                          child: Column(
                            children: [
                              const Icon(Icons.search_off_rounded, size: 42, color: AppColors.textMuted),
                              const SizedBox(height: 10),
                              Text(
                                tr('No legal sections found in this group.'),
                                style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 13.5),
                              ),
                            ],
                          ),
                        )
                      else
                        for (final entry in groupedByLaw.entries) ...[
                          _buildLawGroupHeader(
                            law: lookup.lawFor(entry.value.first),
                            fallbackLawName: entry.value.first.lawName,
                            categoryName: lookup.categoryNameFor(entry.value.first),
                            sectionCount: entry.value.length,
                            statusColor: style.color,
                          ),
                          const SizedBox(height: 8),
                          for (final section in entry.value)
                            LegalSectionCard(
                              section: section,
                              lawShortName: lookup.lawShortNameFor(section),
                              breadcrumb: lookup.breadcrumbFor(section),
                              isBookmarked: _bookmarkedIds.contains(section.id),
                              isFrequentlyViewed:
                                  (_viewCounts[section.id] ?? 0) >= ViewCountService.frequentThreshold,
                              accentColor: categoryStyleFor(lookup.categoryNameFor(section)).color,
                              onBookmarkToggle: () => _toggleBookmark(section.id),
                              onTap: () => _openSection(section),
                            ),
                          const SizedBox(height: 8),
                        ],
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _buildLawGroupHeader({
    required Law? law,
    required String fallbackLawName,
    required String categoryName,
    required int sectionCount,
    required Color statusColor,
  }) {
    final lawTitle = law?.displayName ?? fallbackLawName;
    final shortName = law?.displayShortName ?? '';
    final yearText = law?.year != null ? ' (${law!.year})' : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(Icons.account_balance_rounded, size: 18, color: statusColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lawTitle,
                  style: GoogleFonts.outfit(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                if (categoryName.isNotEmpty || shortName.isNotEmpty)
                  Text(
                    [
                      if (categoryName.isNotEmpty) categoryName,
                      if (shortName.isNotEmpty) '$shortName$yearText',
                    ].join(' · '),
                    style: GoogleFonts.inter(
                      color: AppColors.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '$sectionCount',
              style: GoogleFonts.inter(
                color: statusColor,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
