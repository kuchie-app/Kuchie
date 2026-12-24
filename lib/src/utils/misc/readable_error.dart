import 'dart:async' show TimeoutException;
import 'dart:io' show HttpException, SocketException;

import 'package:flutter/widgets.dart';

import '../../features/local_collection/data/local_mihon_runtime.dart';
import '../../features/local_collection/data/local_sources.dart';
import '../../features/local_collection/presentation/local_ui.dart';
import '../extensions/custom_extensions.dart';
import '../network/graphql_errors.dart';

/// [error] in words for the reader. What a server or an extension says
/// stays as it is; names of exceptions and code never show.
String readableError(BuildContext context, Object? error) {
  switch (error) {
    case MihonRuntimeException() ||
        LocalSourceSecurityException() ||
        LocalSourceRetiredStoreException() ||
        TimeoutException() ||
        SocketException() ||
        HttpException() ||
        StateError():
      return localErrorMessage(context, error!);
    case null || Error():
      return context.l10n.errorSomethingWentWrong;
  }
  final cause = error is OperationMessageException ? error.exception : error;
  if (isConnectionError(cause)) return context.l10n.serverUnreachableSubtitle;
  final said = '$error'.trim().replaceFirst(RegExp(r'^\w*Exception: '), '');
  return said.isEmpty ? context.l10n.errorSomethingWentWrong : said;
}

/// A source's site answered, and refused: waiting doesn't change that.
final _siteAnswered = RegExp(
  r'http(?: error)? \d{3}|cloudflare',
  caseSensitive: false,
);

/// Whether [error] only says that something isn't ready yet: the extension
/// runtime starts, a busy server took too long, or, while a sync is
/// running ([syncing]), an extension or series that hasn't arrived.
bool isNotReadyYet(Object error, {required bool syncing}) {
  final cause = error is OperationMessageException ? error.exception : error;
  if (cause is MihonRuntimeUnavailable) return !cause.missing;
  if (cause is LocalSourceSecurityException) return false;
  if (isConnectionError(cause)) return true;
  if (!syncing || isPermissionDenied(cause) || isSignInSessionEnded(cause)) {
    return false;
  }
  final detail = cause is MihonRuntimeException ? cause.detail : null;
  return !_siteAnswered.hasMatch('$error ${detail ?? ''}');
}
