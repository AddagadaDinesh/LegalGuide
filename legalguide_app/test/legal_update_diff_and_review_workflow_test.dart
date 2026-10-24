import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/screens/legal_update_detail_screen.dart';
import 'package:legalguide_app/services/admin_analytics_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Legal Updates Diff, Workflow & 15-Day Retention Tests', () {
    testWidgets('1. Diff presentation displays added, removed, and context lines correctly', (tester) async {
      final update = AdminPendingUpdateRecord.fromJson({
        'id': 50,
        'law_name': 'Bharatiya Nyaya Sanhita, 2023',
        'act_name': 'Bharatiya Nyaya Sanhita, 2023',
        'section_number': '106',
        'proposed_title': 'Causing death by negligence',
        'status': 'pending_review',
        'status_display': 'Pending Review',
        'verification_status': 'verified',
        'proposed_legal_text': 'Line 1: Whoever causes death by rash or negligent act.\nLine 2: New punishment clause inserted.',
        'existing_legal_text': 'Line 1: Whoever causes death by rash or negligent act.\nLine 2: Old punishment clause.',
        'detected_diff': '@@ -1,2 +1,2 @@\n Line 1: Whoever causes death by rash or negligent act.\n-Line 2: Old punishment clause.\n+Line 2: New punishment clause inserted.',
        'source_url': 'https://www.indiacode.gov.in/',
        'source_name': 'Official Gazette Notification S.O. 850(E)',
        'previous_version': 1,
        'approved_version': 2,
        'change_reason': 'Harmonizing punishment with statutory guidelines.',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LegalUpdateDetailScreen(update: update),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Screen title and status
      expect(find.text('Legal Update Review'), findsOneWidget);
      expect(find.text('PENDING REVIEW'), findsWidgets);

      // Verify Section A: Legal Update Information
      expect(find.text('Legal Update Information'), findsOneWidget);
      expect(find.text('Bharatiya Nyaya Sanhita, 2023'), findsWidgets);
      expect(find.text('Section 106: Causing death by negligence'), findsOneWidget);
      expect(find.text('v1.0'), findsOneWidget); // Previous version
      expect(find.text('v2.0'), findsOneWidget); // New version

      // Verify Section B: Detected Diff Comparison
      expect(find.text('Detected Diff Comparison'), findsOneWidget);
      expect(find.text('Visual Changes'), findsOneWidget);
      expect(find.text('Updated Version'), findsOneWidget);
      expect(find.text('Previous Version'), findsWidgets);

      // Verify What Changed card
      expect(find.text('What Changed'), findsOneWidget);
      expect(find.textContaining('added'), findsWidgets);

      // Verify Why It Matters card
      expect(find.text('Why It Matters'), findsOneWidget);
      expect(find.text('Harmonizing punishment with statutory guidelines.'), findsOneWidget);

      // Verify diff line elements
      expect(find.text('Line 2: New punishment clause inserted.'), findsOneWidget);
      expect(find.text('Line 2: Old punishment clause.'), findsOneWidget);

      // Test switching to "Updated Version" tab
      await tester.ensureVisible(find.text('Updated Version'));
      await tester.tap(find.text('Updated Version'));
      await tester.pumpAndSettle();
      expect(find.text('Official Proposed Text'), findsOneWidget);
      expect(find.textContaining('Whoever causes death by rash or negligent act'), findsOneWidget);

      // Test switching to "Previous Version" tab
      await tester.ensureVisible(find.byIcon(Icons.history_rounded));
      await tester.tap(find.byIcon(Icons.history_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Active Law Snapshot'), findsOneWidget);
      expect(find.textContaining('Old punishment clause'), findsOneWidget);
    });

    testWidgets('2. Identical text diff shows clear no-differences message', (tester) async {
      final update = AdminPendingUpdateRecord.fromJson({
        'id': 51,
        'act_name': 'Bharatiya Nyaya Sanhita, 2023',
        'section_number': '101',
        'proposed_title': 'Section 101',
        'status': 'pending_review',
        'status_display': 'Pending Review',
        'proposed_legal_text': 'Identical statutory text.',
        'existing_legal_text': 'Identical statutory text.',
        'detected_diff': '',
        'source_url': 'https://www.indiacode.gov.in/',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LegalUpdateDetailScreen(update: update),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No differences detected. Statutory wording in both versions is identical.'),
        findsOneWidget,
      );
    });

    testWidgets('3. Audit Trail handles missing fields with "Not available"', (tester) async {
      final update = AdminPendingUpdateRecord.fromJson({
        'id': 52,
        'act_name': 'Bharatiya Nyaya Sanhita, 2023',
        'section_number': '102',
        'proposed_title': 'Section 102',
        'status': 'pending_review',
        'status_display': 'Pending Review',
        'proposed_legal_text': 'Section 102 text',
        'source_url': 'https://www.indiacode.gov.in/',
        // No review, approved, or published info
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LegalUpdateDetailScreen(update: update),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Review History & Audit Trail'), findsOneWidget);
      expect(find.text('Not available'), findsWidgets);
    });
  });
}
