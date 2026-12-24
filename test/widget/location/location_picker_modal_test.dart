import 'package:flatmates_app/core/location/location_data.dart';
import 'package:flatmates_app/core/location/place_suggestion.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/location/application/location_search_provider.dart';
import 'package:flatmates_app/features/location/presentation/location_picker_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_helpers.dart';

class _CitiesBootstrap extends BootstrapController {
  @override
  Future<BootstrapData> build() async => BootstrapData(
    profile: fakeBootstrapData().profile,
    catalogs: const [
      CatalogEntryModel(
        key: 'flatmates_popular_cities',
        version: 1,
        payload: {
          'items': [
            {
              'id': 'soon',
              'label': 'Soon City',
              'coming_soon': true,
              'latitude': 28.60,
              'longitude': 77.20,
            },
            {
              'id': 'open',
              'label': 'Open City',
              'latitude': 28.45,
              'longitude': 77.02,
            },
          ],
        },
      ),
    ],
  );
}

class _OnePlace extends LocationSearchNotifier {
  @override
  LocationSearchState build() => const LocationSearchState(
    suggestions: [
      PlaceSuggestion(
        placeId: 'p',
        description: 'Station Road',
        mainText: 'Station Road',
        secondaryText: '',
        source: PlaceSuggestionSource.nominatim,
        latitude: 28.60,
        longitude: 77.20,
      ),
    ],
  );
}

void main() {
  testWidgets('a place next to a coming-soon city picks the open city', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
    LocationData? picked;
    await tester.pumpWidget(
      await testableWidgetAsync(
        overrides: [
          bootstrapControllerProvider.overrideWith(_CitiesBootstrap.new),
          locationSearchProvider.overrideWith(_OnePlace.new),
        ],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: LocationPickerModal(
                    onLocationSelected: (location) => picked = location,
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Station Road'));
    await tester.pumpAndSettle();
    expect(picked?.name, 'Open City');
  });
}
