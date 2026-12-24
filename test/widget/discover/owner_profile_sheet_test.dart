import 'package:flatmates_app/core/compatibility/compatibility_engine.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flatmates_app/features/discover/presentation/widgets/owner_profile_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_helpers.dart';

Future<void> _pump(WidgetTester tester, Map<String, dynamic>? profile) async {
  await tester.pumpWidget(
    await testableWidgetAsync(
      overrides: [
        peerProfileProvider.overrideWith((ref, id) async => profile),
        peerCompatibilityProvider.overrideWith(
          (ref, id) async => const CompatibilityResult(
            percentage: 82,
            dimensions: [],
            topMatchChips: [],
          ),
        ),
      ],
      child: Material(
        child: OwnerProfileSheet(
          ownerId: 201,
          listingOwnerName: 'Ananya',
          onSendMessage: () {},
          onScheduleVisit: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
  });

  testWidgets('the owner sheet shows the compatibility score it loaded', (
    tester,
  ) async {
    // The profile itself carries no match_percentage.
    await _pump(tester, {'id': 201, 'has_pets': true});

    expect(find.textContaining('82%'), findsWidgets);
  });

  testWidgets('a profile that did not load shows no score', (tester) async {
    await _pump(tester, null);

    expect(find.textContaining('82%'), findsNothing);
  });
}
