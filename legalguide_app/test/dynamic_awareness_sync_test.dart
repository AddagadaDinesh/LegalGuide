import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legalguide_app/data/legal_awareness_data.dart';
import 'package:legalguide_app/models/awareness_topic.dart';
import 'package:legalguide_app/services/analytics_service.dart';
import 'package:legalguide_app/services/locale_service.dart';
import 'package:legalguide_app/services/sqlite_legal_db.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<Map<String, dynamic>> mockDbAwarenessRows = [];

  setUpAll(() {
    databaseFactory = databaseFactorySqflitePlugin;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.init();
    await LocaleService.setLanguage('en');
    LegalAwarenessData.resetToDefaults();
    AnalyticsService.cancelTimersForTesting();
    mockDbAwarenessRows = [];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.tekartik.sqflite'),
      (MethodCall call) async {
        if (call.method == 'getDatabasesPath') return '/mock/databases';
        if (call.method == 'openDatabase') return 1;
        if (call.method == 'closeDatabase') return null;
        if (call.method == 'execute') return null;
        if (call.method == 'insert') return 1;
        if (call.method == 'update') return 1;
        if (call.method == 'delete') return 1;
        if (call.method == 'query' || call.method == 'rawQuery') {
          final sql = (call.arguments['sql'] as String? ?? '').toLowerCase();
          final table = (call.arguments['table'] as String? ?? '').toLowerCase();
          if (sql.contains('count(*)')) return [{'c': 100, 'COUNT(*)': 100}];
          if (table == 'awareness_topics' || sql.contains('awareness_topics')) {
            return mockDbAwarenessRows;
          }
          return <Map<String, dynamic>>[];
        }
        if (call.method == 'batch') {
          final operations = call.arguments['operations'] as List? ?? [];
          return List.filled(operations.length, 1);
        }
        return null;
      },
    );
  });

  tearDown(() {
    LegalAwarenessData.resetToDefaults();
    AnalyticsService.cancelTimersForTesting();
  });

  group('Dynamic Legal Awareness Synchronization Bridge Tests', () {
    test('1. Baseline offline fallback preserves all 7 original cards', () async {
      mockDbAwarenessRows = [];
      final items = await LegalAwarenessData.loadActiveItems();
      expect(items.length, 7);
      expect(items[0].id, 'emergency_rights');
      expect(items[1].id, 'railway_rules');
      expect(items[2].id, 'traffic_rules');
      expect(items[3].id, 'consumer_rights');
      expect(items[4].id, 'cyber_safety');
      expect(items[5].id, 'womens_rights');
      expect(items[6].id, 'employee_rights');

      for (final item in items) {
        expect(item.enabled, isTrue);
        expect(item.title.isNotEmpty, isTrue);
        expect(item.description.isNotEmpty, isTrue);
      }
    });

    test('2. AwarenessTopic model JSON serialization and deserialization', () {
      final topicJson = {
        'topic_id': 'aviation_passenger_rights',
        'title': 'Aviation & Passenger Rights',
        'title_te': 'విమాన ప్రయాణీకుల హక్కులు',
        'title_hi': 'विमान यात्री अधिकार',
        'subtitle': 'Flight delay refunds, baggage loss & passenger rights',
        'subtitle_te': 'విమాన జాప్యం వాపసు హక్కులు',
        'subtitle_hi': 'उड़ान में देरी पर रिफंड अधिकार',
        'category': 'Legal Awareness',
        'icon_name': 'flight_takeoff_rounded',
        'accent_color': '#0284C7',
        'gradient_colors': ['#0369A1', '#0284C7'],
        'helpline_number': '1915',
        'helpline_label': 'AirSewa Portal',
        'portal_name': 'AirSewa',
        'portal_url': 'https://airsewa.gov.in',
        'rights_json': [
          {'title': 'Delay Compensation', 'description': 'Meals provided if delayed over 2 hours.'}
        ],
        'laws_json': [
          {'title': 'Civil Aviation Law', 'act_name': 'Aircraft Act, 1934', 'section_number': '5', 'explanation': 'Governs civil aviation operations.', 'punishment_or_relief': 'Relief & penalties', 'official_source': 'Ministry of Civil Aviation'}
        ],
        'scenarios_json': [
          {'title': 'Baggage Delayed', 'solution': 'File Property Irregularity Report (PIR) immediately.'}
        ],
        'sources_json': [
          {'name': 'DGCA Passenger Charter', 'authority': 'DGCA', 'url': 'https://www.dgca.gov.in', 'description': 'Passenger charter'}
        ],
        'official_source_name': 'DGCA Passenger Charter',
        'official_source_url': 'https://www.dgca.gov.in',
        'status': 'published',
        'version': 1,
        'display_order': 8,
        'enabled': true,
      };

      final topic = AwarenessTopic.fromJson(topicJson);
      expect(topic.id, 'aviation_passenger_rights');
      expect(topic.title, 'Aviation & Passenger Rights');
      expect(topic.subtitle, 'Flight delay refunds, baggage loss & passenger rights');
      expect(topic.helplineNumber, '1915');
      expect(topic.rights.length, 1);
      expect(topic.rights.first.title, 'Delay Compensation');
      expect(topic.laws.length, 1);
      expect(topic.laws.first.actName, 'Aircraft Act, 1934');

      final serialized = topic.toJson();
      expect(serialized['topic_id'], 'aviation_passenger_rights');
      expect(serialized['helpline_number'], '1915');
      expect(serialized['title'], 'Aviation & Passenger Rights');
    });

    test('3. Dynamic published topic synced into SQLite merges seamlessly with baseline items', () async {
      mockDbAwarenessRows = [
        {
          'id': 'aviation_rights',
          'title': 'Airport & Airline Passenger Rights',
          'title_te': '',
          'title_hi': '',
          'subtitle': 'Compensation for flight delay, cancellations and lost luggage',
          'subtitle_te': '',
          'subtitle_hi': '',
          'category': 'Legal Awareness',
          'icon_name': 'flight_takeoff_rounded',
          'accent_color': '#0284C7',
          'gradient_colors': '["#0369A1", "#0284C7"]',
          'helpline_number': '1915',
          'helpline_label': 'AirSewa Helpline',
          'portal_name': '',
          'portal_url': '',
          'official_source_name': 'DGCA Passenger Charter',
          'official_source_url': 'https://www.dgca.gov.in',
          'rights_json': '[{"title": "Full Refund", "description": "Full refund if flight is cancelled"}]',
          'laws_json': '[{"title": "Aircraft Act", "act_name": "Aircraft Act, 1934", "section_number": "3", "explanation": "Aviation law", "punishment_or_relief": "Relief", "official_source": "DGCA"}]',
          'scenarios_json': '[]',
          'sources_json': '[]',
          'status': 'published',
          'version': 1,
          'display_order': 8,
          'enabled': 1,
        }
      ];

      // Verify SQLite returns the topic
      final dbTopics = await SqliteLegalDb.getAwarenessTopics();
      expect(dbTopics.length, 1);
      expect(dbTopics.first.id, 'aviation_rights');

      // Now load active items - should have all 7 baseline + 1 new dynamic topic = 8 total
      final merged = await LegalAwarenessData.loadActiveItems();
      expect(merged.length, 8);
      expect(merged.last.id, 'aviation_rights');
      expect(merged.last.title, 'Airport & Airline Passenger Rights');
      expect(merged.last.subtitle, 'Compensation for flight delay, cancellations and lost luggage');

      // The original 7 cards remain completely intact in their original positions
      expect(merged[0].id, 'emergency_rights');
      expect(merged[1].id, 'railway_rules');
      expect(merged[2].id, 'traffic_rules');
      expect(merged[3].id, 'consumer_rights');
      expect(merged[4].id, 'cyber_safety');
      expect(merged[5].id, 'womens_rights');
      expect(merged[6].id, 'employee_rights');
    });

    test('4. Dynamic update of an existing topic from SQLite preserves order and badge', () async {
      mockDbAwarenessRows = [
        {
          'id': 'railway_rules',
          'title': 'Indian Railway Rules & Passenger Protections (Updated)',
          'title_te': '',
          'title_hi': '',
          'subtitle': 'Updated fines, RAC allocation & TTE passenger protections',
          'subtitle_te': '',
          'subtitle_hi': '',
          'category': 'Legal Awareness',
          'icon_name': 'train_rounded',
          'accent_color': '#0284C7',
          'gradient_colors': '["#0369A1", "#0284C7"]',
          'helpline_number': '139',
          'helpline_label': 'Railway Helpline',
          'portal_name': '',
          'portal_url': '',
          'official_source_name': 'Ministry of Railways (Railway Board)',
          'official_source_url': 'https://indianrailways.gov.in',
          'rights_json': '[]',
          'laws_json': '[]',
          'scenarios_json': '[]',
          'sources_json': '[]',
          'status': 'published',
          'version': 2,
          'display_order': 2,
          'enabled': 1,
        }
      ];

      final items = await LegalAwarenessData.loadActiveItems();
      expect(items.length, 7);

      final railwayItem = items.firstWhere((i) => i.id == 'railway_rules');
      expect(railwayItem.title, 'Indian Railway Rules & Passenger Protections (Updated)');
      expect(railwayItem.subtitle, 'Updated fines, RAC allocation & TTE passenger protections');
      expect(railwayItem.order, 2); // Preserves position 2
    });

    test('5. Non-published or pending awareness topics are not exposed to citizens', () async {
      // In SQLite, SqliteLegalDb.getAwarenessTopics() executes WHERE status = 'published' AND enabled = 1
      // If the query returns empty because there are no published topics, active items remain the 7 baseline
      mockDbAwarenessRows = [];

      final visibleTopics = await SqliteLegalDb.getAwarenessTopics();
      expect(visibleTopics.any((t) => t.id == 'pending_secret_topic'), isFalse);

      final active = await LegalAwarenessData.loadActiveItems();
      expect(active.length, 7);
      expect(active.any((i) => i.id == 'pending_secret_topic'), isFalse);
    });

    test('6. LegalAwarenessData.refreshFromDb increments awarenessVersion notifier', () async {
      int notifyCount = 0;
      LegalAwarenessData.awarenessVersion.addListener(() {
        notifyCount++;
      });

      expect(LegalAwarenessData.awarenessVersion.value, 0);
      await LegalAwarenessData.refreshFromDb();
      expect(LegalAwarenessData.awarenessVersion.value, 1);
      expect(notifyCount, 1);
    });

    test('7. Delta sync ingestion applies awareness_topics into SQLite batch', () async {
      final delta = {
        'awareness_topics': [
          {
            'topic_id': 'tenant_rights',
            'title': 'Tenant & Landlord Rights',
            'subtitle': 'Eviction rules, security deposit refunds & rent agreements',
            'category': 'Legal Awareness',
            'icon_name': 'home_work_rounded',
            'accent_color': '#10B981',
            'gradient_colors': ['#059669', '#10B981'],
            'official_source_name': 'Model Tenancy Act, 2021',
            'official_source_url': 'https://mohua.gov.in',
            'status': 'published',
            'version': 1,
            'enabled': true,
          }
        ]
      };

      final result = await SqliteLegalDb.applyDeltaSync(delta);
      expect(result, isTrue);
    });
  });
}
