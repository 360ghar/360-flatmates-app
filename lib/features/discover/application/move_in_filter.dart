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

  // The backend counts calendar days in India, wherever the phone is. UTC dates
  // here, so that no clock change makes a day shorter or longer.
  final india = (now ?? DateTime.now()).toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  DateTime inDays(int days) =>
      DateTime.utc(india.year, india.month, india.day + days);
  DateTime inMonths(int months) =>
      DateTime.utc(india.year, india.month + months);
  final availableDay = DateTime.utc(
    availableFrom.year,
    availableFrom.month,
    availableFrom.day,
  );
  bool before(DateTime boundary) => availableDay.isBefore(boundary);

  return switch (normalized) {
    'immediate' => before(inDays(8)),
    'within_1_week' => before(inDays(8)),
    'within_2_weeks' => before(inDays(15)),
    'this_month' => before(inMonths(1)),
    'next_month' => !availableDay.isBefore(inMonths(1)) && before(inMonths(2)),
    'within_1_month' => before(inDays(30)),
    'within_2_months' => before(inDays(60)),
    'within_3_months' => before(inDays(90)),
    _ => true,
  };
}
