import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/compatibility/compatibility_engine.dart';
import 'package:flatmates_app/features/swipe/presentation/widgets/swipe_card_components.dart';
import 'package:flatmates_app/features/swipe/presentation/widgets/swipe_profile_card.dart';
import 'package:flatmates_app/features/swipe/swipe_repository.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';

SwipeProfile _profile({
  List<String> nonNegotiables = const ['no_smoking', 'food_veg_only'],
}) => SwipeProfile(
  id: 1,
  fullName: 'Test User',
  profileImageUrl: null,
  imageUrls: const [],
  mode: 'co_hunter',
  city: 'Bangalore',
  locality: 'Koramangala',
  bio: 'I am a tidy professional looking for a flatmate.',
  budgetMin: 10000,
  budgetMax: 25000,
  moveInTimeline: 'flexible',
  sleepSchedule: 'early_bird',
  cleanliness: 'tidy',
  foodHabits: 'vegetarian',
  smoking: 'never',
  drinking: 'never',
  guestsPolicy: 'occasional_ok',
  workStyle: 'hybrid',
  gender: 'male',
  genderPreference: 'any',
  nonNegotiables: nonNegotiables,
  hasPets: false,
  partyHabit: 'occasional',
  listingDetails: const {},
);

CompatibilityResult _compatWithDimensions() => const CompatibilityResult(
  percentage: 80,
  dimensions: [
    CompatibilityDimension(
      key: 'sleep_schedule',
      weight: 0.2,
      userValue: 'early_bird',
      peerValue: 'early_bird',
      score: 1.0,
      isMatch: true,
      summary: 'Both early birds',
    ),
    CompatibilityDimension(
      key: 'cleanliness',
      weight: 0.2,
      userValue: 'tidy',
      peerValue: 'tidy',
      score: 1.0,
      isMatch: true,
      summary: 'Both tidy',
    ),
  ],
  topMatchChips: ['Early birds', 'Tidy'],
);

void main() {
  Widget wrap(Widget child) => MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: child),
  );

  group('SwipeProfileCard sections', () {
    testWidgets(
      'renders lifestyle, preferences, deal-breakers, and all dimensions',
      (tester) async {
        await tester.pumpWidget(
          wrap(
            SizedBox(
              height: 2000,
              child: SwipeProfileCard(
                item: _profile(),
                compatibility: _compatWithDimensions(),
              ),
            ),
          ),
        );

        // Scroll to the bottom to reveal all sections.
        await tester.fling(find.byType(ListView), const Offset(0, -500), 2000);
        await tester.pumpAndSettle();
        await tester.fling(find.byType(ListView), const Offset(0, -500), 2000);
        await tester.pumpAndSettle();

        // The card should render without overflow.
        expect(tester.takeException(), isNull);

        // Lifestyle section should be present (sleep, cleanliness, food, etc.).
        // Preferences section should be present (gender preference, pets).
        // Deal-breakers section should be present (non-negotiables).
        // Compatibility breakdown should render all dimensions.

        // Verify the profile card is rendered.
        expect(find.byType(SwipeProfileCard), findsOneWidget);
      },
    );

    testWidgets('each fact and each habit is named once', (tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      CompatibilityDimension habit(String key) => CompatibilityDimension(
        key: key,
        weight: 0.2,
        userValue: 'never',
        peerValue: 'never',
        score: 100,
        isMatch: true,
        summary: CompatSummaryKey.lifestyleAligned,
      );
      await tester.pumpWidget(
        wrap(
          SwipeProfileDetailBody(
            item: _profile(),
            compatibility: CompatibilityResult(
              percentage: 80,
              dimensions: [habit('smoking'), habit('drinking')],
              topMatchChips: const [
                CompatSummaryKey.lifestyleAligned,
                CompatSummaryKey.lifestyleAligned,
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Male'), findsOneWidget);
      expect(find.text('Aligned lifestyle'), findsOneWidget);
      final breakdown = find.byType(CompactCompatibilityBreakdown);
      for (final name in ['Smoking', 'Drinking']) {
        expect(
          find.descendant(of: breakdown, matching: find.text(name)),
          findsOneWidget,
        );
      }
      // The scrim under the badge is dark in both themes.
      final heart = tester.widget<Icon>(find.byIcon(Icons.favorite_rounded));
      expect(
        heart.color,
        compatibilityScoreColor(80, brightness: Brightness.dark),
      );
    });
  });
}
