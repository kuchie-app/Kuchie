import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:graphql/client.dart';
import 'package:http/http.dart' as http;

import 'gateway_status.dart';

bool isPermissionDenied(Object error) {
  bool forbidden(String message) {
    final firstLine = message.split('\n').first.trim();
    return firstLine.replaceFirst(
          RegExp(r'^Exception while fetching data \([^)]*\)\s*:\s*'),
          '',
        ) ==
        'Forbidden';
  }

  if (error is OperationException) {
    return error.graphqlErrors.any((entry) => forbidden(entry.message));
  }
  final message = error.toString().trim();
  return message.isNotEmpty && message.split(', ').every(forbidden);
}

bool isAuthenticationRequired(Object error) => isSignInSessionEnded(error);

bool isSignInSessionEnded(Object error) {
  if (error is OperationException) {
    return error.graphqlErrors.any((entry) {
          final status = (entry.extensions?['http'] as Map?)?['status'];
          if (status != null) return status == 401;
          final message = entry.message
              .split('\n')
              .first
              .replaceFirst(
                RegExp(r'^Exception while fetching data \([^)]*\)\s*:\s*'),
                '',
              )
              .trim();
          return message == 'Unauthorized' || message == 'Visitor';
        }) ||
        (error.linkException != null &&
            isSignInSessionEnded(error.linkException!));
  }
  if (error is HttpLinkServerException) {
    return error.response.statusCode == 401;
  }
  if (error is LinkException && error.originalException != null) {
    return isSignInSessionEnded(error.originalException!);
  }
  if (error is ServerNotJsonException) {
    // Stable v2.4.2366 Jwt.kt:95–96 throws this plain-text HTTP 400.
    return error.statusCode == 401 ||
        (error.statusCode == 400 &&
            error.snippet.startsWith('Token intended for different audience'));
  }
  return false;
}

/// A Basic-auth server answers anonymous GraphQL with a readable 404 "Not Found".
bool isBasicGatedNotFound(Object error) {
  if (error is OperationException) {
    final link = error.linkException;
    return link != null && isBasicGatedNotFound(link);
  }
  if (error is ResponseFormatException) {
    final original = error.originalException;
    return original != null && isBasicGatedNotFound(original);
  }
  return error is ServerNotJsonException &&
      error.statusCode == 404 &&
      error.snippet.trim() == 'Not Found';
}

/// Non-JSON response retaining the HTTP status for user-facing errors.
class ServerNotJsonException implements Exception {
  const ServerNotJsonException(this.statusCode, this.snippet);
  final int statusCode;
  final String snippet;
  @override
  String toString() => 'Server returned a non-JSON response (HTTP $statusCode)';
}

/// Bodies at least this big are decoded off the UI isolate. A large library
/// or chapter list takes tens of milliseconds to parse on a phone, which
/// would drop frames while a screen opens.
const kOffMainDecodeBytes = 32 * 1024;

/// Decodes a GraphQL response; a big one in a background isolate, whose
/// result comes back without a copy.
FutureOr<Map<String, dynamic>?> kuchieHttpResponseDecoder(
  http.Response response,
) {
  final bytes = response.bodyBytes;
  final status = response.statusCode;
  if (bytes.length < kOffMainDecodeBytes) {
    return decodeGraphQLBody(bytes, status);
  }
  return Isolate.run(() => decodeGraphQLBody(bytes, status));
}

Map<String, dynamic> decodeGraphQLBody(List<int> bytes, int statusCode) {
  final body = utf8.decode(bytes, allowMalformed: true);
  try {
    final decoded = json.decode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    throw const FormatException('not a JSON object');
  } on FormatException {
    final oneLine = body.trim().replaceAll(RegExp(r'\s+'), ' ');
    throw ServerNotJsonException(
      statusCode,
      oneLine.length > 200 ? '${oneLine.substring(0, 200)}…' : oneLine,
    );
  }
}

/// Unreachable origin only: includes proxy gateway errors, excludes server parse/auth/500 errors.
bool isConnectionError(Object error) {
  if (error is OperationException) {
    final link = error.linkException;
    if (link is HttpLinkServerException &&
        isGatewayStatus(link.response.statusCode)) {
      // A gateway error still means unreachable origin when its body is valid JSON.
      return true;
    }
    if (link is ServerException && link.parsedResponse == null) {
      return _isSocketLike(link.originalException);
    }
    // Decoder errors arrive inside the parser exception, not ServerException.
    if (link is ResponseFormatException) {
      return _isSocketLike(link.originalException);
    }
    return false;
  }
  return _isSocketLike(error);
}

bool _isSocketLike(Object? e) =>
    e is SocketException ||
    e is TimeoutException ||
    e is HandshakeException ||
    e is http.ClientException ||
    (e is ServerNotJsonException && isGatewayStatus(e.statusCode)) ||
    (e is HttpLinkServerException && isGatewayStatus(e.response.statusCode)) ||
    (e is ResponseFormatException && _isSocketLike(e.originalException));
