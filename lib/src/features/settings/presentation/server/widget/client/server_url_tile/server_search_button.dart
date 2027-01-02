// Copyright (c) 2023 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../../constants/db_keys.dart';
import '../../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../../utils/misc/toast/toast.dart';
import '../../../../../../../widgets/async_buttons/async_text_button.dart';
import '../../../../../../onboarding/data/server_discovery.dart';
import '../../../../../data/server_connection/server_port.dart';
import '../../../../../data/server_connection/server_url.dart';

class ServerSearchButton extends ConsumerWidget {
  const ServerSearchButton({super.key, this.text});
  final String? text;
  Future<void> _update(String url, WidgetRef ref) async {
    final tempUrl = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    ref.read(serverLanUrlProvider.notifier).update(tempUrl);
    // Preserve the old single-URL setup when discovery is the first address a
    // user enters. They can add a remote address later without losing this LAN
    // connection as the fallback.
    if (ref.read(serverExternalUrlProvider) == DBKeys.serverUrl.initial) {
      await ref.read(serverExternalUrlProvider.notifier).update(tempUrl);
    }
  }

  /// The first device on the Wi-Fi with [port] open, without the port: it has
  /// its own field.
  Future<String?> getServerAddress(
    int port, {
    required bool Function() keepWaiting,
  }) async {
    final found = await scanThroughLocalNetworkPrompt(
      () => discoverServersOnLan(
        ports: [port],
        confirm: (url) async => DiscoveredServer(url: url),
      ),
      patience: Duration.zero,
      keepWaiting: keepWaiting,
    );
    return found.isEmpty ? null : 'http://${found.first.host}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final port = ref.watch(serverPortProvider);
    final addPort = ref.watch(serverPortToggleProvider).ifNull();
    if (!addPort) return const SizedBox.shrink();
    return AsyncTextButton(
      icon: const Icon(FluentIcons.search_24_regular),
      onPressed: port != null
          ? () async {
              final value = await getServerAddress(
                port,
                keepWaiting: () => context.mounted,
              );
              if (!context.mounted) return;
              if (value != null) {
                await _update(value, ref);
              } else {
                ref.read(toastProvider)?.showError(context.l10n.noServerFound);
              }
            }
          : null,
      child: Text(context.l10n.findServer),
    );
  }
}
