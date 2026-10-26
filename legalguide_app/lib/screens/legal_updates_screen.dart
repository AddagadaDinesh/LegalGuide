import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../localization/app_strings.dart';
import '../models/legal_update.dart';
import '../services/auth_service.dart';
import '../services/admin_analytics_service.dart';
import '../services/legal_update_service.dart';
import '../services/locale_service.dart';
import '../theme/app_theme.dart';
import 'legal_update_detail_screen.dart';

/// Screen for Legal Updates & Synchronization on the Home Dashboard.
///
/// Role-aware:
/// - Authenticated Administrator: Displays the full statutory review pipeline
///   ("Awaiting Review" and "Published Updates"), review cards with full details,
///   functional Approve, Reject (with mandatory reason), and Publish actions.
/// - Normal User: Displays ONLY published legal updates, unread notification banner,
///   and read-only details. No admin controls or pending updates are ever shown.
class LegalUpdatesScreen extends StatefulWidget {
  const LegalUpdatesScreen({super.key});

  @override
  State<LegalUpdatesScreen> createState() => _LegalUpdatesScreenState();
}

class _LegalUpdatesScreenState extends State<LegalUpdatesScreen> {
  // Published updates (for citizens and admin published tab)
  List<LegalUpdate> _publishedUpdates = [];
  bool _loadingPublished = true;
  DateTime? _lastUpdatedTime;

  String _formatDate(DateTime? dt) {
    return LegalUpdateService.formatDate(dt);
  }

  String get _lastUpdatedString => _formatDate(_lastUpdatedTime);

  // Admin review pipeline (only for authenticated admin)
  List<AdminPendingUpdateRecord> _adminUpdates = [];
  bool _loadingAdmin = false;
  String _selectedFilter = 'PENDING'; // 'ALL', 'PENDING', 'APPROVED', 'REJECTED'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  bool _isProcessingAction = false;
  bool _isCheckingSources = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAll({bool forceSync = false}) async {
    await Future.wait([
      _loadPublishedUpdates(forceSync: forceSync),
      if (AuthService.isAdmin) _loadAdminUpdates(),
    ]);
  }

  Future<void> _loadPublishedUpdates({bool forceSync = false}) async {
    setState(() => _loadingPublished = true);
    final updates = await LegalUpdateService.loadUpdates(forceSync: forceSync);
    final lastUpdatedTime = await LegalUpdateService.getLastUpdatedDateTime();
    if (!mounted) return;
    setState(() {
      _publishedUpdates = updates;
      _lastUpdatedTime = lastUpdatedTime;
      _loadingPublished = false;
    });
  }

  Future<void> _loadAdminUpdates() async {
    if (!AuthService.isAdmin) return;
    setState(() => _loadingAdmin = true);
    final result = await AdminAnalyticsService.fetchLegalUpdates(days: 15, reviewOnly: true);
    final lastUpdatedTime = await LegalUpdateService.getLastUpdatedDateTime();
    if (!mounted) return;
    setState(() {
      if (result.isSuccess) {
        final seen = <int>{};
        _adminUpdates = result.updates.where((u) => seen.add(u.id)).toList();
      }
      _lastUpdatedTime = lastUpdatedTime;
      _loadingAdmin = false;
    });
    await AdminAnalyticsService.refreshPendingCount();
  }

  /// Update records eligible for the review interface:
  /// 1. Must be within the 15-day retention period (based on detectedAt).
  /// 2. Must belong to the review statuses represented by this section (Pending, Approved, Rejected).
  /// Published updates are excluded.
  List<AdminPendingUpdateRecord> get _reviewUpdates {
    return _adminUpdates.where((u) => u.isWithinRetention() && u.isReviewStatus).toList();
  }

