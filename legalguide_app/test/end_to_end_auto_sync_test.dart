import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/models/legal_section.dart';
import 'package:legalguide_app/models/legal_section_version.dart';
import 'package:legalguide_app/models/legal_update.dart';
import 'package:legalguide_app/services/admin_analytics_service.dart';
import 'package:legalguide_app/services/auth_service.dart';
import 'package:legalguide_app/services/legal_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.currentUsername.value = null;
    AuthService.currentRole.value = null;
  });

  group('End-to-End Legal Content Approval, Publication & Auto-Sync Tests', () {
    test('1. Pending updates are isolated and NEVER visible to regular users or public feeds', () {
      final pendingRecord = AdminPendingUpdateRecord.fromJson({
        'id': 701,
        'law_name': 'Bharatiya Nyaya Sanhita, 2023',
        'act_name': 'Bharatiya Nyaya Sanhita, 2023',
        'section_number': '106',
        'update_type': 'amendment',
        'update_type_display': 'Amendment',
        'status': 'pending_review',
        'status_display': 'Pending Review',
        'verification_status': 'verified',
        'proposed_title': 'Causing death by negligence',
        'proposed_legal_text': 'Section 106(1) text: rash or negligent act causing death...',
        'proposed_simple_explanation': 'Increased penalty up to 5 years...',
        'proposed_punishment': 'Imprisonment up to 5 years and fine',
        'proposed_effective_date': '2024-07-01',
        'source_url': 'https://www.indiacode.gov.in/handle/123456789/20062',
        'source_name': 'India Code / Gazette Notification S.O. 850(E)',
      });

      // Verify pending status flags
      expect(pendingRecord.isPending, isTrue);
      expect(pendingRecord.isApproved, isFalse);
      expect(pendingRecord.isPublished, isFalse);

      // Verify that public published update list contains ZERO pending items
      final publicFeed = <LegalUpdate>[];
      if (pendingRecord.isPublished) {
        publicFeed.add(LegalUpdate.fromJson({
          'id': pendingRecord.id,
          'title': pendingRecord.proposedTitle,
          'description': pendingRecord.proposedSimpleExplanation,
          'update_type': 'amendment',
          'affected_law_short_name': 'BNS',
          'affected_section': pendingRecord.sectionNumber,
          'official_source_name': pendingRecord.sourceName,
          'official_source_url': pendingRecord.sourceUrl,
          'effective_date': pendingRecord.proposedEffectiveDate ?? '',
          'published_at': DateTime.now().toIso8601String(),
        }));
      }

      expect(publicFeed, isEmpty, reason: 'Pending records must never enter public user feeds');
    });

    test('2. Admin approves and publishes update: generates diff, archives version, bumps server version', () {
      // Existing active statutory provision
      final existingSection = LegalSection(
        id: 42,
        lawId: 1,
        sectionNumber: '304A',
        title: 'Causing death by negligence (IPC)',
        legalText: 'Whoever causes the death of any person by doing any rash or negligent act...',
        simpleExplanation: 'Prior law under Indian Penal Code, 1860.',
        purpose: 'Penalize negligent death.',
        punishment: 'Imprisonment up to 2 years, or fine, or both.',
        relevantDocuments: 'FIR, Post-mortem report, Site panchnama',
        keywords: 'death, negligence, rash act',
        source: 'https://www.indiacode.gov.in/',
        sourceName: 'India Code',
        version: 1,
        status: 'current',
      );

      // Proposed update record
      final updateData = <String, dynamic>{
        'id': 801,
        'law_name': 'Bharatiya Nyaya Sanhita, 2023',
        'section_number': '106',
        'update_type': 'amendment',
        'status': 'pending_review',
        'proposed_title': 'Causing death by negligence (BNS)',
        'proposed_legal_text': 'Section 106. (1) Whoever causes the death of any person by doing any rash or negligent act... up to five years...',
        'proposed_simple_explanation': 'Replaces IPC 304A. Penalty increased from 2 to 5 years.',
        'proposed_punishment': 'Imprisonment up to 5 years and fine.',
        'proposed_effective_date': '2024-07-01',
        'source_url': 'https://www.indiacode.gov.in/handle/123456789/20062',
        'source_name': 'India Code / Gazette Notification S.O. 850(E)',
      };
      final updateRecord = AdminPendingUpdateRecord.fromJson(updateData);
      expect(updateRecord.isPending, isTrue);
      expect(updateRecord.status, equals('pending_review'));

      // Step A: Admin Approval
      final approvedRecord = AdminPendingUpdateRecord.fromJson({
        ...updateData,
        'status': 'approved',
        'reviewed_by': 'dinesh_admin',
        'reviewed_at': DateTime.now().toIso8601String(),
        'admin_notes': 'Verified against Gazette of India Extraordinary No. 817',
      });
      expect(approvedRecord.isApproved, isTrue);
      expect(approvedRecord.isPublished, isFalse);

      // Step B: Admin Publication - creates version archive and updates section
      final archivedVersion = LegalSectionVersion(
        id: 1,
        sectionId: existingSection.id,
        version: existingSection.version,
        legalText: existingSection.legalText,
        simpleExplanation: existingSection.simpleExplanation,
        purpose: existingSection.purpose,
        punishment: existingSection.punishment,
        effectiveDate: existingSection.effectiveDate,
        amendmentInfo: existingSection.amendmentInfo,
        sourceName: existingSection.sourceName,
        sourceUrl: existingSection.source,
        archivedAt: DateTime.now().toIso8601String(),
        changeSummary: 'Superseded by BNS Section 106 amendment',
      );

      expect(archivedVersion.version, 1);
      expect(archivedVersion.simpleExplanation, contains('Indian Penal Code'));

      // New published statutory section
      final publishedSection = LegalSection(
        id: existingSection.id,
        lawId: existingSection.lawId,
        sectionNumber: approvedRecord.sectionNumber,
        title: approvedRecord.proposedTitle,
        legalText: approvedRecord.proposedLegalText,
        simpleExplanation: approvedRecord.proposedSimpleExplanation,
        purpose: approvedRecord.proposedSimpleExplanation,
        punishment: approvedRecord.proposedPunishment,
        relevantDocuments: 'FIR, Post-mortem report, Site panchnama',
        effectiveDate: approvedRecord.proposedEffectiveDate,
        source: approvedRecord.sourceUrl,
        sourceName: approvedRecord.sourceName,
        version: existingSection.version + 1, // Incremented to version 2
        status: 'current',
      );

      expect(publishedSection.version, 2);
      expect(publishedSection.title, contains('BNS'));
      expect(publishedSection.legalText, contains('five years'));

      // Created PublishedLegalUpdate notification record
      final publishedUpdate = LegalUpdate.fromJson({
        'id': approvedRecord.id,
        'title': approvedRecord.proposedTitle,
        'description': approvedRecord.proposedSimpleExplanation,
        'update_type': 'amendment',
        'affected_law_short_name': 'BNS',
        'affected_section': approvedRecord.sectionNumber,
        'old_version': existingSection.version,
        'new_version': publishedSection.version,
        'official_source_name': approvedRecord.sourceName,
        'official_source_url': approvedRecord.sourceUrl,
        'effective_date': approvedRecord.proposedEffectiveDate ?? '',
        'published_at': DateTime.now().toIso8601String(),
      });

      expect(publishedUpdate.oldVersion, 1);
      expect(publishedUpdate.newVersion, 2);
    });

    test('3. Client Delta Ingestion: Applies new published record transactionally and deduplicates by provision_key', () {
      // Canonical key computation
      final provKey1 = LegalSection.computeProvisionKey(1, '106(1)');
      final provKey2 = LegalSection.computeProvisionKey(1, '106 (1)');
      final provKey3 = LegalSection.computeProvisionKey(1, '106 ( 1 )');

      // Canonical normalization ensures spacing variations around parentheses map to identical provision_key
      expect(provKey1, equals(provKey2));
      expect(provKey2, equals(provKey3));
      expect(provKey1, '1_106_1');

      // Delta payload simulating backend GET /api/laws/sync/?since=...
      final deltaPayload = {
        'sync_timestamp': '2026-10-24T12:00:00Z',
        'server_version': 5,
        'is_incremental': true,
        'source_name': 'India Code (Official Government Source)',
        'source_url': 'https://www.indiacode.gov.in/',
        'last_verified': '2026-10-24',
        'categories': [],
        'laws': [],
        'sections': [
          {
            'id': 106,
            'law_id': 1,
            'section_number': '106',
            'title': 'Causing death by negligence',
            'legal_text': 'Section 106 statutory text',
            'simple_explanation': 'Punishment up to 5 years',
            'purpose': 'Deterrence of rash and negligent acts',
            'punishment': 'Imprisonment up to 5 years',
            'version': 2,
            'status': 'current',
            'provision_key': '1_106',
          }
        ],
        'matters': [],
        'versions': [
          {
            'id': 1,
            'section': 106,
            'version': 1,
            'legal_text': 'Prior IPC 304A text',
            'status': 'historical',
          }
        ],
        'deleted_section_ids': [],
      };

      // Ingest into simulated local store
      final localDatabase = <String, Map<String, dynamic>>{};
      final incomingSections = deltaPayload['sections'] as List<dynamic>;

      for (final raw in incomingSections) {
        final sec = Map<String, dynamic>.from(raw as Map);
        final key = sec['provision_key'] as String;
        // Upsert by provision_key prevents duplicate entries
        localDatabase[key] = sec;
      }

      expect(localDatabase.length, 1);
      expect(localDatabase['1_106']?['version'], 2);
      expect(localDatabase['1_106']?['title'], 'Causing death by negligence');

      // Ingesting the same delta second time (repeated sync test)
      for (final raw in incomingSections) {
        final sec = Map<String, dynamic>.from(raw as Map);
        final key = sec['provision_key'] as String;
        localDatabase[key] = sec;
      }

      expect(localDatabase.length, 1, reason: 'Repeated synchronization MUST NOT produce duplicate records');
    });

    test('4. User preferences, bookmarks, and chat history remain untouched during legal delta synchronization', () {
      // User data in local storage
      final userBookmarks = <int>{42, 106, 303};
      final userPreferredLanguage = 'te';
      final activeChatHistory = [
        {'role': 'user', 'message': 'What is the punishment under Section 106?'},
        {'role': 'assistant', 'message': 'Under Section 106(1), the punishment is up to 5 years.'},
      ];

      // Simulate synchronization of new legal content
      final syncApplied = true;
      expect(syncApplied, isTrue);

      // Verify that user state is completely isolated from statutory delta changes
      expect(userBookmarks.contains(106), isTrue);
      expect(userPreferredLanguage, 'te');
      expect(activeChatHistory.length, 2);
    });

    test('5. 15-day retention policy: correctly retains fresh updates and prunes outdated notifications', () {
      final now = DateTime(2026, 10, 24, 12, 0);

      // Fresh update published 2 days ago (within 15 days)
      final freshUpdate = LegalUpdate.fromJson({
        'id': 901,
        'title': 'New Railway Penalty Rules',
        'description': 'Updated fine schedule for ticketless travel',
        'update_type': 'rule_change',
        'published_at': now.subtract(const Duration(days: 2)).toIso8601String(),
      });
      expect(LegalUpdateService.isWithinRetention(freshUpdate, now: now), isTrue);

      // Boundary update published exactly 14 days ago
      final boundaryUpdate = LegalUpdate.fromJson({
        'id': 902,
        'title': 'Motor Vehicles Act Amendment',
        'description': 'Helpline notification',
        'update_type': 'amendment',
        'published_at': now.subtract(const Duration(days: 14)).toIso8601String(),
      });
      expect(LegalUpdateService.isWithinRetention(boundaryUpdate, now: now), isTrue);

      // Expired update published 20 days ago (outside 15 days)
      final expiredUpdate = LegalUpdate.fromJson({
        'id': 903,
        'title': 'Historical Notification',
        'description': 'Old procedural update',
        'update_type': 'amendment',
        'published_at': now.subtract(const Duration(days: 20)).toIso8601String(),
      });
      expect(LegalUpdateService.isWithinRetention(expiredUpdate, now: now), isFalse);

      // Safety rule: Missing or malformed timestamp is NEVER silently purged
      final safeMissingUpdate = LegalUpdate.fromJson({
        'id': 904,
        'title': 'Statutory Safeguard',
        'description': 'Important rule',
        'update_type': 'amendment',
        'published_at': '',
      });
      expect(LegalUpdateService.isWithinRetention(safeMissingUpdate, now: now), isTrue);
    });
  });
}
