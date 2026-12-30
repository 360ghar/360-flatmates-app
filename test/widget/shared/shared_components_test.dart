import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flatmates_app/features/shared/presentation/flatmates_availability_pill.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';

void main() {
  group('AvailabilityPill.resolve', () {
    testWidgets('returns underReview for pending_review status', (
      tester,
    ) async {
      AvailabilityPill? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) {
              result = AvailabilityPill.resolve(
                context: context,
                status: 'pending_review',
                availableFrom: null,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.variant, AvailabilityVariant.underReview);
    });

    testWidgets('returns underReview for under_review status', (tester) async {
      AvailabilityPill? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) {
              result = AvailabilityPill.resolve(
                context: context,
                status: 'under_review',
                availableFrom: null,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.variant, AvailabilityVariant.underReview);
    });

    testWidgets('returns available for past availableFrom date', (
      tester,
    ) async {
      AvailabilityPill? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) {
              result = AvailabilityPill.resolve(
                context: context,
                status: 'live',
                availableFrom: DateTime(2020),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.variant, AvailabilityVariant.available);
    });

    testWidgets('returns null when no status and no date', (tester) async {
      AvailabilityPill? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) {
              result = AvailabilityPill.resolve(
                context: context,
                status: null,
                availableFrom: null,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(result, isNull);
    });
  });
}
