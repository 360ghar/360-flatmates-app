import 'package:flatmates_app/features/discover/application/move_in_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The windows of the backend (`move_in_window` in
  // app/repositories/property_query_builder.py), in calendar days from today.
  // The feed asks the server first and filters the answer again here, so a
  // narrower or wider window on this side hides rows or shows wrong ones.
  bool inWindow(String filter, DateTime today, DateTime day) {
    int days(DateTime d) => DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final untilNextMonth = days(DateTime(today.year, today.month + 1));
    return switch (filter) {
      'immediate' || 'within_1_week' => days(day) < 8,
      'within_2_weeks' => days(day) < 15,
      'this_month' => days(day) < untilNextMonth,
      'next_month' =>
        days(day) >= untilNextMonth &&
            days(day) < days(DateTime(today.year, today.month + 2)),
      'within_1_month' => days(day) < 30,
      'within_2_months' => days(day) < 60,
      _ => days(day) < 90, // within_3_months
    };
  }

  const filters = [
    'immediate',
    'within_1_week',
    'within_2_weeks',
    'this_month',
    'next_month',
    'within_1_month',
    'within_2_months',
    'within_3_months',
  ];

  // Every day of a leap year, so both clock changes of a zone with summer time
  // are in it (CI runs with TZ=America/New_York).
  test('every filter keeps the days the backend keeps', () {
    for (var t = 0; t < 366; t++) {
      final now = DateTime(2028, 1, 1 + t, 21, 30);
      for (var d = -30; d <= 120; d++) {
        final day = DateTime(now.year, now.month, now.day + d);
        for (final filter in filters) {
          if (listingMatchesMoveInFilter(day, filter, now: now) !=
              inWindow(filter, now, day)) {
            fail('$filter on $now is wrong about a home free from $day');
          }
        }
      }
    }
  });
}
