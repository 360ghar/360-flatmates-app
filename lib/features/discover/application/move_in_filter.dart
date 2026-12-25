String? normalizeMoveInFilter(String? value) {
  final normalized = value?.trim().toLowerCase().replaceAll('-', '_');
  if (normalized == null ||
      normalized.isEmpty ||
      normalized == 'all' ||
      normalized == 'any' ||
      normalized == 'anytime' ||
      normalized == 'flexible' ||
      normalized == 'just_exploring') {
    return null;
  }
  return switch (normalized) {
    'immediate' || 'immediately' || 'now' => 'immediate',
    'within_1_week' || 'one_week' || 'within_a_week' => 'within_1_week',
    'within_2_weeks' || 'two_weeks' => 'within_2_weeks',
    'this_month' => 'this_month',
    'within_1_month' || 'within_a_month' => 'within_1_month',
    'next_month' => 'next_month',
    'within_2_months' || 'two_months' => 'within_2_months',
    'within_3_months' || 'three_months' => 'within_3_months',
    _ => null,
  };
}

bool listingMatchesMoveInFilter(
  DateTime? availableFrom,
  String? filter, {
  DateTime? now,
}) {
  final normalized = normalizeMoveInFilter(filter);
  if (normalized == null) return true;
  if (availableFrom == null) return false;

  final localNow = now?.toLocal() ?? DateTime.now();
  final today = DateTime(localNow.year, localNow.month, localNow.day);
  final availableDay = availableFrom.toLocal();

  // Calendar days: `Duration(days: n)` is off by one hour, and so by one day,
  // when the clocks change on the way.
  DateTime inDays(int days) =>
      DateTime(today.year, today.month, today.day + days);
  bool before(DateTime boundary) => availableDay.isBefore(boundary);

  return switch (normalized) {
    'immediate' => before(inDays(8)),
    'within_1_week' => before(inDays(8)),
    'within_2_weeks' => before(inDays(15)),
    'this_month' => before(DateTime(today.year, today.month + 1)),
    'next_month' =>
      !availableDay.isBefore(DateTime(today.year, today.month + 1)) &&
          before(DateTime(today.year, today.month + 2)),
    'within_1_month' => before(inDays(30)),
    'within_2_months' => before(inDays(60)),
    'within_3_months' => before(inDays(90)),
    _ => true,
  };
}
