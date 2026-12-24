import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flatmates_app/features/discover/presentation/widgets/filter_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

void main() {
  testWidgets('furnishing is applied once, as the furnishing filter only', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
    final api = RecordingApi(
      (_) => ok({'items': <dynamic>[], 'next_cursor': null}),
    );
    await tester.pumpWidget(
      await testableWidgetAsync(
        overrides: [apiClientProvider.overrideWithValue(api.client)],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFiltersSheet(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('open')),
    );
    container
        .read(discoverFiltersProvider.notifier)
        .set(const DiscoverFilters(furnishing: ['unfurnished']));
    final applied = <DiscoverFilters?>[];
    container.listen(discoverFiltersProvider, (_, next) => applied.add(next));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('search_show_results_button')));
    await tester.pumpAndSettle();

    expect(applied, hasLength(1));
    expect(applied.single?.furnishing, ['unfurnished']);
    expect(applied.single?.features, isEmpty);
  });
}
