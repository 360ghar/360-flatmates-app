import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flatmates_app/core/network/api_client.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/swipe/swipe_deck_page.dart';
import 'package:flatmates_app/features/swipe/presentation/widgets/swipe_card_components.dart';
import 'package:flatmates_app/features/swipe/presentation/widgets/swipe_deck_header.dart';
import 'package:flatmates_app/features/swipe/presentation/widgets/swipe_profile_card.dart';

import '../../helpers/test_helpers.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._handler);

  final Response Function(RequestOptions) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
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

Map<String, dynamic> _profileJson(int id) => {
  'id': id,
  'full_name': 'User $id',
  'profile_image_url': null,
  'image_urls': <dynamic>[],
  'mode': 'co_hunter',
  'city': 'Bangalore',
  'locality': 'Koramangala',
  'bio': 'Looking for a flatmate',
  'budget_min': 10000.0,
  'budget_max': 25000.0,
  'move_in_timeline': 'flexible',
  'gender': 'male',
  'gender_preference': 'any',
  'non_negotiables': <dynamic>[],
  'has_pets': false,
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SwipeDeckPage', () {
    testWidgets('renders swipe card and filter tune when data is available', (
      tester,
    ) async {
      final apiClient = ApiClient(
        baseUrl: 'https://api.test.example.com',
        tokenProvider: FakeAuthTokenProvider(),
      );
      apiClient.dio.httpClientAdapter = _ScriptedAdapter((options) {
        if (options.path == '/flatmates/profiles') {
          return _ok({
            'items': [_profileJson(1), _profileJson(2)],
            'next_cursor': null,
            'has_more': false,
          });
        }
        return _ok({});
      });

      final widget = await testableWidgetAsync(
        child: const SwipeDeckPage(),
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
      );

      await tester.pumpWidget(widget);
      // Use pump() instead of pumpAndSettle() because the page may have
      // continuous animations that never settle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // The swipe card (SwipeCardStack keyed 'swipe_card') should be present.
      expect(find.byKey(const Key('swipe_card')), findsOneWidget);

      // The filter tune button should be present.
      expect(find.byKey(const Key('swipe_filter_tune')), findsOneWidget);
    });

    testWidgets('Skip, Undo and Like stay under the card while it scrolls', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final apiClient = ApiClient(
        baseUrl: 'https://api.test.example.com',
        tokenProvider: FakeAuthTokenProvider(),
      );
      apiClient.dio.httpClientAdapter = _ScriptedAdapter((options) {
        if (options.path == '/flatmates/profiles') {
          return _ok({
            'items': [_profileJson(1), _profileJson(2)],
            'next_cursor': null,
            'has_more': false,
          });
        }
        return _ok({});
      });
      await tester.pumpWidget(
        await testableWidgetAsync(
          child: const SwipeDeckPage(),
          overrides: [apiClientProvider.overrideWithValue(apiClient)],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      final card = find.byKey(const Key('swipe_card')).first;
      const buttons = ['skip', 'undo', 'like'];
      List<Rect> places() => [
        for (final name in buttons)
          tester.getRect(find.byKey(Key('swipe_action_$name')).hitTestable()),
      ];
      final before = places();
      for (final rect in before) {
        expect(rect.top, greaterThanOrEqualTo(tester.getRect(card).bottom));
        expect(rect.bottom, lessThanOrEqualTo(844));
      }

      await tester.drag(card, const Offset(0, -400));
      await tester.pump();
      expect(places(), before);
      for (final name in buttons) {
        expect(
          find.bySemanticsIdentifier('swipe_action_$name'),
          findsOneWidget,
        );
      }
    });

    testWidgets('dragging a card moves it and does not build it again', (
      tester,
    ) async {
      final apiClient = ApiClient(
        baseUrl: 'https://api.test.example.com',
        tokenProvider: FakeAuthTokenProvider(),
      );
      apiClient.dio.httpClientAdapter = _ScriptedAdapter((options) {
        if (options.path == '/flatmates/profiles') {
          return _ok({
            'items': [_profileJson(1), _profileJson(2), _profileJson(3)],
            'next_cursor': null,
            'has_more': false,
          });
        }
        return _ok({});
      });
      await tester.pumpWidget(
        await testableWidgetAsync(
          child: const SwipeDeckPage(),
          overrides: [apiClientProvider.overrideWithValue(apiClient)],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // The top card is painted last.
      final name = find.byType(HeroInfoOverlay).last;
      final finger = await tester.startGesture(tester.getCenter(name));
      await finger.moveBy(const Offset(30, 0));
      await finger.moveBy(const Offset(10, 0));
      await tester.pump();
      final left = tester.getTopLeft(name).dx;

      var cards = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is SwipeProfileCard) cards++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await finger.moveBy(const Offset(20, 0));
      await tester.pump();
      debugOnRebuildDirtyWidget = null;

      expect(tester.getTopLeft(name).dx, greaterThan(left + 10));
      expect(cards, 0);
      await finger.up();
      await tester.pumpAndSettle();
    });

    for (final size in const [Size(320, 480), Size(360, 560)]) {
      testWidgets('the first view shows the photo and its facts whole at '
          '${size.width.round()}x${size.height.round()}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final apiClient = ApiClient(
          baseUrl: 'https://api.test.example.com',
          tokenProvider: FakeAuthTokenProvider(),
        );
        apiClient.dio.httpClientAdapter = _ScriptedAdapter((options) {
          if (options.path == '/flatmates/profiles') {
            return _ok({
              'items': [_profileJson(1), _profileJson(2)],
              'next_cursor': null,
              'has_more': false,
            });
          }
          return _ok({});
        });
        await tester.pumpWidget(
          await testableWidgetAsync(
            child: const SwipeDeckPage(),
            overrides: [apiClientProvider.overrideWithValue(apiClient)],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));

        final card = tester.getRect(find.byKey(const Key('swipe_card')).first);
        final facts = tester.getRect(find.byType(HeroInfoOverlay).first);
        expect(facts.top, greaterThanOrEqualTo(card.top));
        expect(facts.bottom, lessThanOrEqualTo(card.bottom));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('renders empty state when no profiles are available', (
      tester,
    ) async {
      final apiClient = ApiClient(
        baseUrl: 'https://api.test.example.com',
        tokenProvider: FakeAuthTokenProvider(),
      );
      apiClient.dio.httpClientAdapter = _ScriptedAdapter((options) {
        if (options.path == '/flatmates/profiles') {
          return _ok({
            'items': <dynamic>[],
            'next_cursor': null,
            'has_more': false,
          });
        }
        return _ok({});
      });

      final widget = await testableWidgetAsync(
        child: const SwipeDeckPage(),
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
      );

      await tester.pumpWidget(widget);
      // Use pump() instead of pumpAndSettle() because the page may have
      // continuous animations that never settle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // No swipe card should be rendered.
      expect(find.byKey(const Key('swipe_card')), findsNothing);

      // The filter tune header should still be present (it's always shown).
      expect(find.byType(SwipeDeckHeader), findsOneWidget);
    });
  });
}
