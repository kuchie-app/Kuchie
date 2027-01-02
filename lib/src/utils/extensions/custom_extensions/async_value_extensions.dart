// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

part of '../custom_extensions.dart';

extension AsyncValueExtensions<T> on AsyncValue<T> {
  bool get isNotLoading => !isLoading;

  void _showToastOnError(Toast toast) {
    if (!isRefreshing) {
      whenOrNull(
        error: (error, stackTrace) {
          toast.close();
          toast.showFailure(error);
        },
      );
    }
  }

  void showToastOnError(Toast? toast, {bool withMicrotask = false}) {
    if (toast == null) return;
    if (withMicrotask) {
      Future.microtask(() => (_showToastOnError(toast)));
    } else {
      _showToastOnError(toast);
    }
  }

  T? valueOrToast(Toast? toast, {bool withMicrotask = false}) =>
      (this..showToastOnError(toast, withMicrotask: withMicrotask)).value;

  Widget showUiWhenData(
    BuildContext context,
    Widget Function(T data) data, {
    VoidCallback? refresh,
    Widget Function(Widget)? wrapper,
    bool showGenericError = false,
    bool addScaffoldWrapper = false,
    // Keep previous data during dependency reloads so open drawers retain their Scaffold.
    bool skipLoadingOnReload = false,
    Widget? loadingWidget,
    // Offer the offline bypass only on screens that honor the pin.
    bool offlineEscapeHatch = false,
  }) {
    if (addScaffoldWrapper) {
      wrapper = (body) => Scaffold(appBar: SideAppBar(AppBar()), body: body);
    }
    return when(
      data: data,
      skipError: true,
      skipLoadingOnReload: skipLoadingOnReload,
      error: (error, trace) {
        // Connection exceptions have empty messages; show the dedicated connection view.
        final unwrapped = error is OperationMessageException
            ? error.exception
            : error;
        // During a sync, what isn't here yet loads instead of failing. So does
        // a refused login, until this iPhone's copy takes over.
        Widget unlessSyncing(Widget view) =>
            refresh == null ||
                !(isNotReadyYet(error, syncing: true) ||
                    isSyncAuthFailure(error))
            ? view
            : ErrorUnlessSyncing(
                error: error,
                trace: trace,
                onRetry: refresh,
                child: view,
              );
        final container = ProviderScope.containerOf(context, listen: false);
        final webBasicGated =
            isBasicGatedNotFound(unwrapped) && container.read(isWebProvider);
        if (webBasicGated) {
          return AppUtils.wrapOn(
            wrapper,
            ServerUnreachableView(
              onRetry: refresh,
              offlineEscape: offlineEscapeHatch,
              webNotFoundVerdict: webBasicGated,
            ),
          );
        }
        // In Local mode it is a source's site that didn't answer.
        if (isConnectionError(unwrapped) &&
            !container.read(localLibraryActiveProvider)) {
          return AppUtils.wrapOn(
            wrapper,
            unlessSyncing(
              ServerUnreachableView(
                onRetry: refresh,
                offlineEscape: offlineEscapeHatch,
              ),
            ),
          );
        }
        final message = isPermissionDenied(unwrapped)
            ? context.l10n.accountPermissionDenied
            : readableError(context, error);
        // Rejected credentials need sign-in rather than another refresh.
        final lower = error.toString().toLowerCase();
        if (isPermissionDenied(unwrapped) ||
            lower.contains('unauthor') ||
            lower.contains('http 401') ||
            lower.contains('http 403')) {
          return AppUtils.wrapOn(
            wrapper,
            unlessSyncing(
              ServerUnauthorizedView(
                message: showGenericError || message.isBlank
                    ? context.l10n.serverSignedOutSubtitle
                    : message,
                onRetry: refresh,
                offlineEscape: offlineEscapeHatch,
              ),
            ),
          );
        }
        return AppUtils.wrapOn(
          wrapper,
          unlessSyncing(
            Emoticons(
              illustration: KuchieCharacterPhase.fetchFailed,
              title: showGenericError || message.isBlank
                  ? context.l10n.errorSomethingWentWrong
                  : message,
              button: (refresh == null && !offlineEscapeHatch)
                  ? null
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        if (refresh != null)
                          TextButton(
                            onPressed: refresh,
                            child: Text(context.l10n.refresh),
                          ),
                        if (offlineEscapeHatch) const ViewOfflineButton(),
                      ],
                    ),
            ),
          ),
        );
      },
      loading: () => AppUtils.wrapOn(
        wrapper,
        loadingWidget ?? const CenterKuchieShimmerIndicator(),
      ),
    );
  }

  AsyncValue<U> copyWithData<U>(U Function(T) data) => when(
    skipError: true,
    skipLoadingOnReload: true,
    data: (prev) => AsyncData(data(prev)),
    error: (error, stackTrace) => AsyncError<U>(error, stackTrace),
    loading: () => AsyncLoading<U>(),
  );
}
