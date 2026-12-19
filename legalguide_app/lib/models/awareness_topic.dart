import 'dart:convert';
import 'package:flutter/material.dart';
import '../localization/app_strings.dart';
import '../services/locale_service.dart';

class AwarenessRight {
  final String title;
  final String titleTe;
  final String titleHi;
  final String description;
  final String descriptionTe;
  final String descriptionHi;
  final List<String> keyPoints;
  final List<String> keyPointsTe;
  final List<String> keyPointsHi;
  final IconData icon;

  const AwarenessRight({
    required this.title,
    this.titleTe = '',
    this.titleHi = '',
    required this.description,
    this.descriptionTe = '',
    this.descriptionHi = '',
    this.keyPoints = const [],
    this.keyPointsTe = const [],
    this.keyPointsHi = const [],
    this.icon = Icons.check_circle_rounded,
  });

  String get displayTitle {
    if (LocaleService.isTelugu && titleTe.isNotEmpty) return titleTe;
    if (LocaleService.isHindi && titleHi.isNotEmpty) return titleHi;
    return tr(title);
  }

  String get displayDescription {
    if (LocaleService.isTelugu && descriptionTe.isNotEmpty) return descriptionTe;
    if (LocaleService.isHindi && descriptionHi.isNotEmpty) return descriptionHi;
    return tr(description);
  }

  List<String> get displayKeyPoints {
    if (LocaleService.isTelugu && keyPointsTe.isNotEmpty) return keyPointsTe;
    if (LocaleService.isHindi && keyPointsHi.isNotEmpty) return keyPointsHi;
    return keyPoints.map((k) => tr(k)).toList();
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'title_te': titleTe,
    'title_hi': titleHi,
    'description': description,
    'description_te': descriptionTe,
    'description_hi': descriptionHi,
    'key_points': keyPoints,
    'key_points_te': keyPointsTe,
    'key_points_hi': keyPointsHi,
  };

