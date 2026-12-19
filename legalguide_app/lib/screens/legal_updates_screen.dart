import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/legal_awareness_data.dart';
import '../localization/app_strings.dart';
import '../models/legal_update.dart';
import '../repositories/legal_data_repository.dart';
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
  List<Map<String, dynamic>> _adminAwarenessTopics = [];
  String _selectedPipelineCategory = 'STATUTORY'; // 'STATUTORY', 'AWARENESS'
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
    final results = await Future.wait([
      AdminAnalyticsService.fetchLegalUpdates(days: 15, reviewOnly: true),
      AdminAnalyticsService.fetchAdminAwarenessTopics(),
    ]);
    final lastUpdatedTime = await LegalUpdateService.getLastUpdatedDateTime();
    if (!mounted) return;
    setState(() {
      final updateResult = results[0] as AdminPendingUpdatesResult;
      if (updateResult.isSuccess) {
        final seen = <int>{};
        _adminUpdates = updateResult.updates.where((u) => seen.add(u.id)).toList();
      }
      _adminAwarenessTopics = results[1] as List<Map<String, dynamic>>;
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

  List<Map<String, dynamic>> get _filteredAdminAwarenessTopics {
    return _adminAwarenessTopics.where((t) {
      final status = (t['status'] as String? ?? '').toLowerCase();
      if (_selectedFilter == 'PENDING' && status != 'pending_review') return false;
      if (_selectedFilter == 'APPROVED' && status != 'approved') return false;
      if (_selectedFilter == 'REJECTED' && status != 'rejected') return false;
      if (_selectedFilter == 'PUBLISHED' && status != 'published') return false;

      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final title = (t['title'] as String? ?? '').toLowerCase();
        final subtitle = (t['subtitle'] as String? ?? '').toLowerCase();
        final source = (t['official_source_name'] as String? ?? '').toLowerCase();
        if (!title.contains(q) && !subtitle.contains(q) && !source.contains(q)) {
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
      try {
        await LegalDataRepository.syncAll();
      } catch (e) {
        debugPrint('[LegalUpdatesScreen] SQLite sync error after detail return: $e');
      }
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
        // 1. Immediately trigger SQLite database synchronization
        bool syncSuccess = false;
        try {
          syncSuccess = await LegalDataRepository.syncAll();
        } catch (e) {
          debugPrint('[LegalUpdatesScreen] Immediate SQLite sync error after publish: $e');
        }

        // 2. Refresh published legal update notifications & admin updates
        await _loadPublishedUpdates(forceSync: true);
        if (AuthService.isAdmin) {
          await _loadAdminUpdates();
        }

        if (!mounted) return;
        // 3. Do not show successful synchronization status if synchronization failed
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(syncSuccess
                ? (res['message'] ?? tr('Update published and synchronized successfully.'))
                : tr('Update published, but local database synchronization failed. It will retry automatically.')),
            backgroundColor: syncSuccess ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
            behavior: SnackBarBehavior.floating,
          ),
        );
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

  Future<void> _approveAwareness(Map<String, dynamic> t) async {
    if (_isProcessingAction) return;
    final topicId = t['id'] as int;
    final title = t['title'] as String? ?? 'Awareness Topic';

    final shouldApprove = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr('Approve Awareness Topic'),
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          '${tr("Approve")} "$title" ${tr("for publication to all users?")}',
          style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 13),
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
      final res = await AdminAnalyticsService.approveAwarenessTopic(topicId);
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Awareness topic approved. Ready for publication.')),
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

  Future<void> _rejectAwareness(Map<String, dynamic> t) async {
    if (_isProcessingAction) return;
    final topicId = t['id'] as int;
    final title = t['title'] as String? ?? 'Awareness Topic';
    final reasonController = TextEditingController();

    final shouldReject = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr('Reject Awareness Topic'),
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${tr("Topic")}: $title',
              style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              tr('Reason for rejection (mandatory):'),
              style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 12),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: reasonController,
              maxLines: 2,
              style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: tr('Enter rejection reason...'),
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
              if (reasonController.text.trim().isEmpty) return;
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
      final res = await AdminAnalyticsService.rejectAwarenessTopic(topicId, reason: reasonController.text.trim());
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? tr('Awareness topic rejected.')),
            backgroundColor: const Color(0xFFEF4444),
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

  Future<void> _publishAwareness(Map<String, dynamic> t) async {
    if (_isProcessingAction) return;
    final topicId = t['id'] as int;
    final title = t['title'] as String? ?? 'Awareness Topic';

    final shouldPublish = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tr('Publish Awareness Topic'),
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          '${tr("Publish")} "$title" ${tr("to all users? It will become visible on all phones upon synchronization without updating the APK.")}',
          style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 13, height: 1.45),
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
      final res = await AdminAnalyticsService.publishAwarenessTopic(topicId);
      if (!mounted) return;
      if (res['success'] == true) {
        bool syncSuccess = false;
        try {
          syncSuccess = await LegalDataRepository.syncAll();
          await LegalAwarenessData.refreshFromDb();
        } catch (e) {
          debugPrint('[LegalUpdatesScreen] Sync error after awareness publish: $e');
        }

        await _loadAll(forceSync: true);

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(syncSuccess
                ? (res['message'] ?? tr('Awareness topic published and synchronized successfully.'))
                : tr('Topic published, but local database synchronization failed. It will retry automatically.')),
            backgroundColor: syncSuccess ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
            behavior: SnackBarBehavior.floating,
          ),
        );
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

  Future<void> _showCreateProposalDialog() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1E293B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Propose New Content'),
                style: GoogleFonts.outfit(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Proposed items enter the Admin Review pipeline as Pending. Once approved and published, they synchronize to all users.'),
                style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 12.5),
              ),
              const SizedBox(height: 18),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFF6366F1).withValues(alpha: 0.15), shape: BoxShape.circle),
                  child: const Icon(Icons.gavel_rounded, color: Color(0xFF818CF8)),
                ),
                title: Text(tr('Statutory Law Amendment / Section'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: Text(tr('Propose an amendment or new statutory section'), style: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF64748B)),
                onTap: () => Navigator.pop(ctx, 'statutory'),
              ),
              const Divider(color: Color(0xFF334155)),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFF10B981).withValues(alpha: 0.15), shape: BoxShape.circle),
                  child: const Icon(Icons.lightbulb_outline_rounded, color: Color(0xFF10B981)),
                ),
                title: Text(tr('Citizen Legal Awareness Topic'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: Text(tr('Propose a practical citizen awareness guide'), style: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF64748B)),
                onTap: () => Navigator.pop(ctx, 'awareness'),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == 'statutory' && mounted) {
      await _showStatutoryCreateDialog();
    } else if (choice == 'awareness' && mounted) {
      await _showAwarenessCreateDialog();
    }
  }

  Future<void> _showStatutoryCreateDialog() async {
    final actController = TextEditingController();
    final sectionController = TextEditingController();
    final titleController = TextEditingController();
    final legalTextController = TextEditingController();
    final explanationController = TextEditingController();
    final punishmentController = TextEditingController();
    final sourceNameController = TextEditingController();
    final sourceUrlController = TextEditingController();
    bool isSubmitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            tr('Propose Statutory Update'),
            style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildFormInput(label: tr('Act / Law Name *'), controller: actController, hint: 'e.g. Bharatiya Nyaya Sanhita, 2023'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Section Number *'), controller: sectionController, hint: 'e.g. 303'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Proposed Title *'), controller: titleController, hint: 'e.g. Theft and Penalties'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Proposed Legal Text *'), controller: legalTextController, hint: 'Official statutory provision text...', maxLines: 3),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Simple Explanation'), controller: explanationController, hint: 'Citizen-friendly summary...', maxLines: 2),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Punishment (if applicable)'), controller: punishmentController, hint: 'e.g. Imprisonment up to 3 years or fine'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Official Source Name *'), controller: sourceNameController, hint: 'e.g. India Code / Gazette of India'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Official Source URL *'), controller: sourceUrlController, hint: 'https://www.indiacode.nic.in/...'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(dialogCtx),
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
                      final act = actController.text.trim();
                      final sec = sectionController.text.trim();
                      final title = titleController.text.trim();
                      final legalText = legalTextController.text.trim();
                      final sourceName = sourceNameController.text.trim();
                      final sourceUrl = sourceUrlController.text.trim();

                      if (act.isEmpty || sec.isEmpty || title.isEmpty || legalText.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('Please fill in Act name, section, title, and legal text.')), backgroundColor: const Color(0xFFEF4444)),
                        );
                        return;
                      }

                      setDialogState(() => isSubmitting = true);

                      final res = await AdminAnalyticsService.createStatutoryUpdate({
                        'act_name': act,
                        'section_number': sec,
                        'update_type': 'amendment',
                        'proposed_title': title,
                        'proposed_legal_text': legalText,
                        'proposed_simple_explanation': explanationController.text.trim(),
                        'proposed_punishment': punishmentController.text.trim(),
                        'source_name': sourceName.isNotEmpty ? sourceName : 'Official Gazette / India Code',
                        'source_url': sourceUrl.isNotEmpty ? sourceUrl : 'https://www.indiacode.nic.in',
                      });

                      if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                      if (!mounted) return;

                      if (res['success'] == true) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(tr('Update submitted for review. It must be approved and published before becoming active.')),
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        );
                        await _loadAll();
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(res['error'] ?? tr('Failed to submit update.')),
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                        );
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(tr('Submit Proposal'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAwarenessCreateDialog() async {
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
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            tr('Propose Awareness Topic'),
            style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildFormInput(label: tr('Topic Title *'), controller: titleController, hint: 'e.g. Airport & Passenger Rights'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Subtitle / Overview *'), controller: subtitleController, hint: 'e.g. Flight delay refunds, cancellation & passenger charter'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Official Source Name *'), controller: sourceNameController, hint: 'e.g. DGCA / Ministry of Civil Aviation'),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Official Source URL *'), controller: sourceUrlController, hint: 'https://www.dgca.gov.in/...'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _buildFormInput(label: tr('Helpline Number'), controller: helplineController, hint: '1915'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildFormInput(label: tr('Helpline Label'), controller: helplineLabelController, hint: 'AirSewa'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Key Rights (one per line)'), controller: rightsController, hint: 'Right to compensation for delayed flights\nRight to free meals & refreshments', maxLines: 3),
                  const SizedBox(height: 10),
                  _buildFormInput(label: tr('Governing Laws / Acts'), controller: lawsController, hint: 'Aircraft Act, 1934\nDGCA CAR Section 3 Series M', maxLines: 2),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(dialogCtx),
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
                      if (title.isEmpty || subtitle.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('Please enter Title and Subtitle.')), backgroundColor: const Color(0xFFEF4444)),
                        );
                        return;
                      }

                      setDialogState(() => isSubmitting = true);

                      final topicId = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
                      final rightsList = rightsController.text
                          .split('\n')
                          .map((l) => l.trim())
                          .where((l) => l.isNotEmpty)
                          .map((l) => {'title': l, 'description': l})
                          .toList();
                      final lawsList = lawsController.text
                          .split('\n')
                          .map((l) => l.trim())
                          .where((l) => l.isNotEmpty)
                          .map((l) => {'act_name': l, 'section': '', 'description': l})
                          .toList();

                      final res = await AdminAnalyticsService.createAwarenessTopic({
                        'topic_id': topicId,
                        'title': title,
                        'subtitle': subtitle,
                        'official_source_name': sourceNameController.text.trim().isNotEmpty ? sourceNameController.text.trim() : 'Official Portal',
                        'official_source_url': sourceUrlController.text.trim().isNotEmpty ? sourceUrlController.text.trim() : 'https://www.india.gov.in',
                        'helpline_number': helplineController.text.trim(),
                        'helpline_label': helplineLabelController.text.trim(),
                        'rights_json': rightsList,
                        'laws_json': lawsList,
                      });

                      if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                      if (!mounted) return;

                      if (res['success'] == true) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(tr('Topic proposal submitted for review. It will become visible after admin approval and publishing.')),
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        );
                        await _loadAll();
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(res['error'] ?? tr('Failed to submit topic.')),
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                        );
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(tr('Submit Proposal'), style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormInput({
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
    final pendingStatutory = _reviewUpdates.where((u) => u.isPending).length;
    final pendingAwareness = _adminAwarenessTopics.where((t) => (t['status'] as String? ?? '').toLowerCase() == 'pending_review').length;
    final pendingCount = pendingStatutory + pendingAwareness;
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
              icon: const Icon(Icons.add_circle_outline_rounded, color: Color(0xFF818CF8)),
              tooltip: tr('Propose Law or Awareness Topic'),
              onPressed: _showCreateProposalDialog,
            ),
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

  Widget _buildEmptyAdminList({required bool isStatutory}) {
    final typeName = isStatutory ? tr('legal updates') : tr('awareness topics');
    return Container(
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
                ? '${tr("No")} $typeName ${tr("matching your search.")}'
                : _selectedFilter == 'PENDING'
                    ? '${tr("No")} $typeName ${tr("awaiting review.")}'
                    : _selectedFilter == 'APPROVED'
                        ? '${tr("No")} $typeName ${tr("awaiting publication.")}'
                        : _selectedFilter == 'PUBLISHED'
                            ? '${tr("No published")} $typeName ${tr("in review history.")}'
                            : _selectedFilter == 'REJECTED'
                                ? '${tr("No rejected")} $typeName ${tr("in archive.")}'
                                : '${tr("No")} $typeName ${tr("found matching the selected filter.")}',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: const Color(0xFFCBD5E1), fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            _selectedFilter == 'PENDING'
                ? (isStatutory
                    ? tr('Legal database synchronized. All statutory updates are up to date.')
                    : tr('Legal awareness synchronized. All citizen awareness topics are up to date.'))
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
    );
  }

  Widget _buildAdminReviewTab() {
    if (_loadingAdmin) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF6366F1)));
    }

    final isStatutory = _selectedPipelineCategory == 'STATUTORY';

    // Statutory counts
    final statEligible = _reviewUpdates;
    final statAllCount = statEligible.length;
    final statPendingCount = statEligible.where((u) => u.isPending).length;
    final statApprovedCount = statEligible.where((u) => u.isApproved).length;
    final statRejectedCount = statEligible.where((u) => u.isRejected).length;

    // Awareness counts
    final awEligible = _adminAwarenessTopics;
    final awAllCount = awEligible.length;
    final awPendingCount = awEligible.where((t) => (t['status'] as String? ?? '').toLowerCase() == 'pending_review').length;
    final awApprovedCount = awEligible.where((t) => (t['status'] as String? ?? '').toLowerCase() == 'approved').length;
    final awRejectedCount = awEligible.where((t) => (t['status'] as String? ?? '').toLowerCase() == 'rejected').length;

    final allCount = isStatutory ? statAllCount : awAllCount;
    final pendingCount = isStatutory ? statPendingCount : awPendingCount;
    final approvedCount = isStatutory ? statApprovedCount : awApprovedCount;
    final rejectedCount = isStatutory ? statRejectedCount : awRejectedCount;

    final statFiltered = _filteredAdminUpdates;
    final awFiltered = _filteredAdminAwarenessTopics;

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

        // Review Pipeline Category Selector (Statutory Laws vs Legal Awareness Topics)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _selectedPipelineCategory = 'STATUTORY'),
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: isStatutory ? const Color(0xFF6366F1) : Colors.transparent,
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(9)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${tr("Statutory Laws")} ($statPendingCount ${tr("pending")})',
                      style: GoogleFonts.inter(
                        color: isStatutory ? Colors.white : const Color(0xFF94A3B8),
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _selectedPipelineCategory = 'AWARENESS'),
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(10)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: !isStatutory ? const Color(0xFF6366F1) : Colors.transparent,
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${tr("Citizen Awareness")} ($awPendingCount ${tr("pending")})',
                      style: GoogleFonts.inter(
                        color: !isStatutory ? Colors.white : const Color(0xFF94A3B8),
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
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
              hintText: isStatutory
                  ? tr('Search updates by law, section, title...')
                  : tr('Search awareness topics by title, overview...'),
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

        if (isStatutory) ...[
          if (statFiltered.isEmpty)
            _buildEmptyAdminList(isStatutory: true)
          else
            ...statFiltered.map((u) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _AdminReviewCard(
                    update: u,
                    onTap: () => _openAdminDetail(u),
                    onApprove: u.isPending ? () => _approveUpdate(u) : null,
                    onReject: u.isPending ? () => _rejectUpdate(u) : null,
                    onPublish: u.isApproved ? () => _publishUpdate(u) : null,
                  ),
                )),
        ] else ...[
          if (awFiltered.isEmpty)
            _buildEmptyAdminList(isStatutory: false)
          else
            ...awFiltered.map((t) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildAwarenessReviewCard(t),
                )),
        ],
      ],
    );
  }

  Widget _buildAwarenessReviewCard(Map<String, dynamic> t) {
    final status = (t['status'] as String? ?? 'pending_review').toLowerCase();
    final isPending = status == 'pending_review';
    final isApproved = status == 'approved';
    final isPublished = status == 'published';
    final isRejected = status == 'rejected';

    final Color badgeColor = isPending
        ? const Color(0xFFF59E0B)
        : isApproved
            ? const Color(0xFF3B82F6)
            : isPublished
                ? const Color(0xFF10B981)
                : const Color(0xFFEF4444);

    final statusText = isPending
        ? 'AWAITING REVIEW'
        : isApproved
            ? 'APPROVED'
            : isPublished
                ? 'PUBLISHED'
                : 'REJECTED';

    final title = t['title'] as String? ?? '';
    final subtitle = t['subtitle'] as String? ?? '';
    final sourceName = t['official_source_name'] as String? ?? 'Official Source';
    final sourceUrl = t['official_source_url'] as String? ?? '';
    final helpline = t['helpline_number'] as String? ?? '';
    final helplineLabel = t['helpline_label'] as String? ?? '';
    final rights = (t['rights_json'] as List? ?? []);
    final laws = (t['laws_json'] as List? ?? []);
    final rejectionReason = t['rejection_reason'] as String?;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPending ? const Color(0xFFF59E0B).withValues(alpha: 0.4) : const Color(0xFF334155),
          width: isPending ? 1.5 : 1.0,
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'LEGAL AWARENESS',
                  style: GoogleFonts.inter(
                    color: const Color(0xFFA5B4FC),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  statusText,
                  style: GoogleFonts.inter(
                    color: badgeColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: GoogleFonts.inter(
                color: const Color(0xFFCBD5E1),
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 10),
          // Source & Helpline Row
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.verified_rounded, size: 14, color: Color(0xFF10B981)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        sourceName,
                        style: GoogleFonts.inter(
                          color: const Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (sourceUrl.isNotEmpty)
                      InkWell(
                        onTap: () async {
                          final uri = Uri.tryParse(sourceUrl);
                          if (uri != null && await canLaunchUrl(uri)) {
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          }
                        },
                        child: Text(
                          tr('View Source'),
                          style: GoogleFonts.inter(
                            color: const Color(0xFF818CF8),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                  ],
                ),
                if (helpline.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.phone_in_talk_rounded, size: 14, color: Color(0xFF38BDF8)),
                      const SizedBox(width: 6),
                      Text(
                        '$helplineLabel: $helpline',
                        style: GoogleFonts.inter(
                          color: const Color(0xFF38BDF8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  '${rights.length} ${tr("rights registered")}, ${laws.length} ${tr("governing laws linked")}',
                  style: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 11),
                ),
              ],
            ),
          ),
          if (isRejected && rejectionReason != null && rejectionReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
              ),
              child: Text(
                '${tr("Rejection reason")}: $rejectionReason',
                style: GoogleFonts.inter(color: const Color(0xFFFCA5A5), fontSize: 11.5),
              ),
            ),
          ],
          const SizedBox(height: 14),
          // Action Buttons
          if (isPending)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFEF4444)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: _isProcessingAction ? null : () => _rejectAwareness(t),
                    icon: const Icon(Icons.close_rounded, size: 16, color: Color(0xFFEF4444)),
                    label: Text(tr('Reject'), style: GoogleFonts.inter(color: const Color(0xFFEF4444), fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: _isProcessingAction ? null : () => _approveAwareness(t),
                    icon: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
                    label: Text(tr('Approve'), style: GoogleFonts.inter(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            )
          else if (isApproved)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFEF4444)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: _isProcessingAction ? null : () => _rejectAwareness(t),
                    icon: const Icon(Icons.close_rounded, size: 16, color: Color(0xFFEF4444)),
                    label: Text(tr('Reject'), style: GoogleFonts.inter(color: const Color(0xFFEF4444), fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: _isProcessingAction ? null : () => _publishAwareness(t),
                    icon: const Icon(Icons.publish_rounded, size: 16, color: Colors.white),
                    label: Text(tr('Publish to Users'), style: GoogleFonts.inter(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
        ],
      ),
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
