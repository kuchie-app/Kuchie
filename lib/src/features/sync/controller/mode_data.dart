import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Which mode answered with a list: Local (true) or the server (false).
final _local = Expando<bool>();

/// [list] marked as this iPhone's ([local]) or the server's; a copy, since
/// both may hand out the same empty list.
List<T>? ofMode<T>(List<T>? list, {required bool local}) {
  if (list == null) return null;
  final marked = [...list];
  _local[marked] = local;
  return marked;
}

/// [value] without what the other mode answered: after a switch between
/// Server and Local, a provider keeps its old list until the new one comes,
/// and nothing in it opens any more.
AsyncValue<List<T>?> onlyOfMode<T>(
  AsyncValue<List<T>?> value, {
  required bool local,
}) {
  final list = value.value;
  final stale = list == null
      ? value.isLoading && value.hasError
      : (_local[list] ?? local) != local;
  return stale ? AsyncLoading<List<T>?>() : value;
}
