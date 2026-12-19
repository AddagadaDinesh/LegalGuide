import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFFF8FAFC);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceRaised = Color(0xFFF1F5F9);
  static const border = Color(0xFFE2E8F0);
  static const textPrimary = Color(0xFF0F172A);
  static const textSecondary = Color(0xFF475569);
  static const textMuted = Color(0xFF64748B);
  static const accent = Color(0xFF6366F1);
  static const accentDark = Color(0xFF4338CA);
  static const accentLight = Color(0xFF818CF8);
  static const success = Color(0xFF059669);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFDC2626);

  static const accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, Color(0xFF8B5CF6)],
  );
}

class CategoryStyle {
  final Color color;
  final IconData icon;
  const CategoryStyle(this.color, this.icon);
}

const _categoryStyles = <String, CategoryStyle>{
  'Criminal Law': CategoryStyle(Color(0xFFF43F5E), Icons.gavel_rounded),
  'Constitutional Law': CategoryStyle(Color(0xFF3B82F6), Icons.account_balance_rounded),
  'Arrest & Detention': CategoryStyle(Color(0xFFF59E0B), Icons.local_police_rounded),
  'Family Law': CategoryStyle(Color(0xFFEC4899), Icons.family_restroom_rounded),
  'Property Law': CategoryStyle(Color(0xFF14B8A6), Icons.home_work_rounded),
  'Consumer Law': CategoryStyle(Color(0xFFFB923C), Icons.shopping_cart_rounded),
  'Motor Vehicle Law': CategoryStyle(Color(0xFF22D3EE), Icons.directions_car_rounded),
  "Women's Rights": CategoryStyle(Color(0xFFD946EF), Icons.volunteer_activism_rounded),
  'Child Protection': CategoryStyle(Color(0xFF84CC16), Icons.child_care_rounded),
  'Labour & Employment': CategoryStyle(Color(0xFF818CF8), Icons.work_rounded),
  'Cyber Law': CategoryStyle(Color(0xFFA78BFA), Icons.security_rounded),
};

const _defaultCategoryStyle = CategoryStyle(AppColors.accent, Icons.balance_rounded);

CategoryStyle categoryStyleFor(String categoryName) =>
    _categoryStyles[categoryName] ?? _defaultCategoryStyle;

class LegalStatusStyle {
  final String statusKey;
  final String title;
  final String explanation;
  final Color color;
  final Color darkColor;
  final IconData icon;

  const LegalStatusStyle({
    required this.statusKey,
    required this.title,
    required this.explanation,
    required this.color,
    required this.darkColor,
    required this.icon,
  });
}

const List<LegalStatusStyle> legalSectionStatuses = [
  LegalStatusStyle(
    statusKey: 'current',
    title: 'Current Sections',
    explanation: 'Legal provisions that are currently in force.',
    color: AppColors.success,
    darkColor: Color(0xFF22C55E),
    icon: Icons.check_circle_rounded,
  ),
  LegalStatusStyle(
    statusKey: 'amended',
    title: 'Changed Law Sections',
    explanation:
        'Legal provisions whose wording or rules have been changed. They may still be in force.',
    color: Color(0xFF2563EB),
    darkColor: Color(0xFF3B82F6),
    icon: Icons.edit_note_rounded,
  ),
  LegalStatusStyle(
    statusKey: 'historical',
    title: 'Previous Law Sections',
    explanation:
        'Earlier legal provisions retained for historical reference or cases relating to the past.',
    color: Color(0xFF475569),
    darkColor: Color(0xFF94A3B8),
    icon: Icons.history_rounded,
  ),
  LegalStatusStyle(
    statusKey: 'repealed',
    title: 'No Longer in Force',
    explanation: 'Legal provisions that are no longer legally operative.',
    color: AppColors.danger,
    darkColor: Color(0xFFF59E0B),
    icon: Icons.remove_circle_rounded,
  ),
];

LegalStatusStyle legalSectionStatusStyleFor(String status) {
  final normalized = status.trim().toLowerCase();
  for (final s in legalSectionStatuses) {
    if (s.statusKey == normalized) return s;
  }
  return legalSectionStatuses.first;
}

class AppRadius {
  static const card = 18.0;
  static const chip = 12.0;
  static const pill = 100.0;
}
