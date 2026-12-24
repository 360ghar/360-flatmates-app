import 'package:flatmates_app/features/discover/application/discover_feed_controller.dart';
import 'package:flatmates_app/features/discover/data/property_listing_dto.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flatmates_app/features/discover/domain/listing_lifestyle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('split lifestyle fields override only their own legacy value', () {
    const legacy = <String?, (String?, String?)>{
      'both_fine': ('regularly', 'occasionally'),
      'smoke_outside': ('regularly', null),
      'drink_occasionally': (null, 'occasionally'),
      'neither': (null, null),
      null: (null, null),
    };
    const values = [null, '', '  ', false, 1, ' never ', 'future'];
    expect(lifestyleSmoking(null), isNull);
    expect(lifestyleDrinking(null), isNull);
    for (final entry in legacy.entries) {
      for (final smoke in values) {
        for (final drink in values) {
          final data = <String, dynamic>{
            'smoking_drinking': entry.key,
            'smoking': smoke,
            'drinking': drink,
          };
          const overrides = <Object?, String>{
            ' never ': 'never',
            'future': 'future',
          };
          expect(lifestyleSmoking(data), overrides[smoke] ?? entry.value.$1);
          expect(lifestyleDrinking(data), overrides[drink] ?? entry.value.$2);
        }
      }
    }
  });

  test(
    'pet vibe and explicit pet filter agree for legacy and split preferences',
    () {
      for (final value in [
        true,
        false,
        'pet_friendly',
        'have_pets',
        'no',
        null,
      ]) {
        final item = PropertyListingDto.fromJson({
          'owner_id': 2,
          'listing_preferences': {'pets': value},
        });
        for (final filter in [
          const DiscoverFilters(vibe: 'pet'),
          const DiscoverFilters(pets: 'yes'),
        ]) {
          final results = applyDiscoverListingFilters(
            items: [item],
            filters: filter,
            currentUserId: 1,
          );
          expect(
            results.isNotEmpty,
            value == true || value == 'pet_friendly' || value == 'have_pets',
          );
        }
      }
    },
  );
}
