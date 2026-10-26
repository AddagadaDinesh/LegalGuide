import 'package:flutter/material.dart';
import '../screens/main_shell.dart';
import 'auth_service.dart';
import 'locale_service.dart';

/// Central application navigation controller managing top-level route stack
class AppNavigator {
  static GlobalKey<NavigatorState> key = GlobalKey<NavigatorState>();

  @visibleForTesting
  static void resetForTesting() {
    key = GlobalKey<NavigatorState>();
  }

  /// Completely resets the navigation stack to the Home screen (tab index 0)
  /// and clears all transient pushed routes, subpages, sheets, and dialogs.
  static void resetToHome() {
    final state = key.currentState;
    if (state == null) return;

    state.pushAndRemoveUntil(
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => ValueListenableBuilder<String>(
          valueListenable: LocaleService.language,
          builder: (context, lang, _) => MainShell(
            key: ValueKey('main_shell_${lang}_${AuthService.sessionVersion.value}'),
          ),
        ),
      ),
      (route) => false,
    );
  }
}
