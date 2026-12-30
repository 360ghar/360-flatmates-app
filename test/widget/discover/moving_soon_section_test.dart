import 'package:flatmates_app/features/discover/data/property_listing_dto.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flatmates_app/features/discover/presentation/widgets/discover_support_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

/// A home the server lists as free [days] calendar days from [today].
PropertyListing _freeIn(int days, DateTime today) {
  final day = DateTime.utc(today.year, today.month, today.day + days);
  return PropertyListingDto.fromJson({
    'id': days + 100,
    'title': 'Free in $days',
    'available_from': day.toIso8601String().substring(0, 10),
  });
}

void main() {
  testWidgets('homes free from today up to a week ahead, each with its day', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(2000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final today = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );

    await tester.pumpWidget(
      testableWidget(
        child: Material(
          child: MovingSoonSection(
            items: [for (var d = -1; d <= 8; d++) _freeIn(d, today)],
          ),
        ),
      ),
    );

    expect(find.text('Moving in today'), findsOneWidget);
    expect(find.text('Moving in tomorrow'), findsOneWidget);
    for (var d = 2; d <= 7; d++) {
      expect(find.text('Moving in $d days'), findsOneWidget);
    }
    expect(find.text('Free in -1'), findsNothing);
    expect(find.text('Free in 8'), findsNothing);
  });
}
