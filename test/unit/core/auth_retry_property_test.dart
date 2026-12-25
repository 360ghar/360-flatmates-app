import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flatmates_app/core/network/auth_token_provider.dart';
import 'package:flatmates_app/core/network/interceptors/auth_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/random_check.dart';

enum _Refresh { works, noSession, sameToken, offline, crashes }

/// Hands out [token] and refreshes it the way [next] says.
class _Tokens implements AuthTokenProvider {
  _Tokens(this.random);

  final Random random;
  _Refresh Function() next = () => _Refresh.works;
  var token = 'token 0';
  var _issued = 0;

  void revoke() => valid = 'token ${++_issued}';
  late String valid = token;

  Future<void> _wait() async {
    for (var turn = random.nextInt(4); turn > 0; turn--) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  Future<String?> getAccessToken({String? rejectedToken}) async {
    if (rejectedToken == null || rejectedToken != token) return token;
    final outcome = next();
    await _wait();
    return switch (outcome) {
      _Refresh.works => token = valid,
      _Refresh.noSession => null,
      _Refresh.sameToken => rejectedToken,
      _Refresh.offline => throw TransientAuthRefreshException('offline'),
      _Refresh.crashes => throw StateError('storage'),
    };
  }

  @override
  Future<void> clearSession() async {
    if (random.nextBool()) throw StateError('keychain');
  }
}

/// Answers 401 to every token but the valid one, and 500 now and then while it
/// is [shaky].
class _Server implements HttpClientAdapter {
  _Server(this.tokens);

  final _Tokens tokens;
  bool shaky = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await requestStream?.drain<void>();
    await tokens._wait();
    final known = options.headers['Authorization'] == 'Bearer ${tokens.valid}';
    final broken = shaky && tokens.random.nextInt(3) == 0;
    return ResponseBody.fromString('{}', broken ? 500 : (known ? 200 : 401));
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('every request is answered, whatever the token refresh does', () async {
    await checkRandom(40, (random) async {
      final tokens = _Tokens(random);
      final server = _Server(tokens);
      final dio = Dio()..httpClientAdapter = server;
      dio.interceptors.add(AuthInterceptor(tokenProvider: tokens, dio: dio));

      Future<int?> send() async {
        final body = switch (random.nextInt(3)) {
          0 => null,
          1 => {'a': 1},
          _ => FormData.fromMap({
            'file': MultipartFile.fromBytes([1, 2, 3], filename: 'a.jpg'),
          }),
        };
        try {
          final request = body == null
              ? dio.get<Object?>('https://x.test/a')
              : dio.post<Object?>('https://x.test/a', data: body);
          return (await request.timeout(const Duration(seconds: 5))).statusCode;
        } on DioException {
          return null; // an answer too: the page shows an error
        }
      }

      for (var round = 0; round < 3; round++) {
        tokens.revoke();
        tokens.next = () => random.pick(_Refresh.values);
        server.shaky = true;
        await Future.wait([
          for (var i = random.nextInt(6); i >= 0; i--) send(),
        ]);

        // Once a refresh works, so does every request.
        tokens.next = () => _Refresh.works;
        server.shaky = false;
        expect(
          await Future.wait([
            for (var i = random.nextInt(6); i >= 0; i--) send(),
          ]),
          everyElement(200),
        );
      }
    });
  });
}
