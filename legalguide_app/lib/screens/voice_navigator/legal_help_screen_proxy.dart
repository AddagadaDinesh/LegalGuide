import 'package:flutter/material.dart';
import '../legal_help_screen.dart';

void openLegalHelpFromNavigator(BuildContext context) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const LegalHelpScreen()),
  );
}
