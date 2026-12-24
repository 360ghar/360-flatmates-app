import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flatmates_app/features/shared/presentation/components.dart';
import 'package:flatmates_app/features/swipe/presentation/widgets/swipe_deck_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

/// The backend seed ships its cities without coordinates.
class _CitiesBootstrap extends FakeBootstrapController {
  @override
  Future<BootstrapData?> build() async => BootstrapData(
    profile: fakeBootstrapData().profile,
    catalogs: const [
      CatalogEntryModel(
        key: 'flatmates_popular_cities',
        version: 1,
        payload: {
          'items': [
            {'id': 'pune', 'label': 'Pune', 'popular': true},
          ],
        },
      ),
    ],
  );
}

void main() {
  testWidgets('a city without coordinates filters the deck by name', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
    final api = RecordingApi(
      (_) => ok({'items': <dynamic>[], 'next_cursor': null}),
    );
    await tester.pumpWidget(
      await testableWidgetAsync(
        overrides: [
          apiClientProvider.overrideWithValue(api.client),
          bootstrapControllerProvider.overrideWith(_CitiesBootstrap.new),
        ],
        child: const Scaffold(body: SwipeDeckHeader()),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SwipeDeckHeader)),
    );

    await tester.tap(find.byType(FlatmatesLocationChip));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pune'));
    await tester.pumpAndSettle();

    final filters = container.read(discoverFiltersProvider);
    expect(filters?.location, 'Pune');
    expect(filters?.latitude, isNull);
    expect(filters?.longitude, isNull);
  });
}
