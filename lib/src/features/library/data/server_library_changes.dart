import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Counts the times something other than the Library (a sync) changed the
/// server's categories or series.
class ServerLibraryChanges extends Notifier<int> {
  @override
  int build() => 0;

  void changed() => state++;
}

final serverLibraryChangesProvider =
    NotifierProvider<ServerLibraryChanges, int>(ServerLibraryChanges.new);

/// Has the provider behind [ref] ask the server again after such a change.
/// Not a watch: a refresh keeps what is on screen until the answer comes.
void reloadOnServerLibraryChange(Ref ref) =>
    ref.listen(serverLibraryChangesProvider, (_, _) => ref.invalidateSelf());
