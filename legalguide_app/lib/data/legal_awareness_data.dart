import 'package:flutter/material.dart';
import '../models/legal_awareness_item.dart';
import '../screens/awareness_topic_screen.dart';
import '../screens/emergency_guide_screen.dart';
import '../screens/railway_rules_screen.dart';
import '../screens/traffic_rules_screen.dart';
import '../services/sqlite_legal_db.dart';

/// Registry and repository for practical legal-awareness topics.
///
/// "Legal Awareness" acts as a scalable parent container.
/// Topics are added directly to this registry and automatically render inside
/// the "Legal Awareness" screen without modifying the Home screen layout.
class LegalAwarenessData {
  LegalAwarenessData._();

  static final List<LegalAwarenessItem> _initialItems = [
    LegalAwarenessItem(
      id: 'emergency_rights',
      title: 'Emergency Rights Guide',
      subtitle: "Police stops, traffic challans, cyber fraud & women's safety rights",
      badge: 'HELP NOW',
      icon: Icons.shield_rounded,
      accentColor: const Color(0xFFDC2626),
      gradientColors: const [Color(0xFF881337), Color(0xFFDC2626)],
      shadowColor: const Color(0xFFDC2626),
      screenBuilder: (_) => const EmergencyGuideScreen(),
      category: 'Legal Awareness',
      enabled: true,
      order: 1,
    ),
    LegalAwarenessItem(
      id: 'railway_rules',
      title: 'Indian Railway Rules & Fines',
      subtitle: 'Penalties, ticketless travel, chain pulling & passenger rights',
      icon: Icons.train_rounded,
      accentColor: const Color(0xFF0284C7),
      gradientColors: const [Color(0xFF0369A1), Color(0xFF0284C7)],
      shadowColor: const Color(0xFF0284C7),
      screenBuilder: (_) => const RailwayRulesScreen(),
      category: 'Legal Awareness',
      enabled: true,
      order: 2,
    ),
    LegalAwarenessItem(
      id: 'traffic_rules',
      title: 'Traffic Rules & Driver Rights',
      subtitle: 'MV Act fines, e-challan disputes & citizen driver protections',
      icon: Icons.traffic_rounded,
      accentColor: const Color(0xFFD97706),
      gradientColors: const [Color(0xFFB45309), Color(0xFFD97706)],
      shadowColor: const Color(0xFFD97706),
      screenBuilder: (_) => const TrafficRulesScreen(),
      category: 'Legal Awareness',
      enabled: true,
      order: 3,
    ),
    LegalAwarenessItem(
      id: 'consumer_rights',
      title: 'Consumer Rights & Protection',
      subtitle: 'Defective goods, refund rules, e-commerce fraud & consumer court claims',
      icon: Icons.shopping_bag_rounded,
      accentColor: const Color(0xFF0D9488),
      gradientColors: const [Color(0xFF0F766E), Color(0xFF0D9488)],
      shadowColor: const Color(0xFF0D9488),
      screenBuilder: (_) => const ConsumerRightsScreen(),
      category: 'Legal Awareness',
      enabled: true,
      order: 4,
    ),
    LegalAwarenessItem(
      id: 'cyber_safety',
      title: 'Cyber Safety & Digital Rights',
      subtitle: 'Online fraud, data privacy, identity theft & reporting to cybercrime.gov.in',
      icon: Icons.security_rounded,
      accentColor: const Color(0xFF6366F1),
      gradientColors: const [Color(0xFF4338CA), Color(0xFF6366F1)],
      shadowColor: const Color(0xFF6366F1),
      screenBuilder: (_) => const CyberSafetyScreen(),
      category: 'Legal Awareness',
      enabled: true,
      order: 5,
    ),
    LegalAwarenessItem(
      id: 'womens_rights',
      title: "Women's Rights & Safety",
      subtitle: 'Workplace harassment (POSH), domestic violence, zero FIR & maintenance',
      icon: Icons.health_and_safety_rounded,
      accentColor: const Color(0xFFE11D48),
      gradientColors: const [Color(0xFFBE123C), Color(0xFFE11D48)],
      shadowColor: const Color(0xFFE11D48),
      screenBuilder: (_) => const WomensRightsScreen(),
      category: 'Legal Awareness',
      enabled: true,
      order: 6,
    ),
    LegalAwarenessItem(
      id: 'employee_rights',
      title: 'Employee & Workplace Rights',
      subtitle: 'Wage rules, maternity leave, wrongful termination & PF gratuity claims',
      icon: Icons.badge_rounded,
      accentColor: const Color(0xFF2563EB),
      gradientColors: const [Color(0xFF1D4ED8), Color(0xFF2563EB)],
      shadowColor: const Color(0xFF2563EB),
      screenBuilder: (_) => const EmployeeRightsScreen(),
      category: 'Legal Awareness',
      enabled: true,
      order: 7,
    ),
  ];

