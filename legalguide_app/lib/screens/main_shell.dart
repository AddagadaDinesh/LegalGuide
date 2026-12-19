import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'about_screen.dart';
import 'admin_dashboard_screen.dart';
import 'arrest_detention_screen.dart';
import 'assistant_chat_screen.dart';
import 'documents_screen.dart';
import 'explore_laws_screen.dart';
import 'home_screen.dart';
import 'legal_help_screen.dart';
import 'login_screen.dart';
import 'saved_screen.dart';
import '../localization/app_strings.dart';
import '../repositories/legal_data_repository.dart';
import '../services/admin_analytics_service.dart';
import '../services/analytics_service.dart';
import '../services/app_navigator.dart';
import '../services/auth_service.dart';
import '../services/bookmark_service.dart';
import '../services/connectivity_status_service.dart';
import '../services/legal_update_service.dart';
import '../services/locale_service.dart';
import '../theme/app_theme.dart';
import '../widgets/icon_badge.dart';
import '../widgets/watermark_background.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final ValueNotifier<int> _bookmarkVersion = ValueNotifier<int>(0);
  int _savedCount = 0;
  Timer? _periodicSyncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AuthService.sessionVersion.addListener(_onSessionBoundary);
    AuthService.currentUserId.addListener(_onSessionBoundary);
    BookmarkService.bookmarkVersion.addListener(_onGlobalBookmarkChanged);
    _bookmarkVersion.addListener(_refreshSavedCount);
    _refreshSavedCount();
    ConnectivityStatusService.start();
    AnalyticsService.init();

    // Periodic automatic background synchronization while the app is active (every 15 min)
    _periodicSyncTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      _performAutoSync();
    });
  }

  void _onSessionBoundary() {
    if (!mounted) return;
    setState(() {
      _currentIndex = 0; // Always reset selected tab to Home (index 0)
    });
    _refreshSavedCount();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Automatic sync on app resume: pull newly published statutory updates without requiring app restart
      _performAutoSync();
    }
  }

  bool _isAutoSyncing = false;
  DateTime? _lastAutoSyncAttempt;

  Future<void> _performAutoSync() async {
    if (_isAutoSyncing) return;
    final now = DateTime.now();
    if (_lastAutoSyncAttempt != null && now.difference(_lastAutoSyncAttempt!).inSeconds < 45) {
      return;
    }
    _isAutoSyncing = true;
    _lastAutoSyncAttempt = now;

    if (!ConnectivityStatusService.isInternetConnected) {
      _isAutoSyncing = false;
      return;
    }
    try {
      await LegalDataRepository.syncAll();
      await LegalUpdateService.loadUpdates(forceSync: true);
      if (AuthService.isAdmin) {
        await AdminAnalyticsService.refreshPendingCount();
      }
    } catch (e) {
      debugPrint('[MainShell] Auto-sync error: $e');
    } finally {
      _isAutoSyncing = false;
    }
  }

  void _onGlobalBookmarkChanged() {
    _bookmarkVersion.value++;
    _refreshSavedCount();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AuthService.sessionVersion.removeListener(_onSessionBoundary);
    AuthService.currentUserId.removeListener(_onSessionBoundary);
    _periodicSyncTimer?.cancel();
    BookmarkService.bookmarkVersion.removeListener(_onGlobalBookmarkChanged);
    _bookmarkVersion.removeListener(_refreshSavedCount);
    _bookmarkVersion.dispose();
    ConnectivityStatusService.stop();
    super.dispose();
  }

  Future<void> _refreshSavedCount() async {
    final count = await BookmarkService.count();
    if (mounted) setState(() => _savedCount = count);
  }

  void _openTab(int index) => setState(() => _currentIndex = index);

  void _showMoreSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              _moreTile(
                sheetContext,
                Icons.local_police_rounded,
                const Color(0xFFF59E0B),
                tr('Arrest & Detention'),
                const ArrestDetentionScreen(),
              ),
              _moreTile(
                sheetContext,
                Icons.description_rounded,
                const Color(0xFF14B8A6),
                tr('Documents'),
                const DocumentsScreen(),
              ),
              _moreTile(
                sheetContext,
                Icons.support_agent_rounded,
                const Color(0xFFF43F5E),
                tr('Legal Help'),
                const LegalHelpScreen(),
              ),
              _moreTile(
                sheetContext,
                Icons.info_rounded,
                AppColors.accent,
                tr('About'),
                const AboutScreen(),
              ),
              if (AuthService.isAdmin)
                _moreTile(
                  sheetContext,
                  Icons.admin_panel_settings_rounded,
                  const Color(0xFF6366F1),
                  tr('Admin Analytics Dashboard'),
                  const AdminDashboardScreen(),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
    },
  );
  }

  Widget _moreTile(
    BuildContext sheetContext,
    IconData icon,
    Color color,
    String label,
    Widget destination,
  ) {
    return ListTile(
      leading: IconBadge(icon: icon, color: color, size: 40, iconSize: 20),
      title: Text(
        label,
        style: GoogleFonts.inter(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppColors.textMuted,
      ),
      onTap: () {
        Navigator.pop(sheetContext);
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => destination),
        );
      },
    );
  }

  void _showAccountSheet() {
    final username = AuthService.currentUsername.value;
    showDialog(
      context: context,
      builder: (dialogContext) {
        if (username == null) {
          return AlertDialog(
            backgroundColor: AppColors.surface,
            title: Text(
              tr('Log in'),
              style: GoogleFonts.inter(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: Text(
              tr("An account is only needed for the AI Assistant's online mode. Browsing and searching legal content never requires one."),
              style: GoogleFonts.inter(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  tr('Cancel'),
                  style: GoogleFonts.inter(color: AppColors.textSecondary),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const LoginScreen(),
                    ),
                  );
                },
                child: Text(
                  tr('Log in'),
                  style: GoogleFonts.inter(
                    color: const Color(0xFF6366F1),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
        }
        final isAdmin = AuthService.isAdmin;
        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: Row(
            children: [
              Text(
                tr('Account'),
                style: GoogleFonts.inter(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (isAdmin) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF6366F1)),
                  ),
                  child: Text(
                    'ADMIN',
                    style: GoogleFonts.inter(
                      color: const Color(0xFF6366F1),
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${tr("Logged in as")} $username',
                style: GoogleFonts.inter(color: AppColors.textSecondary),
              ),
              if (isAdmin) ...[
                const SizedBox(height: 14),
                InkWell(
                  onTap: () {
                    Navigator.pop(dialogContext);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const AdminDashboardScreen(),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.admin_panel_settings_rounded,
                          color: Color(0xFF6366F1),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tr('Admin Analytics Dashboard'),
                            style: GoogleFonts.inter(
                              color: AppColors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF6366F1),
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                tr('Close'),
                style: GoogleFonts.inter(color: AppColors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await AuthService.logout();
                final currentCtx = AppNavigator.key.currentContext;
                if (currentCtx != null && currentCtx.mounted) {
                  ScaffoldMessenger.of(currentCtx).showSnackBar(
                    SnackBar(
                      content: Text(
                        tr('Logged out. You can still browse offline legal content.'),
                      ),
                    ),
                  );
                }
              },
              child: Text(
                tr('Log out'),
                style: GoogleFonts.inter(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showLanguageDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(
            tr('Language'),
            style: GoogleFonts.inter(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: ValueListenableBuilder<String>(
            valueListenable: LocaleService.language,
            builder: (context, currentLang, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    'English',
                    style: GoogleFonts.inter(
                      color: AppColors.textPrimary,
                      fontWeight: currentLang == 'en' ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: currentLang == 'en'
                      ? const Icon(Icons.check_circle, color: AppColors.accent)
                      : null,
                  onTap: () async {
                    await LocaleService.setLanguage('en');
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  },
                ),
                ListTile(
                  title: Text(
                    'తెలుగు (Telugu)',
                    style: GoogleFonts.inter(
                      color: AppColors.textPrimary,
                      fontWeight: currentLang == 'te' ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: currentLang == 'te'
                      ? const Icon(Icons.check_circle, color: AppColors.accent)
                      : null,
                  onTap: () async {
                    await LocaleService.setLanguage('te');
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  },
                ),
                ListTile(
                  title: Text(
                    'हिन्दी (Hindi)',
                    style: GoogleFonts.inter(
                      color: AppColors.textPrimary,
                      fontWeight: currentLang == 'hi' ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: currentLang == 'hi'
                      ? const Icon(Icons.check_circle, color: AppColors.accent)
                      : null,
                  onTap: () async {
                    await LocaleService.setLanguage('hi');
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  },
                ),
                ListTile(
                  enabled: false,
                  title: Text(
                    tr('Other languages — Coming soon'),
                    style: GoogleFonts.inter(color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatusStrip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: ValueListenableBuilder<NetworkStatus>(
              valueListenable: ConnectivityStatusService.status,
              builder: (context, status, _) {
                final Color color;
                final String text;

                switch (status) {
                  case NetworkStatus.online:
                    color = AppColors.success;
                    text = tr('Online');
                    break;
                  case NetworkStatus.serverOnlineDatabaseUnavailable:
                    color = const Color(0xFFE67E22);
                    text = tr('Server Online · Database Unavailable');
                    break;
                  case NetworkStatus.internetAvailableBackendUnavailable:
                    color = const Color(0xFFE67E22);
                    text = tr('Internet connected · Server unavailable');
                    break;
                  case NetworkStatus.offline:
                    color = AppColors.warning;
                    text = tr('Offline · Using LegalGuide Knowledge');
                    break;
                }

                return InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const AboutScreen(),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: color,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Row(
            children: [
              ValueListenableBuilder<String?>(
                valueListenable: AuthService.currentUsername,
                builder: (context, username, _) {
                  return ValueListenableBuilder<String?>(
                    valueListenable: AuthService.currentRole,
                    builder: (context, role, _) {
                      if (!AuthService.isAdmin) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InkWell(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const AdminDashboardScreen(),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6366F1).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                              border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.admin_panel_settings_rounded,
                                  color: Color(0xFF6366F1),
                                  size: 13,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Admin',
                                  style: GoogleFonts.inter(
                                    color: const Color(0xFF6366F1),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
              InkWell(
                onTap: _showAccountSheet,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: ValueListenableBuilder<String?>(
                    valueListenable: AuthService.currentUsername,
                    builder: (context, username, _) {
                      return Icon(
                        username != null
                            ? Icons.account_circle_rounded
                            : Icons.account_circle_outlined,
                        color: AppColors.textSecondary,
                        size: 18,
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: _showLanguageDialog,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.language_rounded,
                        color: AppColors.textSecondary,
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      ValueListenableBuilder<String>(
                        valueListenable: LocaleService.language,
                        builder: (context, lang, _) => Text(
                          lang == 'te'
                              ? 'తెలుగు'
                              : (lang == 'hi' ? 'हिन्दी' : 'English'),
                          style: GoogleFonts.inter(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navItem({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Widget? badge,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withValues(alpha: 0.16)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child:
                    badge ??
                    Icon(
                      icon,
                      color: selected ? AppColors.accent : AppColors.textMuted,
                      size: 21,
                    ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: GoogleFonts.inter(
                  color: selected ? AppColors.accent : AppColors.textMuted,
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: LocaleService.language,
      builder: (context, currentLanguage, _) {
        return Scaffold(
          backgroundColor: AppColors.bg,
          body: Column(
            children: [
              SafeArea(bottom: false, child: _buildStatusStrip()),
              Expanded(
                child: WatermarkBackground(
                  child: IndexedStack(
                    index: _currentIndex,
                    children: [
                      HomeScreen(
                        key: ValueKey('home_session_${AuthService.sessionVersion.value}'),
                        onOpenExplore: () => _openTab(1),
                        onOpenAssistant: () => showAssistantPanel(context),
                        bookmarkVersion: _bookmarkVersion,
                      ),
                      ExploreLawsScreen(
                        key: ValueKey('explore_session_${AuthService.sessionVersion.value}'),
                      ),
                      SavedScreen(
                        key: ValueKey('saved_session_${AuthService.sessionVersion.value}'),
                        bookmarkVersion: _bookmarkVersion,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          floatingActionButton: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: AppColors.accentGradient,
              boxShadow: [
                BoxShadow(
                  color: AppColors.accent.withValues(alpha: 0.4),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: FloatingActionButton(
              backgroundColor: Colors.transparent,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              onPressed: () => showAssistantPanel(context),
              child: const Icon(Icons.chat_bubble_rounded, color: Colors.white),
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              height: 70,
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  _navItem(
                    icon: Icons.home_rounded,
                    label: tr('Home'),
                    selected: _currentIndex == 0,
                    onTap: () => _openTab(0),
                  ),
                  _navItem(
                    icon: Icons.travel_explore_rounded,
                    label: tr('Explore'),
                    selected: _currentIndex == 1,
                    onTap: () => _openTab(1),
                  ),
                  _navItem(
                    icon: Icons.bookmark_rounded,
                    label: tr('Saved'),
                    selected: _currentIndex == 2,
                    onTap: () => _openTab(2),
                    badge: _savedCount > 0
                        ? Badge(
                            label: Text('$_savedCount'),
                            isLabelVisible: true,
                            backgroundColor: AppColors.danger,
                            child: Icon(
                              Icons.bookmark_rounded,
                              color: _currentIndex == 2
                                  ? AppColors.accent
                                  : AppColors.textMuted,
                              size: 22,
                            ),
                          )
                        : null,
                  ),
                  _navItem(
                    icon: Icons.more_horiz_rounded,
                    label: tr('More'),
                    selected: false,
                    onTap: _showMoreSheet,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
