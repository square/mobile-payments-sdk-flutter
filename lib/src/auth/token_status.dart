import 'dart:convert';
import 'dart:io';

import 'package:square_mobile_payments_sdk/src/errors/errors.dart';
import 'package:square_mobile_payments_sdk/src/models/models.dart';

// Only a confirmed invalid token changes a generic native error. In particular,
// network failures, server errors and unrecognized responses remain generic.
Future<AuthorizeError> resolveAuthorizationError(
  AuthorizeError error,
  Future<bool> Function() isTokenInvalid,
) async {
  if (error.code != AuthorizationErrorCode.unexpected &&
      error.code != AuthorizationErrorCode.usageError) {
    return error;
  }
  try {
    if (await isTokenInvalid()) {
      return AuthorizeError(
        'invalidAccessToken',
        'The access token is expired or invalid for the current Square environment.',
        error.details,
      );
    }
  } catch (_) {
    // A failed status check must not replace the original authorization error.
  }
  return error;
}

/// Checks the token against the Square environment used by the native SDK.
Future<bool> isSquareTokenInvalid(String token, Environment environment) async {
  if (token.isEmpty) return false;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  final host = environment == Environment.sandbox
      ? 'connect.squareupsandbox.com'
      : 'connect.squareup.com';

  Future<bool> check() async {
    final request = await client.postUrl(
      Uri.https(host, '/oauth2/token/status'),
    );
    // Never forward the bearer token to a redirect target.
    request.followRedirects = false;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    request.headers.set('Square-Version', '2026-12-16');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.unauthorized) {
      return false;
    }
    final body = await response.transform(utf8.decoder).join();
    return tokenStatusIndicatesInvalid(
      response.statusCode,
      body,
      DateTime.now().toUtc(),
    );
  }

  try {
    return await check().timeout(const Duration(seconds: 4));
  } finally {
    client.close(force: true);
  }
}

/// Recognizes Square's structured token-status responses.
bool tokenStatusIndicatesInvalid(int status, String body, DateTime now) {
  try {
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic>) return false;
    if (status == HttpStatus.unauthorized) {
      if (data['type'] == 'UNAUTHORIZED') return true;
      final errors = data['errors'];
      if (errors is! List) return false;
      return errors.any(
        (error) =>
            error is Map &&
            error['category'] == 'AUTHENTICATION_ERROR' &&
            const {
              'UNAUTHORIZED',
              'ACCESS_TOKEN_EXPIRED',
              'ACCESS_TOKEN_REVOKED',
            }.contains(error['code']),
      );
    }
    if (status == HttpStatus.ok) {
      final expiresAt = data['expires_at'];
      if (expiresAt is! String || expiresAt.isEmpty) return false;
      final expiry = DateTime.tryParse(expiresAt);
      return expiry != null && !expiry.isAfter(now);
    }
  } on FormatException {
    return false;
  }
  return false;
}
