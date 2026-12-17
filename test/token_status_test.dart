import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:square_mobile_payments_sdk/square_mobile_payments_sdk.dart';
import 'package:square_mobile_payments_sdk/src/auth/token_status.dart';
import 'package:square_mobile_payments_sdk/square_mobile_payments_sdk_platform_interface.dart';

class _Headers implements HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final String body;
  _Response(this.statusCode, this.body);
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(utf8.encode(body)).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  @override
  bool followRedirects = true;
  @override
  final _Headers headers = _Headers();
  final _Response response;
  _Request(this.response);
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements HttpClient {
  final _Request request;
  Uri? uri;
  bool closed = false;
  _Client(this.request);
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    uri = url;
    return request;
  }

  @override
  void close({bool force = false}) {
    closed = force;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingPlatform extends SquareMobilePaymentsSdkPlatform {
  @override
  Future<void> authorize(String accessToken, String locationId) async {
    throw AuthorizeError(
      'unexpected',
      'The server returned an unexpected response',
    );
  }

  @override
  Future<Environment> getEnvironment() async => Environment.sandbox;
}

void main() {
  test('generic error becomes invalidAccessToken after confirmation', () async {
    for (final code in ['unexpected', 'usageError']) {
      final result = await resolveAuthorizationError(
        AuthorizeError(code, 'native error'),
        () async => true,
      );
      expect(result.code, AuthorizationErrorCode.invalidAccessToken);
    }
  });

  test(
    'preserves generic errors when status is valid or unavailable',
    () async {
      final original = AuthorizeError('unexpected', 'server error');
      expect(
        await resolveAuthorizationError(original, () async => false),
        same(original),
      );
      expect(
        await resolveAuthorizationError(
          original,
          () async => throw StateError('offline'),
        ),
        same(original),
      );
    },
  );

  test('does not check tokens for known in-progress errors', () async {
    final original = AuthorizeError('alreadyInProgress', 'busy');
    var checked = false;
    final result = await resolveAuthorizationError(original, () async {
      checked = true;
      return true;
    });
    expect(result, same(original));
    expect(checked, isFalse);
  });

  test('recognizes only structured invalid or expired responses', () {
    final now = DateTime.utc(2026, 12, 18);
    expect(
      tokenStatusIndicatesInvalid(401, '{"type":"UNAUTHORIZED"}', now),
      isTrue,
    );
    expect(
      tokenStatusIndicatesInvalid(
        401,
        '{"errors":[{"category":"AUTHENTICATION_ERROR","code":"ACCESS_TOKEN_EXPIRED"}]}',
        now,
      ),
      isTrue,
    );
    expect(
      tokenStatusIndicatesInvalid(
        200,
        '{"expires_at":"2020-01-01T00:00:00Z"}',
        now,
      ),
      isTrue,
    );
    expect(
      tokenStatusIndicatesInvalid(
        200,
        '{"expires_at":"2030-01-01T00:00:00Z"}',
        now,
      ),
      isFalse,
    );
    expect(tokenStatusIndicatesInvalid(200, '{"expires_at":""}', now), isFalse);
    expect(
      tokenStatusIndicatesInvalid(401, '<html>unauthorized</html>', now),
      isFalse,
    );
    expect(
      tokenStatusIndicatesInvalid(403, '{"type":"UNAUTHORIZED"}', now),
      isFalse,
    );
    expect(
      tokenStatusIndicatesInvalid(500, '{"type":"UNAUTHORIZED"}', now),
      isFalse,
    );
  });

  test('uses the matching Square host and disables redirects', () async {
    for (final environment in Environment.values) {
      final request = _Request(_Response(401, '{"type":"UNAUTHORIZED"}'));
      final client = _Client(request);
      final invalid = await HttpOverrides.runZoned(
        () => isSquareTokenInvalid('test-token', environment),
        createHttpClient: (_) => client,
      );
      expect(invalid, isTrue);
      expect(
        client.uri!.host,
        environment == Environment.sandbox
            ? 'connect.squareupsandbox.com'
            : 'connect.squareup.com',
      );
      expect(client.uri!.path, '/oauth2/token/status');
      expect(request.followRedirects, isFalse);
      expect(request.headers.values['authorization'], 'Bearer test-token');
      expect(client.closed, isTrue);
    }
  });
  test(
    'authorize maps the reported unexpected error after a token check',
    () async {
      final original = SquareMobilePaymentsSdkPlatform.instance;
      SquareMobilePaymentsSdkPlatform.instance = _FailingPlatform();
      addTearDown(() => SquareMobilePaymentsSdkPlatform.instance = original);
      final client = _Client(
        _Request(_Response(401, '{"type":"UNAUTHORIZED"}')),
      );
      await HttpOverrides.runZoned(() async {
        await expectLater(
          SquareMobilePaymentsSdk().authManager.authorize(
            'expired-token',
            'location',
          ),
          throwsA(
            isA<AuthorizeError>().having(
              (error) => error.code,
              'code',
              AuthorizationErrorCode.invalidAccessToken,
            ),
          ),
        );
      }, createHttpClient: (_) => client);
    },
  );
}
