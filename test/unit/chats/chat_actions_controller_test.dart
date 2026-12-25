import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/network/api_client.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/core/storage/app_preferences.dart';
import 'package:flatmates_app/features/chats/application/chat_actions_controller.dart';
import 'package:flatmates_app/features/chats/application/chat_list_controllers.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_helpers.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.handler);
  final Response<dynamic> Function(RequestOptions) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final response = handler(options);
    return ResponseBody.fromString(
      jsonEncode(response.data),
      response.statusCode ?? 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

ProviderContainer _containerWithAdapter(
  Response<dynamic> Function(RequestOptions) handler, {
  AppPreferences? prefs,
}) {
  final container = ProviderContainer(
    overrides: [
      if (prefs != null) appPreferencesProvider.overrideWithValue(prefs),
      appConfigProvider.overrideWithValue(fakeAppConfig()),
      authTokenProviderProvider.overrideWithValue(FakeAuthTokenProvider()),
      apiClientProvider.overrideWithValue(
        ApiClient(
          baseUrl: 'https://api.test.example.com',
          tokenProvider: FakeAuthTokenProvider(),
        )..dio.httpClientAdapter = _ScriptedAdapter(handler),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('submitQnA counts the save, not a reload that follows it', () async {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
    final prefs = await testAppPreferences;
    final container = _containerWithAdapter(
      (options) => Response<dynamic>(
        data: const <String, dynamic>{},
        statusCode: options.method == 'POST' ? 200 : 500,
        requestOptions: options,
      ),
      prefs: prefs,
    );
    // A chat thread on screen reads the conversation.
    container.listen(conversationProvider(9), (_, _) {});

    final saved = await container.read(chatActionsControllerProvider).submitQnA(
      9,
      {'q1': 'Early riser'},
    );

    expect(saved, isTrue);
    expect(prefs.getBool(PrefKeys.qnaNudgeDismissed(9)), isTrue);
  });

  group('ChatActionsController', () {
    test('blockUser refreshes the conversation list', () async {
      final blockPaths = <String>[];
      final conversationFetchCount = {'count': 0};
      final container = _containerWithAdapter((options) {
        if (options.path == '/flatmates/blocks' && options.method == 'POST') {
          blockPaths.add(options.path);
          return Response<dynamic>(
            data: {},
            statusCode: 200,
            requestOptions: options,
          );
        }
        // Any list endpoint returns an empty page so the refresh loads
        // without error.
        if (options.path == '/flatmates/conversations' ||
            options.path == '/flatmates/likes' ||
            options.path == '/flatmates/outgoing-likes') {
          if (options.path == '/flatmates/conversations') {
            conversationFetchCount['count'] =
                (conversationFetchCount['count'] ?? 0) + 1;
          }
          return Response<dynamic>(
            data: {'items': [], 'next_cursor': null, 'has_more': false},
            statusCode: 200,
            requestOptions: options,
          );
        }
        return Response<dynamic>(
          data: {},
          statusCode: 200,
          requestOptions: options,
        );
      });

      // The list the user returns to is loaded.
      container.read(conversationsListControllerProvider);
      await pumpEventQueue();
      final controller = container.read(chatActionsControllerProvider);
      await controller.blockUser(5);

      expect(blockPaths, contains('/flatmates/blocks'));
      // The loaded conversation list was fetched again.
      final conversationsState = container.read(
        conversationsListControllerProvider,
      );
      expect(conversationsState.hasValue, isTrue);
      expect(conversationFetchCount['count'], 2);
    });

    test('unmatchConversation refreshes the conversation list', () async {
      final unmatchData = <Map<String, dynamic>>[];
      final blockPosts = <String>[];
      final conversationFetchCount = {'count': 0};
      final container = _containerWithAdapter((options) {
        if (options.path == '/flatmates/blocks') blockPosts.add(options.path);
        if (options.path == '/flatmates/unmatch' && options.method == 'POST') {
          unmatchData.add(
            options.data is Map
                ? Map<String, dynamic>.from(options.data as Map)
                : <String, dynamic>{},
          );
          return Response<dynamic>(
            data: {},
            statusCode: 200,
            requestOptions: options,
          );
        }
        if (options.path == '/flatmates/conversations' ||
            options.path == '/flatmates/likes' ||
            options.path == '/flatmates/outgoing-likes') {
          if (options.path == '/flatmates/conversations') {
            conversationFetchCount['count'] =
                (conversationFetchCount['count'] ?? 0) + 1;
          }
          return Response<dynamic>(
            data: {'items': [], 'next_cursor': null, 'has_more': false},
            statusCode: 200,
            requestOptions: options,
          );
        }
        return Response<dynamic>(
          data: {},
          statusCode: 200,
          requestOptions: options,
        );
      });

      // The list the user returns to is loaded.
      container.read(conversationsListControllerProvider);
      await pumpEventQueue();
      final controller = container.read(chatActionsControllerProvider);
      await controller.unmatchConversation(10, 5);

      // POST /flatmates/unmatch with the peer id: no block is created and
      // the removed unmatch_only key is not sent.
      expect(unmatchData, [
        {'peer_user_id': 5},
      ]);
      expect(blockPosts, isEmpty);
      final conversationsState = container.read(
        conversationsListControllerProvider,
      );
      expect(conversationsState.hasValue, isTrue);
      expect(conversationFetchCount['count'], 2);
    });

    test(
      'a blocked peer leaves every list even when the reload fails',
      () async {
        var failLists = false;
        final container = _containerWithAdapter((options) {
          final isList = const {
            '/flatmates/conversations',
            '/flatmates/likes',
            '/flatmates/outgoing-likes',
          }.contains(options.path);
          return Response<dynamic>(
            data: isList && !failLists
                ? {
                    'items': [
                      for (final peer in [5, 6])
                        {
                          'id': peer * 10,
                          'target_type': 'user',
                          'created_at': '2026-01-01T00:00:00Z',
                          'peer': {'id': peer, 'full_name': 'Peer $peer'},
                        },
                    ],
                    'next_cursor': null,
                    'has_more': false,
                  }
                : <String, dynamic>{},
            statusCode: isList && failLists ? 500 : 200,
            requestOptions: options,
          );
        });
        container.read(conversationsListControllerProvider);
        container.read(incomingLikesListControllerProvider);
        container.read(outgoingLikesListControllerProvider);
        await pumpEventQueue();

        List<List<int?>?> peers() => [
          container
              .read(conversationsListControllerProvider)
              .valueOrNull
              ?.items
              .map((c) => c.peer.id)
              .toList(),
          container
              .read(incomingLikesListControllerProvider)
              .valueOrNull
              ?.items
              .map((l) => l.peer.id)
              .toList(),
          container
              .read(outgoingLikesListControllerProvider)
              .valueOrNull
              ?.items
              .map((l) => l.peer?.id)
              .toList(),
        ];
        expect(peers(), everyElement([5, 6]));

        failLists = true;
        await container.read(chatActionsControllerProvider).blockUser(5);

        expect(peers(), everyElement([6]));
      },
    );
  });
}