  List<AdminPendingUpdateRecord> get _filteredAdminUpdates {
    final baseList = _reviewUpdates;
    return baseList.where((u) {
      // Status filter
      if (_selectedFilter == 'PENDING' && !u.isPending) return false;
      if (_selectedFilter == 'APPROVED' && !u.isApproved) return false;
      if (_selectedFilter == 'REJECTED' && !u.isRejected) return false;

      // Search filter
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchesLaw = u.actName.toLowerCase().contains(q);
        final matchesSection = u.sectionNumber.toLowerCase().contains(q);
        final matchesTitle = u.proposedTitle.toLowerCase().contains(q);
        final matchesDesc = u.proposedSimpleExplanation.toLowerCase().contains(q);
        final matchesReason = u.changeReason.toLowerCase().contains(q);
        if (!matchesLaw && !matchesSection && !matchesTitle && !matchesDesc && !matchesReason) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  Future<void> _markAllRead() async {
    await LegalUpdateService.markAllAsRead();
    if (!mounted) return;
    setState(() {
      for (final u in _publishedUpdates) {
        u.isRead = true;
      }
    });
  }

  Future<void> _openPublishedUpdate(LegalUpdate update) async {
    if (!update.isRead) {
      await LegalUpdateService.markAsRead(update.id);
      if (!mounted) return;
      setState(() => update.isRead = true);
    }
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _UpdateDetailSheet(update: update),
    );
  }

  Future<void> _openAdminDetail(AdminPendingUpdateRecord u) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => LegalUpdateDetailScreen(update: u),
      ),
    );
    if (changed == true && mounted) {
      await _loadAll(forceSync: true);
    }
  }

  Future<void> _approveUpdate(AdminPendingUpdateRecord u) async {
    if (_isProcessingAction) return;

    final notesController = TextEditingController(text: u.adminNotes ?? '');
    final shouldApprove = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr('Approve Legal Update'),
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${u.actName} — Section ${u.sectionNumber}',
              style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              tr('Add review or verification notes (optional):'),
              style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 12),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: notesController,
              maxLines: 2,
              style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: tr('e.g., Verified against Gazette Notification...'),
                hintStyle: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12),
                filled: true,
                fillColor: const Color(0xFF0F172A),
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
              backgroundColor: const Color(0xFF3B82F6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Approve'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (shouldApprove != true) return;

    setState(() => _isProcessingAction = true);
    try {
      final res = await AdminAnalyticsService.approveUpdate(u.id, notes: notesController.text.trim());
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Update approved. Ready for publication.')),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
        await _loadAll();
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
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  Future<void> _rejectUpdate(AdminPendingUpdateRecord u) async {
    if (_isProcessingAction) return;

    final reasonController = TextEditingController();
    final shouldReject = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr('Reject Legal Update'),
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${u.actName} — Section ${u.sectionNumber}',
              style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              tr('Enter mandatory reason for rejection:'),
              style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: reasonController,
              maxLines: 3,
              style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: tr('Specify why this statutory change cannot be accepted...'),
                hintStyle: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12),
                filled: true,
                fillColor: const Color(0xFF0F172A),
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
                    content: Text(tr('Rejection reason cannot be empty.')),
                    backgroundColor: const Color(0xFFEF4444),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: Text(tr('Reject'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (shouldReject != true) return;

    setState(() => _isProcessingAction = true);
    try {
      final res = await AdminAnalyticsService.rejectUpdate(u.id, reason: reasonController.text.trim());
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Update rejected.')),
            backgroundColor: const Color(0xFFF59E0B),
            behavior: SnackBarBehavior.floating,
          ),
        );
        await _loadAll();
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
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  Future<void> _publishUpdate(AdminPendingUpdateRecord u) async {
    if (_isProcessingAction) return;

    final shouldPublish = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr('Publish Legal Update'),
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${u.actName} — Section ${u.sectionNumber}',
              style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              tr('Are you sure you want to publish this statutory update? This will update the canonical active database and make the new legal information immediately available to all mobile clients upon synchronization.'),
              style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 13, height: 1.45),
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
              backgroundColor: const Color(0xFF10B981),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Publish'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (shouldPublish != true) return;

    setState(() => _isProcessingAction = true);
    try {
      final res = await AdminAnalyticsService.publishUpdate(u.id);
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Update published successfully to mobile clients.')),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
        await _loadAll(forceSync: true);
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
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  Future<void> _checkOfficialSources() async {
    if (_isCheckingSources) return;
    setState(() => _isCheckingSources = true);
    try {
      final res = await AdminAnalyticsService.checkSources();
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Official sources checked successfully.')),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
        await _loadAll();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error'] ?? tr('Failed to check official sources.')),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isCheckingSources = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isAdmin = AuthService.isAdmin;

    return ValueListenableBuilder<String>(
      valueListenable: LocaleService.language,
      builder: (context, _, _) {
        if (isAdmin) {
          return _buildAdminLayout();
        }
        return _buildNormalUserLayout();
      },
    );
  }

  // ─────────────────────────────────────────────────────────
  // ADMIN EXPERIENCE (Tabs: Awaiting Review & Published Updates)
  // ─────────────────────────────────────────────────────────

  Widget _buildAdminLayout() {
    final pendingCount = _reviewUpdates.where((u) => u.isPending).length;
    final publishedCount = _publishedUpdates.length;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E293B),
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
          title: Row(
            children: [
              const Icon(Icons.published_with_changes_rounded, color: Color(0xFF818CF8), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Legal Updates / Synchronization'),
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: _isCheckingSources
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF818CF8)),
                    )
                  : const Icon(Icons.cloud_download_rounded, color: Color(0xFF818CF8)),
              tooltip: tr('Check Official Sources'),
              onPressed: _checkOfficialSources,
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded, color: Color(0xFF818CF8)),
              tooltip: tr('Check for updates'),
              onPressed: () => _loadAll(forceSync: true),
            ),
          ],
          bottom: TabBar(
            indicatorColor: const Color(0xFF6366F1),
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: const Color(0xFF94A3B8),
            labelStyle: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13),
            unselectedLabelStyle: GoogleFonts.inter(fontSize: 13),
            tabs: [
              Tab(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.pending_actions_rounded, size: 16),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        tr('Awaiting Review'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (pendingCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$pendingCount',
                          style: GoogleFonts.inter(color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Tab(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_rounded, size: 16),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        tr('Published Updates'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (publishedCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$publishedCount',
                          style: GoogleFonts.inter(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Awaiting Review Pipeline
            RefreshIndicator(
              onRefresh: () => _loadAll(forceSync: true),
              color: const Color(0xFF6366F1),
              backgroundColor: const Color(0xFF1E293B),
              child: _buildAdminReviewTab(),
            ),
            // Tab 2: Published Updates
            RefreshIndicator(
              onRefresh: () => _loadAll(forceSync: true),
              color: const Color(0xFF6366F1),
              backgroundColor: const Color(0xFF1E293B),
              child: _publishedUpdates.isEmpty ? _buildEmptyPublished(isDark: true) : _buildPublishedList(isDark: true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminReviewTab() {
    if (_loadingAdmin) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF6366F1)));
    }

    final eligible = _reviewUpdates;
    final allCount = eligible.length;
    final pendingCount = eligible.where((u) => u.isPending).length;
    final approvedCount = eligible.where((u) => u.isApproved).length;
    final rejectedCount = eligible.where((u) => u.isRejected).length;
    final filtered = _filteredAdminUpdates;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        // Statutory database status banner with Last Updated date
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Row(
            children: [
              const Icon(Icons.history_toggle_off_rounded, color: Color(0xFF818CF8), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${tr("Last updated")}: $_lastUpdatedString',
                  style: GoogleFonts.inter(
                    color: const Color(0xFFCBD5E1),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.3)),
                ),
                child: Text(
                  tr('Legal Database'),
                  style: GoogleFonts.inter(
                    color: const Color(0xFF818CF8),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),

        // Search bar
        Container(
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: TextField(
            controller: _searchController,
            style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
            cursorColor: const Color(0xFF6366F1),
            decoration: InputDecoration(
              hintText: tr('Search updates by law, section, title...'),
              hintStyle: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12.5),
              prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF64748B), size: 18),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, color: Color(0xFF64748B), size: 16),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
            ),
            onChanged: (val) => setState(() => _searchQuery = val.trim()),
          ),
        ),
        const SizedBox(height: 12),

        // Status Filter Chips (All, Pending, Approved, Rejected)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildFilterChip(
                label: '${tr("ALL")} ($allCount)',
                isSelected: _selectedFilter == 'ALL',
                onTap: () => setState(() => _selectedFilter = 'ALL'),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: '${tr("PENDING")} ($pendingCount)',
                isSelected: _selectedFilter == 'PENDING',
                badgeColor: const Color(0xFFF59E0B),
                onTap: () => setState(() => _selectedFilter = 'PENDING'),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: '${tr("APPROVED")} ($approvedCount)',
                isSelected: _selectedFilter == 'APPROVED',
                badgeColor: const Color(0xFF3B82F6),
                onTap: () => setState(() => _selectedFilter = 'APPROVED'),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: '${tr("REJECTED")} ($rejectedCount)',
                isSelected: _selectedFilter == 'REJECTED',
                badgeColor: const Color(0xFFEF4444),
                onTap: () => setState(() => _selectedFilter = 'REJECTED'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // List or Empty
        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: Column(
              children: [
                Icon(
                  _selectedFilter == 'PENDING' ? Icons.check_circle_outline_rounded : Icons.info_outline_rounded,
                  color: _selectedFilter == 'PENDING' ? const Color(0xFF10B981) : const Color(0xFF64748B),
                  size: 40,
                ),
                const SizedBox(height: 12),
                Text(
                  _searchQuery.isNotEmpty
                      ? tr('No legal updates matching your search.')
                      : _selectedFilter == 'PENDING'
                          ? tr('No legal updates awaiting review.')
                          : _selectedFilter == 'APPROVED'
                              ? tr('No legal updates awaiting publication.')
                              : _selectedFilter == 'PUBLISHED'
                                  ? tr('No published legal updates in review history.')
                                  : _selectedFilter == 'REJECTED'
                                      ? tr('No rejected legal updates in archive.')
                                      : tr('No legal updates found matching the selected filter.'),

                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  _selectedFilter == 'PENDING'
                      ? tr('Legal database synchronized. All statutory updates are up to date.')
                      : tr('Switch status filter above or clear search to inspect other review records.'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF334155)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.update_rounded, color: Color(0xFF818CF8), size: 14),
                      const SizedBox(width: 6),
                      Text(
                        '${tr("Last updated")}: $_lastUpdatedString',
                        style: GoogleFonts.inter(
                          color: const Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          ...filtered.map((u) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _AdminReviewCard(
                  update: u,
                  onTap: () => _openAdminDetail(u),
                  onApprove: u.isPending ? () => _approveUpdate(u) : null,
                  onReject: u.isPending ? () => _rejectUpdate(u) : null,
                  onPublish: u.isApproved ? () => _publishUpdate(u) : null,
                ),
              )),
      ],
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    Color? badgeColor,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF6366F1) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF818CF8)
                : (badgeColor != null ? badgeColor.withValues(alpha: 0.4) : const Color(0xFF334155)),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            color: isSelected ? Colors.white : (badgeColor ?? const Color(0xFF94A3B8)),
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // NORMAL USER EXPERIENCE (Strictly published updates only)
  // ─────────────────────────────────────────────────────────

  Widget _buildNormalUserLayout() {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            const Icon(Icons.campaign_rounded, color: AppColors.accent, size: 20),
            const SizedBox(width: 8),
            Text(
              tr('Legal Updates'),
              style: GoogleFonts.outfit(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        actions: [
          if (_publishedUpdates.any((u) => !u.isRead))
            TextButton(
              onPressed: _markAllRead,
              child: Text(
                tr('Mark all read'),
                style: GoogleFonts.inter(color: AppColors.accent, fontSize: 12),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.accent),
            onPressed: () => _loadPublishedUpdates(forceSync: true),
            tooltip: tr('Check for updates'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadPublishedUpdates(forceSync: true),
        color: AppColors.accent,
        backgroundColor: AppColors.surface,
        child: _loadingPublished
            ? const Center(child: CircularProgressIndicator(color: AppColors.accent))
            : _publishedUpdates.isEmpty
                ? _buildEmptyPublished(isDark: false)
                : _buildPublishedList(isDark: false),
      ),
    );
  }

  Widget _buildEmptyPublished({required bool isDark}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 48),
            ),
            const SizedBox(height: 20),
            Text(
              tr('Legal Information Up to Date'),
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                color: isDark ? Colors.white : AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr('Your LegalGuide database is synchronized.'),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: isDark ? const Color(0xFF94A3B8) : AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${tr("Last updated")}: $_lastUpdatedString',
              style: GoogleFonts.inter(
                color: isDark ? const Color(0xFF64748B) : AppColors.textMuted,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPublishedList({required bool isDark}) {
    final unreadCount = _publishedUpdates.where((u) => !u.isRead).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        // Summary banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: unreadCount > 0
                ? (isDark ? const Color(0xFF6366F1).withValues(alpha: 0.15) : AppColors.accent.withValues(alpha: 0.1))
                : (isDark ? const Color(0xFF10B981).withValues(alpha: 0.15) : AppColors.success.withValues(alpha: 0.1)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: unreadCount > 0
                  ? (isDark ? const Color(0xFF6366F1).withValues(alpha: 0.4) : AppColors.accent.withValues(alpha: 0.3))
                  : (isDark ? const Color(0xFF10B981).withValues(alpha: 0.4) : AppColors.success.withValues(alpha: 0.3)),
            ),
          ),
          child: Row(
            children: [
              Icon(
                unreadCount > 0 ? Icons.campaign_rounded : Icons.check_circle_rounded,
                color: unreadCount > 0 ? (isDark ? const Color(0xFF818CF8) : AppColors.accent) : AppColors.success,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      unreadCount > 0
                          ? '${tr("New verified legal updates")}: $unreadCount'
                          : tr('Legal Information Up to Date'),
                      style: GoogleFonts.inter(
                        color: unreadCount > 0
                            ? (isDark ? const Color(0xFF818CF8) : AppColors.accent)
                            : AppColors.success,
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                    Text(
                      '${tr("Last updated")}: $_lastUpdatedString',
                      style: GoogleFonts.inter(
                        color: isDark ? const Color(0xFF94A3B8) : AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ..._publishedUpdates.map((update) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _UpdateCard(
                update: update,
                isDark: isDark,
                onTap: () => _openPublishedUpdate(update),
              ),
            )),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────
// Admin Review Card Widget
// ─────────────────────────────────────────────────────────

class _AdminReviewCard extends StatelessWidget {
  final AdminPendingUpdateRecord update;
  final VoidCallback onTap;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onPublish;

  const _AdminReviewCard({
    required this.update,
    required this.onTap,
    this.onApprove,
    this.onReject,
    this.onPublish,
  });

  Color get _statusColor {
    if (update.isPublished) return const Color(0xFF10B981);
    if (update.isApproved) return const Color(0xFF3B82F6);
    if (update.isRejected) return const Color(0xFFEF4444);
    if (update.status == 'needs_verification') return const Color(0xFFF97316);
    return const Color(0xFFF59E0B);
  }

  String get _statusLabel {
    if (update.isPublished) return 'PUBLISHED';
    if (update.isApproved) return 'APPROVED';
    if (update.isRejected) return 'REJECTED';
    if (update.status == 'needs_verification') return 'NEEDS VERIFICATION';
    return 'PENDING REVIEW';
  }

  Color get _typeColor {
    switch (update.updateType) {
      case 'amendment':
        return const Color(0xFF3B82F6);
      case 'new_section':
        return const Color(0xFF10B981);
      case 'repeal':
        return const Color(0xFFEF4444);
      case 'penalty_change':
        return const Color(0xFFF59E0B);
      case 'new_act':
        return const Color(0xFF8B5CF6);
      case 'rule_change':
        return const Color(0xFF14B8A6);
      default:
        return const Color(0xFF6366F1);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top row: law name & status badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            update.actName,
                            style: GoogleFonts.inter(
                              color: const Color(0xFF94A3B8),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Section ${update.sectionNumber}: ${update.proposedTitle}',
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _statusColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _statusColor.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        _statusLabel,
                        style: GoogleFonts.inter(
                          color: _statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Update type and detected date pills
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: _typeColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        update.updateTypeDisplay.isNotEmpty ? update.updateTypeDisplay : update.updateType,
                        style: GoogleFonts.inter(
                          color: _typeColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (update.detectedAt != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        'Detected: ${update.detectedAt!.split('T').first}',
                        style: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 10.5),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),

                // Citizen summary explanation
                if (update.proposedSimpleExplanation.isNotEmpty)
                  Text(
                    update.proposedSimpleExplanation,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 12.5, height: 1.4),
                  ),

                // Reason for change
                if (update.changeReason.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline_rounded, color: Color(0xFF64748B), size: 14),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          update.changeReason,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),

                // Source URL link if present
                if (update.sourceUrl.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.link_rounded, color: Color(0xFF6366F1), size: 14),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          update.sourceName.isNotEmpty ? update.sourceName : update.sourceUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(color: const Color(0xFF818CF8), fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],

                // Action buttons row
                const Divider(color: Color(0xFF334155), height: 1),
                const SizedBox(height: 10),
                Row(
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        foregroundColor: const Color(0xFF818CF8),
                      ),
                      icon: const Icon(Icons.visibility_rounded, size: 15),
                      label: Text(
                        tr('Review Details'),
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      onPressed: onTap,
                    ),
                    const Spacer(),
                    if (onReject != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          side: const BorderSide(color: Color(0xFFEF4444)),
                          foregroundColor: const Color(0xFFEF4444),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.close_rounded, size: 14),
                        label: Text(tr('Reject'), style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        onPressed: onReject,
                      ),
                    if (onApprove != null) ...[
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          backgroundColor: const Color(0xFF3B82F6),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.check_rounded, size: 15),
                        label: Text(tr('Approve'), style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        onPressed: onApprove,
                      ),
                    ],
                    if (onPublish != null) ...[
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.send_rounded, size: 14),
                        label: Text(tr('Publish'), style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        onPressed: onPublish,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Published Update Card Widget (Citizen & Admin Tab)
// ─────────────────────────────────────────────────────────

class _UpdateCard extends StatelessWidget {
  final LegalUpdate update;
  final bool isDark;
  final VoidCallback onTap;

  const _UpdateCard({
    required this.update,
    required this.isDark,
    required this.onTap,
  });

  Color get _typeColor {
    switch (update.updateType) {
      case 'amendment':
        return const Color(0xFF3B82F6);
      case 'new_section':
        return AppColors.success;
      case 'repeal':
        return AppColors.warning;
      case 'penalty_change':
        return const Color(0xFFF59E0B);
      case 'new_act':
        return const Color(0xFF8B5CF6);
      case 'rule_change':
        return const Color(0xFF14B8A6);
      default:
        return AppColors.accent;
    }
  }

  IconData get _typeIcon {
    switch (update.updateType) {
      case 'amendment':
        return Icons.edit_note_rounded;
      case 'new_section':
        return Icons.add_circle_rounded;
      case 'repeal':
        return Icons.remove_circle_rounded;
      case 'penalty_change':
        return Icons.gavel_rounded;
      case 'new_act':
        return Icons.description_rounded;
      case 'rule_change':
        return Icons.rule_rounded;
      default:
        return Icons.update_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: update.isRead
                  ? (isDark ? const Color(0xFF334155) : AppColors.border)
                  : (isDark ? const Color(0xFF6366F1).withValues(alpha: 0.5) : AppColors.accent.withValues(alpha: 0.4)),
              width: update.isRead ? 1 : 1.5,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: _typeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_typeIcon, color: _typeColor, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            update.title,
                            style: GoogleFonts.inter(
                              color: isDark ? Colors.white : AppColors.textPrimary,
                              fontWeight: update.isRead ? FontWeight.w500 : FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        if (!update.isRead)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF818CF8) : AppColors.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      update.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: isDark ? const Color(0xFF94A3B8) : AppColors.textSecondary,
                        fontSize: 11.5,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: _typeColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            tr(update.updateTypeDisplay),
                            style: GoogleFonts.inter(
                              color: _typeColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          update.formattedPublishedDate,
                          style: GoogleFonts.inter(
                            color: isDark ? const Color(0xFF64748B) : AppColors.textMuted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: isDark ? const Color(0xFF64748B) : AppColors.textMuted, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Update Detail Bottom Sheet (Read-Only)
// ─────────────────────────────────────────────────────────

class _UpdateDetailSheet extends StatelessWidget {
  final LegalUpdate update;

  const _UpdateDetailSheet({required this.update});

  Color get _typeColor {
    switch (update.updateType) {
      case 'amendment':
        return const Color(0xFF3B82F6);
      case 'new_section':
        return AppColors.success;
      case 'repeal':
        return AppColors.warning;
      case 'penalty_change':
        return const Color(0xFFF59E0B);
      case 'new_act':
        return const Color(0xFF8B5CF6);
      default:
        return AppColors.accent;
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, controller) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              // Handle
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    // Header
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _typeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            tr(update.updateTypeDisplay),
                            style: GoogleFonts.inter(
                              color: _typeColor,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.verified_rounded, color: AppColors.success, size: 11),
                              const SizedBox(width: 3),
                              Text(
                                tr('Verified'),
                                style: GoogleFonts.inter(
                                  color: AppColors.success,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      update.title,
                      style: GoogleFonts.outfit(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      update.description,
                      style: GoogleFonts.inter(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Info grid
                    _DetailCard(children: [
                      if (update.affectedLawShortName.isNotEmpty || update.affectedLawName.isNotEmpty)
                        _DetailRow(
                          label: tr('Law'),
                          value: update.affectedLawShortName.isNotEmpty
                              ? update.affectedLawShortName
                              : update.affectedLawName,
                        ),
                      if (update.affectedSection.isNotEmpty)
                        _DetailRow(label: tr('Section'), value: 'Section ${update.affectedSection}'),
                      if (update.newVersion != null)
                        _DetailRow(
                          label: tr('Version'),
                          value: update.oldVersion != null
                              ? 'v${update.oldVersion} → v${update.newVersion}'
                              : 'v${update.newVersion}',
                        ),
                      if (update.effectiveDate != null && update.effectiveDate!.isNotEmpty)
                        _DetailRow(label: tr('Effective Date'), value: update.formattedEffectiveDate),
                      _DetailRow(label: tr('Updated'), value: update.formattedPublishedDate),
                      if (update.lastVerifiedAt != null && update.lastVerifiedAt!.isNotEmpty)
                        _DetailRow(label: tr('Verified'), value: update.lastVerifiedAt!),
                    ]),

                    const SizedBox(height: 14),

                    // Source
                    _DetailCard(children: [
                      _DetailRow(label: tr('Source'), value: update.officialSourceName),
                    ]),

                    const SizedBox(height: 16),

                    // Disclaimer
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline_rounded, color: AppColors.textMuted, size: 14),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr('This update has been verified by LegalGuide and sourced from official government publications.'),
                              style: GoogleFonts.inter(
                                color: AppColors.textMuted,
                                fontSize: 11,
                                height: 1.4,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DetailCard extends StatelessWidget {
  final List<Widget> children;
  const _DetailCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1)
              const Divider(color: AppColors.border, height: 16, thickness: 0.5),
          ],
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: GoogleFonts.inter(color: AppColors.textMuted, fontSize: 11.5),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: GoogleFonts.inter(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
