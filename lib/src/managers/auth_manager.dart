import 'dart:async';

import 'package:square_mobile_payments_sdk/square_mobile_payments_sdk_platform_interface.dart';
import 'package:square_mobile_payments_sdk/src/models/models.dart';
import 'package:square_mobile_payments_sdk/src/errors/errors.dart';
import 'package:square_mobile_payments_sdk/src/auth/token_status.dart';

enum _AuthOperation { authorizing, deauthorizing }

class AuthManager {
  AuthManager._privateConstructor();
  static final AuthManager _instance = AuthManager._privateConstructor();
  factory AuthManager() => _instance;

  Future<AuthorizationState> getAuthorizationState() async {
    return SquareMobilePaymentsSdkPlatform.instance.getAuthorizationState();
  }

  CallbackReference setAuthorizationStateChangedCallback(
    FutureOr<void> Function(AuthorizationState state) callback,
  ) {
    return SquareMobilePaymentsSdkPlatform.instance
        .setAuthorizationStateChangedCallback(callback);
  }

  Future<Location?> getAuthorizedLocation() async {
    return SquareMobilePaymentsSdkPlatform.instance.getAuthorizedLocation();
  }

  _AuthOperation? _operation;

  Future<void> _run(
    _AuthOperation operation,
    Future<void> Function() action,
  ) async {
    final active = _operation;
    if (active != null) {
      throw AuthorizeError(
        active == _AuthOperation.authorizing
            ? 'alreadyInProgress'
            : 'deauthorizationInProgress',
        'Wait for the current authorization operation to complete.',
      );
    }
    _operation = operation;
    try {
      await action();
    } finally {
      _operation = null;
    }
  }

  Future<void> authorize(String accessToken, String locationId) {
    return _run(
      _AuthOperation.authorizing,
      () => _authorize(accessToken, locationId),
    );
  }

  Future<void> _authorize(String accessToken, String locationId) async {
    final platform = SquareMobilePaymentsSdkPlatform.instance;
    try {
      await platform.authorize(accessToken, locationId);
    } on AuthorizeError catch (error) {
      final resolved = await resolveAuthorizationError(error, () async {
        final environment = await platform.getEnvironment();
        return isSquareTokenInvalid(accessToken, environment);
      });
      if (identical(resolved, error)) rethrow;
      throw resolved;
    }
  }

  Future<void> deauthorize() {
    return _run(
      _AuthOperation.deauthorizing,
      () => SquareMobilePaymentsSdkPlatform.instance.deauthorize(),
    );
  }

  /// Replaces the current authorization with the supplied credentials.
  ///
  /// Deauthorizes first, then authorizes the new token and location. If the
  /// second step fails, the previous authorization is not restored. Check for
  /// queued offline payments before deauthorizing, as they may be removed.
  Future<void> replaceAuthorization(String accessToken, String locationId) {
    return _run(_AuthOperation.deauthorizing, () async {
      if (accessToken.isEmpty) {
        throw AuthorizeError(
          'emptyAccessToken',
          'Access token must not be empty.',
        );
      }
      if (locationId.isEmpty) {
        throw AuthorizeError(
          'missingParameters',
          'Location ID must not be empty.',
        );
      }
      final platform = SquareMobilePaymentsSdkPlatform.instance;
      await platform.deauthorize();
      _operation = _AuthOperation.authorizing;
      await _authorize(accessToken, locationId);
    });
  }
}
