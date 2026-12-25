import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/domain/wire_enums.dart';
import 'package:flatmates_app/core/network/api_client.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';

import '../../helpers/test_helpers.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._handler);

  final Response Function(RequestOptions) _handler;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = _handler(options);
    return ResponseBody.fromString(
      jsonEncode(response.data),
      response.statusCode ?? 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

Response _ok(Object data) =>
    Response(data: data, statusCode: 200, requestOptions: RequestOptions());

Map<String, dynamic> _listingJson(int id) => {
  'id': id,
  'owner_id': 100 + id,
  'property_type': 'flatmate',
  'title': 'Listing $id',
  'city': 'Bangalore',
  'state': 'Karnataka',
  'locality': 'Koramangala',
  'latitude': 12.9352,
  'longitude': 77.6245,
  'monthly_rent': 20000.0,
  'main_image_url': 'https://example.com/photo$id.jpg',
  'image_urls': ['https://example.com/photo$id.jpg'],
  'bedrooms': 2,
  'bathrooms': 2,
  'area_sqft': 1000.0,
  'features': ['wifi'],
  'available_from': '2025-06-01T00:00:00Z',
  'status': 'live',
  'interest_count': 5,
  'view_count': 100,
  'like_count': 10,
  'is_available': true,
  'listing_preferences': {
    'sharing_type': 'private_room',
    'gender_preference': 'any',
  },
  'owner': {'id': 100 + id, 'full_name': 'Owner $id', 'mode': 'room_poster'},
  'created_at': '2025-05-01T10:00:00Z',
};

void main() {
  late ProviderContainer container;
  late _ScriptedAdapter adapter;

  setUp(() {
    Response<dynamic> handler(RequestOptions options) {
      if (options.path == '/properties') {
        return _ok({
          'items': [_listingJson(1), _listingJson(2)],
          'next_cursor': null,
          'has_more': false,
        });
      }
      return _ok({});
    }

    adapter = _ScriptedAdapter(handler);
    final apiClient = ApiClient(
      baseUrl: 'https://api.test.example.com',
      tokenProvider: FakeAuthTokenProvider(),
    );
    apiClient.dio.httpClientAdapter = adapter;

    container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(fakeAppConfig()),
        apiClientProvider.overrideWithValue(apiClient),
      ],
    );
  });

  tearDown(() => container.dispose());

  group('DiscoverRepository.fetchListings', () {
    test('sends move-in query and applies client fallback', () async {
      // Use a handler that records the query params for /properties.
      adapter = _ScriptedAdapter((options) {
        if (options.path == '/properties') {
          return _ok({
            'items': [_listingJson(1), _listingJson(2)],
            'next_cursor': null,
            'has_more': false,
          });
        }
        return _ok({});
      });
      final apiClient = ApiClient(
        baseUrl: 'https://api.test.example.com',
        tokenProvider: FakeAuthTokenProvider(),
      );
      apiClient.dio.httpClientAdapter = adapter;
      container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(fakeAppConfig()),
          apiClientProvider.overrideWithValue(apiClient),
        ],
      );

      final repo = container.read(discoverRepositoryProvider);
      const filters = DiscoverFilters(moveInTimeline: 'this_month');
      final page = await repo.fetchListingsPage(filters: filters);

      // Two listings returned by the server.
      expect(page.items.length, 2);

      // The request should include a move_in query param.
      final propertiesRequest = adapter.requests.firstWhere(
        (r) => r.path == '/properties',
      );
      expect(propertiesRequest.queryParameters['move_in'], 'this_month');
    });

    test('each deal-breaker hides the listings that break it', () async {
      // Per key: the preferences that break it, and those that do not.
      const cases = <String, (List<Map<String, Object?>>, List<Object?>)>{
        'food_veg_only': (
          [
            {'food_habits': 'non_vegetarian'},
            {'food_habits': 'non_veg'},
          ],
          [
            {'food_habits': 'vegetarian'},
          ],
        ),
        'food_vegan_only': (
          [
            {'food_habits': 'non_vegetarian'},
          ],
          [
            {'food_habits': 'vegan'},
          ],
        ),
        'no_smoking': (
          [
            {'smoking': 'occasionally'},
            {'smoking': 'regularly'},
            {'smoking_drinking': 'both_fine'},
          ],
          [
            {'smoking': 'never', 'smoking_drinking': 'both_fine'},
            {'drinking': 'regularly'},
          ],
        ),
        'no_drinking': (
          [
            {'drinking': 'occasionally'},
            {'drinking': 'regularly'},
            {'smoking_drinking': 'drink_occasionally'},
          ],
          [
            {'drinking': 'never'},
            {'smoking': 'regularly'},
          ],
        ),
        'no_overnight_guests': (
          [
            {'guests_policy': 'open_house'},
            {'guests_policy': 'comfortable'},
          ],
          [
            {'guests_policy': 'occasional_ok'},
          ],
        ),
        'no_pets': (
          [
            {'pets': 'have_pets'},
            {'has_pets': true},
          ],
          [
            {'pets': 'no'},
          ],
        ),
        'no_parties': (
          [
            {'parties_at_home': 'party_friendly'},
          ],
          [
            {'parties_at_home': 'never'},
          ],
        ),
        'min_tidy': (
          [
            {'cleanliness': 'minimal'},
          ],
          [
            {'cleanliness': 'tidy'},
          ],
        ),
        'gender_female_only': (
          [
            {'gender_preference': 'male'},
          ],
          [
            {'gender_preference': 'female'},
            {'gender_preference': 'any'},
          ],
        ),
        'gender_male_only': (
          [
            {'gender_preference': 'female'},
          ],
          [
            {'gender_preference': 'male'},
            {'gender_preference': 'any'},
          ],
        ),
        'a_later_catalog_key': ([], []),
      };
      var rows = const <Object?>[];
      adapter = _ScriptedAdapter(
        (_) => _ok({'items': rows, 'next_cursor': null, 'has_more': false}),
      );
      container.read(apiClientProvider).dio.httpClientAdapter = adapter;
      for (final MapEntry(:key, value: (breaking, fine)) in cases.entries) {
        rows = [
          for (final (i, prefs) in [...breaking, ...fine, null].indexed)
            {
              ..._listingJson(i + 1),
              'gender_preference': (prefs as Map?)?['gender_preference'],
              'listing_preferences': prefs,
            },
        ];
        final page = await container
            .read(discoverRepositoryProvider)
            .fetchListingsPage(
              currentUser: FlatmatesProfileModel(
                id: 99,
                mode: 'co_hunter',
                profileStatus: FlatmatesProfileStatus.active,
                onboardingCompleted: true,
                preferences: {
                  'non_negotiables': [key],
                },
              ),
            );
        expect(page.items.map((l) => l.id), [
          for (var i = breaking.length; i < rows.length; i++) i + 1,
        ], reason: key);
      }
    });
  });

  group('DiscoverRepository.voteSocietyTag', () {
    test('posts backend vote-count payload', () async {
      var capturedPath = '';
      var capturedData = <String, dynamic>{};

      adapter = _ScriptedAdapter((options) {
        if (options.path == '/flatmates/listings/42/society-tags/votes') {
          capturedPath = options.path;
          if (options.data is Map) {
            capturedData = Map<String, dynamic>.from(options.data as Map);
          }
          return _ok({
            'property_id': 42,
            'tag': 'safe',
            'current_vote': 'up',
            'upvotes': 2,
            'downvotes': 0,
            'disputed': false,
          });
        }
        return _ok({});
      });
      final apiClient = ApiClient(
        baseUrl: 'https://api.test.example.com',
        tokenProvider: FakeAuthTokenProvider(),
      );
      apiClient.dio.httpClientAdapter = adapter;
      container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(fakeAppConfig()),
          apiClientProvider.overrideWithValue(apiClient),
        ],
      );

      final repo = container.read(discoverRepositoryProvider);
      final result = await repo.voteSocietyTag(
        listingId: 42,
        tag: 'safe',
        vote: 'up',
      );
      expect(result?.upvotes, 2);
      expect(result?.currentVote, 'up');

      expect(capturedPath, '/flatmates/listings/42/society-tags/votes');
      expect(capturedData['tag'], 'safe');
      expect(capturedData['vote'], 'up');
    });
  });
}
