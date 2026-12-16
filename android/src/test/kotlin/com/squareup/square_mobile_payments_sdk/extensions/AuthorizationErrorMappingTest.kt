package com.squareup.square_mobile_payments_sdk.extensions

import com.squareup.sdk.mobilepayments.authorization.AuthorizeErrorCode
import kotlin.test.Test
import kotlin.test.assertEquals

class AuthorizationErrorMappingTest {
  @Test
  fun mapsKnownUsageReasons() {
    val cases = mapOf(
      "authorize_already_in_progress" to "alreadyInProgress",
      "authorize_device_already_authorized" to "alreadyAuthorized",
      "authorize_invalid_oauth_token" to "invalidAccessToken",
      "authorize_empty_token" to "emptyAccessToken",
      "authorize_bad_location" to "invalidLocationId",
      "authorize_device_time_does_not_match_server_time" to "deviceTimeDoesNotMatchServerTime",
    )
    for ((debugCode, expected) in cases) {
      assertEquals(expected, AuthorizeErrorCode.USAGE_ERROR.toAuthorizeErrorCodeName(debugCode))
    }
  }

  @Test
  fun unknownReasonsRemainUsageErrors() {
    assertEquals("usageError", AuthorizeErrorCode.USAGE_ERROR.toAuthorizeErrorCodeName("unknown"))
    assertEquals("usageError", AuthorizeErrorCode.USAGE_ERROR.toAuthorizeErrorCodeName())
  }

  @Test
  fun otherErrorsAreNotOverriddenByDebugCode() {
    assertEquals("noNetwork", AuthorizeErrorCode.NO_NETWORK.toAuthorizeErrorCodeName("authorize_invalid_oauth_token"))
    assertEquals("unsupportedCountry", AuthorizeErrorCode.UNSUPPORTED_COUNTRY.toAuthorizeErrorCodeName())
    assertEquals("obsoleteSdk", AuthorizeErrorCode.OBSOLETE_SDK.toAuthorizeErrorCodeName())
  }
}
