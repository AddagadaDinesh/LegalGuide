import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../localization/app_strings.dart';
import '../services/admin_analytics_service.dart';
import '../services/legal_update_service.dart';

/// Clean, human-friendly diff comparison models
enum _DiffLineType { added, removed, context, header }

class _DiffLine {
  final String text;
  final _DiffLineType type;
  final int? oldLine;
  final int? newLine;

  _DiffLine({
    required this.text,
    required this.type,
    this.oldLine,
    this.newLine,
  });
}

class _ParsedDiffResult {
  final List<_DiffLine> lines;
  final int additions;
  final int deletions;
  final bool hasDifferences;
  final String summaryText;

  _ParsedDiffResult({
    required this.lines,
    required this.additions,
    required this.deletions,
    required this.hasDifferences,
    required this.summaryText,
  });
}

/// Detailed view for inspecting, verifying, approving, publishing, or rejecting
/// a legal update or statutory amendment in the LegalGuide administration pipeline.
class LegalUpdateDetailScreen extends StatefulWidget {
  final AdminPendingUpdateRecord update;

  const LegalUpdateDetailScreen({
    super.key,
    required this.update,
  });

  @override
  State<LegalUpdateDetailScreen> createState() => _LegalUpdateDetailScreenState();
}

class _LegalUpdateDetailScreenState extends State<LegalUpdateDetailScreen> {
  late AdminPendingUpdateRecord _currentUpdate;
  bool _isProcessing = false;
  late final TextEditingController _notesController;
  int _selectedDiffTab = 0; // 0: Visual Changes, 1: Proposed (New), 2: Previous (Old)

