import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:square_mobile_payments_sdk/square_mobile_payments_sdk.dart';
import 'package:square_mobile_payments_sdk/square_mobile_payments_sdk_platform_interface.dart';

class _FakeAuthPlatform extends SquareMobilePaymentsSdkPlatform {
  final calls = <String>[];
  Completer<void>? authorizeGate;
  Completer<void>? deauthorizeGate;
  Object? authorizeFailure;
  Object? deauthorizeFailure;

  @override
  Future<void> authorize(String accessToken, String locationId) async {
    calls.add('authorize:$locationId');
    await authorizeGate?.future;
    final failure = authorizeFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<void> deauthorize() async {
    calls.add('deauthorize');
    await deauthorizeGate?.future;
    final failure = deauthorizeFailure;
    if (failure != null) throw failure;
  }
}

Matcher authError(AuthorizationErrorCode code) =>
    isA<AuthorizeError>().having((error) => error.code, 'code', code);

void main() {
  late SquareMobilePaymentsSdkPlatform original;
  late _FakeAuthPlatform platform;
  final manager = SquareMobilePaymentsSdk().authManager;

  setUp(() {
    original = SquareMobilePaymentsSdkPlatform.instance;
    platform = _FakeAuthPlatform();
    SquareMobilePaymentsSdkPlatform.instance = platform;
  });

  tearDown(() => SquareMobilePaymentsSdkPlatform.instance = original);

  test(
    'overlapping authorization reports in progress and releases lock',
    () async {
      platform.authorizeGate = Completer<void>();
      final first = manager.authorize('token', 'location');
      await expectLater(
        manager.authorize('other', 'location'),
        throwsA(authError(AuthorizationErrorCode.alreadyInProgress)),
      );
      await expectLater(
        manager.deauthorize(),
        throwsA(authError(AuthorizationErrorCode.alreadyInProgress)),
      );
      platform.authorizeGate!.complete();
      await first;
      expect(platform.calls, ['authorize:location']);
      await manager.deauthorize();
    },
  );

  test(
    'replacement waits for deauthorization and excludes competing calls',
    () async {
      platform.deauthorizeGate = Completer<void>();
      platform.authorizeGate = Completer<void>();
      final replacement = manager.replaceAuthorization('new', 'location');
      expect(platform.calls, ['deauthorize']);
      await expectLater(
        manager.authorize('other', 'location'),
        throwsA(authError(AuthorizationErrorCode.deauthorizationInProgress)),
      );
      platform.deauthorizeGate!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(platform.calls, ['deauthorize', 'authorize:location']);
      await expectLater(
        manager.deauthorize(),
        throwsA(authError(AuthorizationErrorCode.alreadyInProgress)),
      );
      platform.authorizeGate!.complete();
      await replacement;
    },
  );

  test('failed replacement releases lock and propagates token error', () async {
    platform.authorizeFailure = AuthorizeError(
      'invalidAccessToken',
      'Invalid token',
    );
    await expectLater(
      manager.replaceAuthorization('bad', 'location'),
      throwsA(authError(AuthorizationErrorCode.invalidAccessToken)),
    );
    platform.authorizeFailure = null;
    await manager.authorize('good', 'location');
    expect(platform.calls, [
      'deauthorize',
      'authorize:location',
      'authorize:location',
    ]);
  });
  test(
    'empty replacement credentials leave the current session intact',
    () async {
      await expectLater(
        manager.replaceAuthorization('', 'location'),
        throwsA(authError(AuthorizationErrorCode.emptyAccessToken)),
      );
      await expectLater(
        manager.replaceAuthorization('token', ''),
        throwsA(authError(AuthorizationErrorCode.missingParameters)),
      );
      expect(platform.calls, isEmpty);
    },
  );

  test(
    'deauthorization failure does not start replacement authorization',
    () async {
      platform.deauthorizeFailure = StateError('deauthorization failed');
      await expectLater(
        manager.replaceAuthorization('token', 'location'),
        throwsStateError,
      );
      expect(platform.calls, ['deauthorize']);
      platform.deauthorizeFailure = null;
      await manager.authorize('token', 'location');
      expect(platform.calls, ['deauthorize', 'authorize:location']);
    },
  );
}
