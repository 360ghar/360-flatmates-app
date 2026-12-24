import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A Supabase auth server inside the test, so the real auth repository and
/// controllers run. Call [start] in `setUp`.
class FakeSupabase {
  /// Every auth request as "METHOD path", for example "POST otp".
  final calls = <String>[];

  /// The answer to one request. Null means success.
  http.Response? Function(String call, Map<String, dynamic> body) respond =
      (_, _) => null;

  /// An auth server error in the shape Supabase sends.
  static http.Response error(int status, String code, [String text = '']) =>
      http.Response(jsonEncode({'error_code': code, 'msg': text}), status);

  Future<void> start() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      publishableKey: 'test-anon-key',
      debug: false,
      httpClient: MockClient(_answer),
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
    addTearDown(Supabase.instance.dispose);
  }

  Future<http.Response> _answer(http.Request request) async {
    final call = '${request.method} ${request.url.pathSegments.last}';
    calls.add(call);
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    return respond(call, body) ??
        http.Response(jsonEncode(_success(call)), 200);
  }

  static const _user = {
    'id': '00000000-0000-0000-0000-000000000001',
    'aud': 'authenticated',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'created_at': '2026-01-01T00:00:00Z',
  };

  static Map<String, dynamic> _success(String call) => switch (call) {
    'POST verify' || 'POST token' => {
      'access_token': _jwt,
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'refresh',
      'user': _user,
    },
    'PUT user' => _user,
    _ => {},
  };

  static String get _jwt {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    return '${part({'alg': 'none', 'typ': 'JWT'})}'
        '.${part({'sub': _user['id'], 'exp': 4102444800})}.${part('sig')}';
  }
}