  @override
  void initState() {
    super.initState();
    _currentUpdate = widget.update;
    _notesController = TextEditingController(text: _currentUpdate.adminNotes ?? '');
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Color _getStatusColor() {
    if (_currentUpdate.isPublished) return const Color(0xFF10B981);
    if (_currentUpdate.isApproved) return const Color(0xFF3B82F6);
    if (_currentUpdate.isRejected) return const Color(0xFFEF4444);
    if (_currentUpdate.status == 'needs_verification') return const Color(0xFFF97316);
    return const Color(0xFFF59E0B);
  }

  String _getStatusLabel() {
    if (_currentUpdate.isPublished) return tr('PUBLISHED');
    if (_currentUpdate.isApproved) return tr('APPROVED — READY TO PUBLISH');
    if (_currentUpdate.isRejected) return tr('REJECTED');
    if (_currentUpdate.status == 'needs_verification') return tr('NEEDS VERIFICATION');
    return tr('PENDING REVIEW');
  }

  _ParsedDiffResult _parseDiff(AdminPendingUpdateRecord u) {
    final rawDiff = u.detectedDiff.trim();
    final existing = u.existingLegalText.trim();
    final proposed = u.proposedLegalText.trim();

    // 1. Identical text check
    if (existing.isNotEmpty && proposed.isNotEmpty && existing == proposed) {
      return _ParsedDiffResult(
        lines: [],
        additions: 0,
        deletions: 0,
        hasDifferences: false,
        summaryText: tr('No statutory wording differences detected between versions.'),
      );
    }

    final diffLines = <_DiffLine>[];
    int additions = 0;
    int deletions = 0;

    // 2. Parse structured unified diff if present
    if (rawDiff.isNotEmpty && (rawDiff.contains('---') || rawDiff.contains('+++') || rawDiff.contains('@@'))) {
      final rawLines = rawDiff.split('\n');
      int oldCounter = 1;
      int newCounter = 1;

      for (final line in rawLines) {
        if (line.startsWith('---') || line.startsWith('+++')) {
          continue; // skip technical file headers
        } else if (line.startsWith('@@')) {
          diffLines.add(_DiffLine(text: line, type: _DiffLineType.header));
        } else if (line.startsWith('+')) {
          additions++;
          diffLines.add(_DiffLine(text: line.substring(1), type: _DiffLineType.added, newLine: newCounter++));
        } else if (line.startsWith('-')) {
          deletions++;
          diffLines.add(_DiffLine(text: line.substring(1), type: _DiffLineType.removed, oldLine: oldCounter++));
        } else {
          final content = line.startsWith(' ') ? line.substring(1) : line;
          diffLines.add(_DiffLine(text: content, type: _DiffLineType.context, oldLine: oldCounter++, newLine: newCounter++));
        }
      }
    } else if (existing.isEmpty && proposed.isNotEmpty) {
      // 3. New section
      final pLines = proposed.split('\n');
      additions = pLines.length;
      for (int i = 0; i < pLines.length; i++) {
        diffLines.add(_DiffLine(text: pLines[i], type: _DiffLineType.added, newLine: i + 1));
      }
    } else {
      // 4. Line-level difference
      final oldLines = existing.split('\n');
      final newLines = proposed.split('\n');
      final oldSet = oldLines.toSet();
      final newSet = newLines.toSet();

      for (int i = 0; i < oldLines.length; i++) {
        final l = oldLines[i];
        if (!newSet.contains(l)) {
          deletions++;
          diffLines.add(_DiffLine(text: l, type: _DiffLineType.removed, oldLine: i + 1));
        }
      }
      for (int i = 0; i < newLines.length; i++) {
        final l = newLines[i];
        if (!oldSet.contains(l)) {
          additions++;
          diffLines.add(_DiffLine(text: l, type: _DiffLineType.added, newLine: i + 1));
        } else {
          diffLines.add(_DiffLine(text: l, type: _DiffLineType.context, newLine: i + 1));
        }
      }
    }

    final hasDiff = additions > 0 || deletions > 0 || existing != proposed;
    String summary;
    if (!hasDiff) {
      summary = tr('No statutory wording differences detected between versions.');
    } else if (existing.isEmpty) {
      summary = tr('Newly introduced legal provision. All text constitutes new statutory law.');
    } else if (additions > 0 && deletions > 0) {
      summary = '$additions ${tr("line(s) added")}, $deletions ${tr("line(s) removed or substituted")}.';
    } else if (additions > 0) {
      summary = '$additions ${tr("new line(s) added to statutory text")}.';
    } else if (deletions > 0) {
      summary = '$deletions ${tr("line(s) repealed or removed from active text")}.';
    } else {
      summary = tr('Statutory wording modifications detected.');
    }

    return _ParsedDiffResult(
      lines: diffLines,
      additions: additions,
      deletions: deletions,
      hasDifferences: hasDiff,
      summaryText: summary,
    );
  }

  Future<void> _launchSourceUrl() async {
    final url = _currentUpdate.sourceUrl;
    if (url.isEmpty || !url.startsWith('http')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('No valid source URL available for this update.')),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final uri = Uri.parse(url);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw Exception('Cannot launch URL');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${tr("Could not open source URL")}: $e'),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _approve() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    final notes = _notesController.text.trim();
    try {
      final res = await AdminAnalyticsService.approveUpdate(_currentUpdate.id, notes: notes);
      if (!mounted) return;

      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Update approved. Ready for publication.')),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error'] ?? tr('Approval failed.')),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _publish() async {
    if (_isProcessing) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.cloud_upload_rounded, color: Color(0xFF3B82F6), size: 22),
            const SizedBox(width: 10),
            Text(tr('Publish Legal Update'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          tr('Publishing will update the canonical law database, create user-visible update notifications, and synchronize with mobile users.\n\nProceed with publication?'),
          style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancel'), style: GoogleFonts.inter(color: const Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF3B82F6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Publish'), style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isProcessing = true);
    try {
      final res = await AdminAnalyticsService.publishUpdate(_currentUpdate.id);
      if (!mounted) return;

      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Update published successfully.')),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error'] ?? tr('Publication failed.')),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _reject() async {
    if (_isProcessing) return;

    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.close_rounded, color: Color(0xFFEF4444), size: 22),
            const SizedBox(width: 10),
            Text(tr('Reject Legal Update'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Enter a clear mandatory reason for rejecting this update:'),
              style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 13),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonController,
              maxLines: 3,
              style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFF0F172A),
                hintText: tr('e.g., Gazette notification does not match proposed wording...'),
                hintStyle: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancel'), style: GoogleFonts.inter(color: const Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              if (reasonController.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text(tr('A rejection reason is required.')),
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: Text(tr('Reject Update'), style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isProcessing = true);
    try {
      final res = await AdminAnalyticsService.rejectUpdate(_currentUpdate.id, reason: reasonController.text.trim());
      if (!mounted) return;

      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Update rejected.')),
            backgroundColor: const Color(0xFFF59E0B),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error'] ?? tr('Rejection failed.')),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = _currentUpdate;
    final statusColor = _getStatusColor();
    final statusLabel = _getStatusLabel();
    final diffResult = _parseDiff(u);

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E293B),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          tooltip: tr('Back to Updates'),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Legal Update Review'),
              style: GoogleFonts.outfit(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text(
              '${u.actName} §${u.sectionNumber}',
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 11),
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 14, top: 12, bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: statusColor.withValues(alpha: 0.5)),
            ),
            child: Text(
              statusLabel,
              style: GoogleFonts.inter(
                color: statusColor,
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── SECTION A: Legal Update Information ───────────────────────────
            _buildSectionContainer(
              title: tr('Legal Update Information'),
              icon: Icons.gavel_rounded,
              children: [
                _buildInfoRow(tr('Law / Legislation Title'), u.actName.isNotEmpty ? u.actName : tr('Not available')),
                _buildInfoRow(tr('Section & Title'), 'Section ${u.sectionNumber}: ${u.proposedTitle}'),
                _buildInfoRow(tr('Legal Category'), u.categoryName.isNotEmpty ? u.categoryName : tr('Not available')),
                _buildInfoRow(tr('Jurisdiction'), u.jurisdiction.isNotEmpty ? u.jurisdiction : 'India (Central / Union Jurisdiction)'),
                _buildInfoRow(
                  tr('Description / Scope'),
                  u.lawDescription.isNotEmpty ? u.lawDescription : tr('Not available'),
                ),
                _buildInfoRow(tr('Update Type'), u.updateTypeDisplay.isNotEmpty ? u.updateTypeDisplay : u.updateType),
                _buildInfoRow(tr('Commencement Status'), u.commencementStatus.isNotEmpty ? u.commencementStatus : tr('In Force')),
                const Divider(color: Color(0xFF334155), height: 18),
                // Version details
                _buildInfoRow(
                  tr('Previous Version'),
                  u.previousVersion != null ? 'v${u.previousVersion}.0' : tr('Not available'),
                ),
                _buildInfoRow(
                  tr('New Version'),
                  u.approvedVersion != null ? 'v${u.approvedVersion}.0' : tr('Not available'),
                ),
                const SizedBox(height: 6),
                // Official Source Link
                InkWell(
                  onTap: _launchSourceUrl,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Official Source & Reference'),
                                style: GoogleFonts.inter(color: const Color(0xFFA5B4FC), fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                u.sourceName.isNotEmpty ? u.sourceName : tr('India Code / Gazette of India'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
                              ),
                              if (u.sourceUrl.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  u.sourceUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(color: const Color(0xFF818CF8), fontSize: 11),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const Icon(Icons.open_in_new_rounded, color: Color(0xFFA5B4FC), size: 18),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ── SECTION B: Human-Friendly Diff & Comparison ──────────────────
            _buildDiffSection(u, diffResult),
            const SizedBox(height: 16),

            // ── SECTION C: Penalties & Legal Consequences ─────────────────────
            _buildSectionContainer(
              title: tr('Penalties & Legal Consequences'),
              icon: Icons.warning_amber_rounded,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.gavel_rounded, color: Color(0xFFF87171), size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          u.proposedPunishment.isNotEmpty ? u.proposedPunishment : tr('No specific criminal penalties defined.'),
                          style: GoogleFonts.inter(color: const Color(0xFFFCA5A5), fontSize: 13, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ── SECTION D: Dedicated Review History & Audit Trail ─────────────
            _buildSectionContainer(
              title: tr('Review History & Audit Trail'),
              icon: Icons.history_edu_rounded,
              children: [
                _buildVerificationNotice(),
                const SizedBox(height: 12),
                _buildInfoRow(tr('Current Review Status'), statusLabel),
                _buildInfoRow(tr('Created / Detected Time'), LegalUpdateService.formatDateTimeString(u.detectedAt)),
                _buildInfoRow(
                  tr('Reviewed By'),
                  u.reviewedBy != null && u.reviewedBy!.isNotEmpty ? u.reviewedBy! : tr('Not available'),
                ),
                _buildInfoRow(tr('Review Time'), LegalUpdateService.formatDateTimeString(u.reviewedAt)),
                _buildInfoRow(
                  tr('Approved By'),
                  u.verifiedBy != null && u.verifiedBy!.isNotEmpty
                      ? u.verifiedBy!
                      : (u.isApproved || u.isPublished ? (u.reviewedBy ?? tr('Not available')) : tr('Not available')),
                ),
                _buildInfoRow(
                  tr('Approval Time'),
                  LegalUpdateService.formatDateTimeString(u.verifiedAt ?? (u.isApproved || u.isPublished ? u.reviewedAt : null)),
                ),
                _buildInfoRow(
                  tr('Published By'),
                  u.publishedBy != null && u.publishedBy!.isNotEmpty ? u.publishedBy! : tr('Not available'),
                ),
                _buildInfoRow(tr('Publication Time'), LegalUpdateService.formatDateTimeString(u.publishedAt)),
                if (u.isRejected) ...[
                  const Divider(color: Color(0xFF334155), height: 18),
                  _buildInfoRow(
                    tr('Rejection Decision By'),
                    u.reviewedBy != null && u.reviewedBy!.isNotEmpty ? u.reviewedBy! : tr('Not available'),
                  ),
                  _buildInfoRow(tr('Rejection Time'), LegalUpdateService.formatDateTimeString(u.reviewedAt)),
                  _buildInfoRow(
                    tr('Rejection Reason'),
                    u.adminNotes != null && u.adminNotes!.isNotEmpty ? u.adminNotes! : tr('Not available'),
                  ),
                ],
                const Divider(color: Color(0xFF334155), height: 18),
                _buildInfoRow(
                  tr('Previous Version'),
                  u.previousVersion != null ? 'Version ${u.previousVersion}.0' : tr('Not available'),
                ),
                _buildInfoRow(
                  tr('Published Version'),
                  u.approvedVersion != null ? 'Version ${u.approvedVersion}.0' : tr('Not available'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ── Admin Notes Input (if not published) ─────────────────────────
            if (!u.isPublished) ...[
              _buildSectionContainer(
                title: tr('Administrator Verification Notes'),
                icon: Icons.edit_note_rounded,
                children: [
                  TextField(
                    controller: _notesController,
                    enabled: !_isProcessing,
                    maxLines: 2,
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: const Color(0xFF0F172A),
                      hintText: tr('Add review, verification, or gazette cross-check notes...'),
                      hintStyle: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12.5),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
            ],

            // ── Actions ──────────────────────────────────────────────────────
            _buildActionButtons(),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // DIFF COMPARISON COMPONENT (Structured, accessible, human-friendly)
  // ─────────────────────────────────────────────────────────

  Widget _buildDiffSection(AdminPendingUpdateRecord u, _ParsedDiffResult diffResult) {
    return _buildSectionContainer(
      title: tr('Detected Diff Comparison'),
      icon: Icons.compare_arrows_rounded,
      children: [
        // Tab switcher: Visual Diff | Full Proposed Text | Full Previous Text
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Row(
            children: [
              _buildDiffTabButton(0, tr('Visual Changes'), Icons.difference_rounded),
              _buildDiffTabButton(1, tr('Updated Version'), Icons.add_circle_outline_rounded),
              _buildDiffTabButton(2, tr('Previous Version'), Icons.history_rounded),
            ],
          ),
        ),

        if (_selectedDiffTab == 0) ...[
          // Sub-card 1: What Changed
          _buildWhatChangedCard(u, diffResult),
          const SizedBox(height: 12),

          // Sub-card 2: Why it Matters
          _buildWhyItMattersCard(u),
          const SizedBox(height: 12),

          // Sub-card 3: Highlighted Diff
          if (!diffResult.hasDifferences)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF10B981), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('No differences detected. Statutory wording in both versions is identical.'),
                      style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 13),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Text(
              tr('Line-by-Line Statutory Comparison:'),
              style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 380),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: diffResult.lines.map((l) => _buildDiffLineItem(l)).toList(),
                  ),
                ),
              ),
            ),
          ],
        ] else if (_selectedDiffTab == 1) ...[
          // Full Proposed Version
          _buildFullTextCard(
            title: '${tr("Updated Version")} (v${u.approvedVersion ?? 2}.0)',
            text: u.proposedLegalText.isNotEmpty ? u.proposedLegalText : tr('Not available'),
            color: const Color(0xFF10B981),
            badgeLabel: tr('Official Proposed Text'),
          ),
        ] else ...[
          // Full Previous Version
          _buildFullTextCard(
            title: '${tr("Previous Version")} (v${u.previousVersion ?? 1}.0)',
            text: u.existingLegalText.isNotEmpty
                ? u.existingLegalText
                : tr('Prior wording was not recorded in database or this is a newly introduced provision.'),
            color: const Color(0xFF94A3B8),
            badgeLabel: tr('Active Law Snapshot'),
          ),
        ],
      ],
    );
  }

  Widget _buildDiffTabButton(int index, String title, IconData icon) {
    final isSelected = _selectedDiffTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedDiffTab = index),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF6366F1) : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: isSelected ? Colors.white : const Color(0xFF94A3B8)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: isSelected ? Colors.white : const Color(0xFF94A3B8),
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWhatChangedCard(AdminPendingUpdateRecord u, _ParsedDiffResult diffResult) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline_rounded, color: Color(0xFF818CF8), size: 16),
              const SizedBox(width: 6),
              Text(
                tr('What Changed'),
                style: GoogleFonts.inter(color: const Color(0xFF818CF8), fontSize: 12, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              if (diffResult.additions > 0)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    '+${diffResult.additions} added',
                    style: GoogleFonts.inter(color: const Color(0xFF6EE7B7), fontSize: 10.5, fontWeight: FontWeight.bold),
                  ),
                ),
              if (diffResult.deletions > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    '-${diffResult.deletions} removed',
                    style: GoogleFonts.inter(color: const Color(0xFFFCA5A5), fontSize: 10.5, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            diffResult.summaryText,
            style: GoogleFonts.inter(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          if (u.proposedAmendmentInfo.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              u.proposedAmendmentInfo,
              style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 12, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWhyItMattersCard(AdminPendingUpdateRecord u) {
    // Only display rationale if supported by actual data; do not invent interpretations
    final hasReason = u.changeReason.isNotEmpty;
    final hasPunishment = u.proposedPunishment.isNotEmpty;
    final hasExplanation = u.proposedSimpleExplanation.isNotEmpty;

    String reasonText = '';
    if (hasReason) {
      reasonText = u.changeReason;
    } else if (hasExplanation) {
      reasonText = u.proposedSimpleExplanation;
    } else if (hasPunishment) {
      reasonText = '${tr("Defines updated penalties and statutory consequences")}: ${u.proposedPunishment}';
    } else {
      reasonText = tr('Specific legislative rationale not provided in the official notification. Refer to the statutory text below.');
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.lightbulb_outline_rounded, color: Color(0xFFF59E0B), size: 16),
              const SizedBox(width: 6),
              Text(
                tr('Why It Matters'),
                style: GoogleFonts.inter(color: const Color(0xFFF59E0B), fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            reasonText,
            style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 12.5, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildDiffLineItem(_DiffLine line) {
    if (line.type == _DiffLineType.header) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF334155).withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          line.text,
          style: GoogleFonts.jetBrainsMono(color: const Color(0xFF94A3B8), fontSize: 11, fontStyle: FontStyle.italic),
        ),
      );
    }

    final isAdded = line.type == _DiffLineType.added;
    final isRemoved = line.type == _DiffLineType.removed;

    Color bgColor = Colors.transparent;
    Color textColor = const Color(0xFFCBD5E1);
    Color borderColor = Colors.transparent;
    String prefix = ' ';

    if (isAdded) {
      bgColor = const Color(0xFF10B981).withValues(alpha: 0.12);
      borderColor = const Color(0xFF10B981);
      textColor = const Color(0xFF6EE7B7);
      prefix = '+';
    } else if (isRemoved) {
      bgColor = const Color(0xFFEF4444).withValues(alpha: 0.12);
      borderColor = const Color(0xFFEF4444);
      textColor = const Color(0xFFFCA5A5);
      prefix = '-';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(3),
        border: Border(left: BorderSide(color: borderColor, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 16,
            child: Text(
              prefix,
              style: GoogleFonts.jetBrainsMono(
                color: textColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Expanded(
            child: Text(
              line.text,
              softWrap: true,
              style: GoogleFonts.jetBrainsMono(
                color: textColor,
                fontSize: 12,
                height: 1.45,
                decoration: isRemoved ? TextDecoration.lineThrough : TextDecoration.none,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFullTextCard({
    required String title,
    required String text,
    required Color color,
    required String badgeLabel,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(color: color, fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badgeLabel,
                  style: GoogleFonts.inter(color: color, fontSize: 10, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: SelectableText(
                text,
                style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 13, height: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // GENERAL SECTION HELPERS
  // ─────────────────────────────────────────────────────────

  Widget _buildSectionContainer({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: const Color(0xFF818CF8), size: 18),
              const SizedBox(width: 8),
              Text(
                title,
                style: GoogleFonts.inter(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const Divider(color: Color(0xFF334155), height: 20),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: GoogleFonts.inter(color: const Color(0xFFE2E8F0), fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerificationNotice() {
    final vStatus = _currentUpdate.verificationStatus.toLowerCase();
    Color bgColor;
    Color borderColor;
    IconData icon;
    String title;
    String desc;

    if (vStatus == 'verified') {
      bgColor = const Color(0xFF10B981).withValues(alpha: 0.12);
      borderColor = const Color(0xFF10B981).withValues(alpha: 0.4);
      icon = Icons.verified_rounded;
      title = tr('Authoritative Government Source Verified');
      desc = _currentUpdate.verificationNotes.isNotEmpty
          ? _currentUpdate.verificationNotes
          : tr('Verified against official gazette notification / India Code statutory records.');
    } else if (vStatus == 'needs_recheck' || vStatus == 'source_limited') {
      bgColor = const Color(0xFFF97316).withValues(alpha: 0.12);
      borderColor = const Color(0xFFF97316).withValues(alpha: 0.4);
      icon = Icons.warning_amber_rounded;
      title = tr('Source Available — Manual Verification Required');
      desc = _currentUpdate.verificationNotes.isNotEmpty
          ? _currentUpdate.verificationNotes
          : tr('Source is accessible but notification requires manual verification before publishing.');
    } else {
      bgColor = const Color(0xFFEF4444).withValues(alpha: 0.12);
      borderColor = const Color(0xFFEF4444).withValues(alpha: 0.4);
      icon = Icons.error_outline_rounded;
      title = tr('Staged / Unverified Record');
      desc = tr('This record has not yet been verified against an official government gazette. Inspect source before approving.');
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: borderColor, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 11.5, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    final u = _currentUpdate;

    if (u.isPending) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: _isProcessing
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_circle_outline_rounded, size: 18),
                  label: Text(
                    tr('Approve Update'),
                    style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _isProcessing ? null : _approve,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFEF4444)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: Text(
                    tr('Reject Update'),
                    style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _isProcessing ? null : _reject,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF94A3B8),
                side: const BorderSide(color: Color(0xFF475569)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Back to Updates'), style: GoogleFonts.inter(fontSize: 13)),
            ),
          ),
        ],
      );
    } else if (u.isApproved) {
      return Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF3B82F6),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: _isProcessing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.cloud_upload_rounded, size: 18),
              label: Text(
                tr('Publish to Canonical Database & Sync'),
                style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.bold),
              ),
              onPressed: _isProcessing ? null : _publish,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFEF4444)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: Text(tr('Reject'), style: GoogleFonts.inter(fontSize: 13)),
                  onPressed: _isProcessing ? null : _reject,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF94A3B8),
                    side: const BorderSide(color: Color(0xFF475569)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('Back to Updates'), style: GoogleFonts.inter(fontSize: 13)),
                ),
              ),
            ],
          ),
        ],
      );
    } else {
      // Published or Rejected
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF94A3B8),
            side: const BorderSide(color: Color(0xFF475569)),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.arrow_back_rounded, size: 16),
          label: Text(tr('Back to Updates'), style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w600)),
          onPressed: () => Navigator.pop(context),
        ),
      );
    }
  }
}