  factory AwarenessRight.fromJson(Map<String, dynamic> json) => AwarenessRight(
    title: json['title'] as String? ?? '',
    titleTe: json['title_te'] as String? ?? '',
    titleHi: json['title_hi'] as String? ?? '',
    description: json['description'] as String? ?? '',
    descriptionTe: json['description_te'] as String? ?? '',
    descriptionHi: json['description_hi'] as String? ?? '',
    keyPoints: (json['key_points'] as List?)?.map((e) => e.toString()).toList() ??
        (json['keyPoints'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    keyPointsTe: (json['key_points_te'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    keyPointsHi: (json['key_points_hi'] as List?)?.map((e) => e.toString()).toList() ?? const [],
  );
}

class AwarenessLaw {
  final String title;
  final String titleTe;
  final String titleHi;
  final String actName;
  final String sectionNumber;
  final String explanation;
  final String explanationTe;
  final String explanationHi;
  final String punishmentOrRelief;
  final String punishmentOrReliefTe;
  final String punishmentOrReliefHi;
  final String officialSource;
  final int? bareActSectionId;

  const AwarenessLaw({
    required this.title,
    this.titleTe = '',
    this.titleHi = '',
    required this.actName,
    required this.sectionNumber,
    required this.explanation,
    this.explanationTe = '',
    this.explanationHi = '',
    required this.punishmentOrRelief,
    this.punishmentOrReliefTe = '',
    this.punishmentOrReliefHi = '',
    required this.officialSource,
    this.bareActSectionId,
  });

  String get displayTitle {
    if (LocaleService.isTelugu && titleTe.isNotEmpty) return titleTe;
    if (LocaleService.isHindi && titleHi.isNotEmpty) return titleHi;
    return tr(title);
  }

  String get displayExplanation {
    if (LocaleService.isTelugu && explanationTe.isNotEmpty) return explanationTe;
    if (LocaleService.isHindi && explanationHi.isNotEmpty) return explanationHi;
    return tr(explanation);
  }

  String get displayPunishmentOrRelief {
    if (LocaleService.isTelugu && punishmentOrReliefTe.isNotEmpty) return punishmentOrReliefTe;
    if (LocaleService.isHindi && punishmentOrReliefHi.isNotEmpty) return punishmentOrReliefHi;
    return tr(punishmentOrRelief);
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'title_te': titleTe,
    'title_hi': titleHi,
    'act_name': actName,
    'section_number': sectionNumber,
    'explanation': explanation,
    'explanation_te': explanationTe,
    'explanation_hi': explanationHi,
    'punishment_or_relief': punishmentOrRelief,
    'punishment_or_relief_te': punishmentOrReliefTe,
    'punishment_or_relief_hi': punishmentOrReliefHi,
    'official_source': officialSource,
    'bare_act_section_id': bareActSectionId,
  };

  factory AwarenessLaw.fromJson(Map<String, dynamic> json) => AwarenessLaw(
    title: json['title'] as String? ?? '',
    titleTe: json['title_te'] as String? ?? '',
    titleHi: json['title_hi'] as String? ?? '',
    actName: json['act_name'] as String? ?? json['actName'] as String? ?? '',
    sectionNumber: json['section_number']?.toString() ?? json['sectionNumber']?.toString() ?? '',
    explanation: json['explanation'] as String? ?? '',
    explanationTe: json['explanation_te'] as String? ?? '',
    explanationHi: json['explanation_hi'] as String? ?? '',
    punishmentOrRelief: json['punishment_or_relief'] as String? ?? json['punishmentOrRelief'] as String? ?? '',
    punishmentOrReliefTe: json['punishment_or_relief_te'] as String? ?? '',
    punishmentOrReliefHi: json['punishment_or_relief_hi'] as String? ?? '',
    officialSource: json['official_source'] as String? ?? json['officialSource'] as String? ?? '',
    bareActSectionId: json['bare_act_section_id'] as int? ?? json['bareActSectionId'] as int?,
  );
}

class AwarenessScenario {
  final String title;
  final String titleTe;
  final String titleHi;
  final String situation;
  final String situationTe;
  final String situationHi;
  final List<String> resolutionSteps;
  final List<String> resolutionStepsTe;
  final List<String> resolutionStepsHi;
  final List<String> doKeywords;
  final List<String> doKeywordsTe;
  final List<String> doKeywordsHi;
  final List<String> dontKeywords;
  final List<String> dontKeywordsTe;
  final List<String> dontKeywordsHi;

  const AwarenessScenario({
    required this.title,
    this.titleTe = '',
    this.titleHi = '',
    required this.situation,
    this.situationTe = '',
    this.situationHi = '',
    required this.resolutionSteps,
    this.resolutionStepsTe = const [],
    this.resolutionStepsHi = const [],
    required this.doKeywords,
    this.doKeywordsTe = const [],
    this.doKeywordsHi = const [],
    required this.dontKeywords,
    this.dontKeywordsTe = const [],
    this.dontKeywordsHi = const [],
  });

  String get displayTitle {
    if (LocaleService.isTelugu && titleTe.isNotEmpty) return titleTe;
    if (LocaleService.isHindi && titleHi.isNotEmpty) return titleHi;
    return tr(title);
  }

  String get displaySituation {
    if (LocaleService.isTelugu && situationTe.isNotEmpty) return situationTe;
    if (LocaleService.isHindi && situationHi.isNotEmpty) return situationHi;
    return tr(situation);
  }

  List<String> get displayResolutionSteps {
    if (LocaleService.isTelugu && resolutionStepsTe.isNotEmpty) return resolutionStepsTe;
    if (LocaleService.isHindi && resolutionStepsHi.isNotEmpty) return resolutionStepsHi;
    return resolutionSteps.map((s) => tr(s)).toList();
  }

  List<String> get displayDos {
    if (LocaleService.isTelugu && doKeywordsTe.isNotEmpty) return doKeywordsTe;
    if (LocaleService.isHindi && doKeywordsHi.isNotEmpty) return doKeywordsHi;
    return doKeywords.map((k) => tr(k)).toList();
  }

  List<String> get displayDonts {
    if (LocaleService.isTelugu && dontKeywordsTe.isNotEmpty) return dontKeywordsTe;
    if (LocaleService.isHindi && dontKeywordsHi.isNotEmpty) return dontKeywordsHi;
    return dontKeywords.map((k) => tr(k)).toList();
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'title_te': titleTe,
    'title_hi': titleHi,
    'situation': situation,
    'situation_te': situationTe,
    'situation_hi': situationHi,
    'resolution_steps': resolutionSteps,
    'resolution_steps_te': resolutionStepsTe,
    'resolution_steps_hi': resolutionStepsHi,
    'do_keywords': doKeywords,
    'do_keywords_te': doKeywordsTe,
    'do_keywords_hi': doKeywordsHi,
    'dont_keywords': dontKeywords,
    'dont_keywords_te': dontKeywordsTe,
    'dont_keywords_hi': dontKeywordsHi,
  };

  factory AwarenessScenario.fromJson(Map<String, dynamic> json) => AwarenessScenario(
    title: json['title'] as String? ?? '',
    titleTe: json['title_te'] as String? ?? '',
    titleHi: json['title_hi'] as String? ?? '',
    situation: json['situation'] as String? ?? '',
    situationTe: json['situation_te'] as String? ?? '',
    situationHi: json['situation_hi'] as String? ?? '',
    resolutionSteps: (json['resolution_steps'] as List?)?.map((e) => e.toString()).toList() ??
        (json['resolutionSteps'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    resolutionStepsTe: (json['resolution_steps_te'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    resolutionStepsHi: (json['resolution_steps_hi'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    doKeywords: (json['do_keywords'] as List?)?.map((e) => e.toString()).toList() ??
        (json['doKeywords'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    doKeywordsTe: (json['do_keywords_te'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    doKeywordsHi: (json['do_keywords_hi'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    dontKeywords: (json['dont_keywords'] as List?)?.map((e) => e.toString()).toList() ??
        (json['dontKeywords'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    dontKeywordsTe: (json['dont_keywords_te'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    dontKeywordsHi: (json['dont_keywords_hi'] as List?)?.map((e) => e.toString()).toList() ?? const [],
  );
}

class AwarenessSource {
  final String name;
  final String authority;
  final String url;
  final String? phone;
  final String description;

  const AwarenessSource({
    required this.name,
    required this.authority,
    required this.url,
    this.phone,
    required this.description,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'authority': authority,
    'url': url,
    'phone': phone,
    'description': description,
  };

  factory AwarenessSource.fromJson(Map<String, dynamic> json) => AwarenessSource(
    name: json['name'] as String? ?? '',
    authority: json['authority'] as String? ?? '',
    url: json['url'] as String? ?? '',
    phone: json['phone'] as String?,
    description: json['description'] as String? ?? '',
  );
}

class AwarenessTopic {
  final String id;
  final String title;
  final String titleTe;
  final String titleHi;
  final String subtitle;
  final String subtitleTe;
  final String subtitleHi;
  final IconData icon;
  final Color accentColor;
  final List<Color> gradientColors;
  final String helplineNumber;
  final String helplineLabel;
  final String portalName;
  final String portalUrl;
  final List<AwarenessRight> rights;
  final List<AwarenessLaw> laws;
  final List<AwarenessScenario> scenarios;
  final List<AwarenessSource> officialSources;

  const AwarenessTopic({
    required this.id,
    required this.title,
    this.titleTe = '',
    this.titleHi = '',
    required this.subtitle,
    this.subtitleTe = '',
    this.subtitleHi = '',
    required this.icon,
    this.accentColor = const Color(0xFF0D9488),
    this.gradientColors = const [Color(0xFF0F766E), Color(0xFF0D9488)],
    required this.helplineNumber,
    required this.helplineLabel,
    required this.portalName,
    required this.portalUrl,
    required this.rights,
    required this.laws,
    required this.scenarios,
    required this.officialSources,
  });

  String get displayTitle {
    if (LocaleService.isTelugu && titleTe.isNotEmpty) return titleTe;
    if (LocaleService.isHindi && titleHi.isNotEmpty) return titleHi;
    return tr(title);
  }

  String get displaySubtitle {
    if (LocaleService.isTelugu && subtitleTe.isNotEmpty) return subtitleTe;
    if (LocaleService.isHindi && subtitleHi.isNotEmpty) return subtitleHi;
    return tr(subtitle);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'topic_id': id,
    'title': title,
    'title_te': titleTe,
    'title_hi': titleHi,
    'subtitle': subtitle,
    'subtitle_te': subtitleTe,
    'subtitle_hi': subtitleHi,
    'helpline_number': helplineNumber,
    'helpline_label': helplineLabel,
    'portal_name': portalName,
    'portal_url': portalUrl,
    'rights': rights.map((r) => r.toJson()).toList(),
    'laws': laws.map((l) => l.toJson()).toList(),
    'scenarios': scenarios.map((s) => s.toJson()).toList(),
    'official_sources': officialSources.map((s) => s.toJson()).toList(),
  };

  factory AwarenessTopic.fromJson(Map<String, dynamic> json) {
    List<dynamic> rawRights = [];
    if (json['rights_json'] is List) {
      rawRights = json['rights_json'];
    } else if (json['rights'] is List) {
      rawRights = json['rights'];
    } else if (json['rights_json'] is String && (json['rights_json'] as String).isNotEmpty) {
      try { rawRights = jsonDecode(json['rights_json']); } catch (_) {}
    }

    List<dynamic> rawLaws = [];
    if (json['laws_json'] is List) {
      rawLaws = json['laws_json'];
    } else if (json['laws'] is List) {
      rawLaws = json['laws'];
    } else if (json['laws_json'] is String && (json['laws_json'] as String).isNotEmpty) {
      try { rawLaws = jsonDecode(json['laws_json']); } catch (_) {}
    }

    List<dynamic> rawScenarios = [];
    if (json['scenarios_json'] is List) {
      rawScenarios = json['scenarios_json'];
    } else if (json['scenarios'] is List) {
      rawScenarios = json['scenarios'];
    } else if (json['scenarios_json'] is String && (json['scenarios_json'] as String).isNotEmpty) {
      try { rawScenarios = jsonDecode(json['scenarios_json']); } catch (_) {}
    }

    List<dynamic> rawSources = [];
    if (json['sources_json'] is List) {
      rawSources = json['sources_json'];
    } else if (json['official_sources'] is List) {
      rawSources = json['official_sources'];
    } else if (json['sources'] is List) {
      rawSources = json['sources'];
    } else if (json['sources_json'] is String && (json['sources_json'] as String).isNotEmpty) {
      try { rawSources = jsonDecode(json['sources_json']); } catch (_) {}
    }

    final accent = _colorFromHex(json['accent_color'] as String?);

    return AwarenessTopic(
      id: json['topic_id']?.toString() ?? json['id']?.toString() ?? '',
      title: json['title'] as String? ?? '',
      titleTe: json['title_te'] as String? ?? '',
      titleHi: json['title_hi'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      subtitleTe: json['subtitle_te'] as String? ?? '',
      subtitleHi: json['subtitle_hi'] as String? ?? '',
      icon: iconFromName(json['icon_name'] as String?),
      accentColor: accent,
      gradientColors: [accent.withValues(alpha: 0.8), accent],
      helplineNumber: json['helpline_number'] as String? ?? json['helplineNumber'] as String? ?? '',
      helplineLabel: json['helpline_label'] as String? ?? json['helplineLabel'] as String? ?? '',
      portalName: json['portal_name'] as String? ?? json['portalName'] as String? ?? '',
      portalUrl: json['portal_url'] as String? ?? json['portalUrl'] as String? ?? '',
      rights: rawRights.map((r) => AwarenessRight.fromJson(Map<String, dynamic>.from(r as Map))).toList(),
      laws: rawLaws.map((l) => AwarenessLaw.fromJson(Map<String, dynamic>.from(l as Map))).toList(),
      scenarios: rawScenarios.map((s) => AwarenessScenario.fromJson(Map<String, dynamic>.from(s as Map))).toList(),
      officialSources: rawSources.map((s) => AwarenessSource.fromJson(Map<String, dynamic>.from(s as Map))).toList(),
    );
  }

  static Color _colorFromHex(String? hexString, {Color fallback = const Color(0xFF0D9488)}) {
    if (hexString == null || hexString.isEmpty) return fallback;
    try {
      final buffer = StringBuffer();
      if (hexString.length == 6 || hexString.length == 7) buffer.write('ff');
      buffer.write(hexString.replaceFirst('#', ''));
      return Color(int.parse(buffer.toString(), radix: 16));
    } catch (_) {
      return fallback;
    }
  }

  static IconData iconFromName(String? name) {
    switch (name?.toLowerCase().trim()) {
      case 'train': return Icons.train_rounded;
      case 'traffic': return Icons.traffic_rounded;
      case 'shopping_bag':
      case 'consumer': return Icons.shopping_bag_rounded;
      case 'security':
      case 'cyber': return Icons.security_rounded;
      case 'female':
      case 'women': return Icons.health_and_safety_rounded;
      case 'badge':
      case 'employee': return Icons.badge_rounded;
      case 'home':
      case 'tenant': return Icons.home_work_rounded;
      case 'flight':
      case 'travel': return Icons.flight_takeoff_rounded;
      case 'gavel': return Icons.gavel_rounded;
      default: return Icons.shield_rounded;
    }
  }
}