  static List<LegalAwarenessItem> _items = List.from(_initialItems);

  /// Notifier triggered when dynamic awareness topics are refreshed from database
  static final ValueNotifier<int> awarenessVersion = ValueNotifier<int>(0);

  /// All registered items
  static List<LegalAwarenessItem> get items => List.unmodifiable(_items);

  /// Returns sorted, enabled items for normal citizen display
  static List<LegalAwarenessItem> get activeItems {
    final list = _items.where((item) => item.enabled).toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  /// Loads all active awareness items, merging baseline static items with dynamic published items from SQLite
  static Future<List<LegalAwarenessItem>> loadActiveItems() async {
    final Map<String, LegalAwarenessItem> map = {
      for (final item in _items) item.id: item
    };
    for (final item in _initialItems) {
      map.putIfAbsent(item.id, () => item);
    }

    try {
      final dbTopics = await SqliteLegalDb.getAwarenessTopics();
      for (final topic in dbTopics) {
        final existing = map[topic.id];
        if (existing != null) {
          // Dynamic update of existing topic
          map[topic.id] = LegalAwarenessItem(
            id: topic.id,
            title: topic.title.isNotEmpty ? topic.title : existing.title,
            subtitle: topic.subtitle.isNotEmpty ? topic.subtitle : existing.subtitle,
            badge: existing.badge,
            icon: topic.icon,
            accentColor: topic.accentColor,
            gradientColors: topic.gradientColors,
            shadowColor: topic.accentColor,
            screenBuilder: (_) => AwarenessTopicScreen(topic: topic),
            category: 'Legal Awareness',
            enabled: existing.enabled,
            order: existing.order,
          );
        } else {
          // Newly introduced dynamic topic synced over the air!
          map[topic.id] = LegalAwarenessItem(
            id: topic.id,
            title: topic.title,
            subtitle: topic.subtitle,
            icon: topic.icon,
            accentColor: topic.accentColor,
            gradientColors: topic.gradientColors,
            shadowColor: topic.accentColor,
            screenBuilder: (_) => AwarenessTopicScreen(topic: topic),
            category: 'Legal Awareness',
            enabled: true,
            order: 20 + map.length,
          );
        }
      }
    } catch (_) {}

    final allList = map.values.toList();
    allList.sort((a, b) => a.order.compareTo(b.order));
    _items = allList;
    return activeItems;
  }

  /// Refreshes legal awareness content after synchronization
  static Future<void> refreshFromDb() async {
    await loadActiveItems();
    awarenessVersion.value++;
  }

  /// Dynamically register or update an awareness item
  static void registerItem(LegalAwarenessItem item) {
    final index = _items.indexWhere((i) => i.id == item.id);
    if (index >= 0) {
      _items[index] = item;
    } else {
      _items.add(item);
    }
  }

  /// Dynamically toggle item enabled status
  static void setItemEnabled(String id, bool enabled) {
    final index = _items.indexWhere((i) => i.id == id);
    if (index >= 0) {
      final old = _items[index];
      _items[index] = LegalAwarenessItem(
        id: old.id,
        title: old.title,
        subtitle: old.subtitle,
        badge: old.badge,
        icon: old.icon,
        accentColor: old.accentColor,
        gradientColors: old.gradientColors,
        shadowColor: old.shadowColor,
        screenBuilder: old.screenBuilder,
        category: old.category,
        enabled: enabled,
        order: old.order,
      );
    }
  }

  /// Reset to initial defaults (useful for testing)
  static void resetToDefaults() {
    _items = List.from(_initialItems);
    awarenessVersion.value = 0;
  }

  /// Find an awareness topic by its unique ID.
  static LegalAwarenessItem? findById(String id) {
    try {
      return _items.firstWhere((item) => item.id == id);
    } catch (_) {
      return null;
    }
  }
}
