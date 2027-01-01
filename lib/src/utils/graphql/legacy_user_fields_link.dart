import 'dart:async';

import 'package:gql/ast.dart';
import 'package:gql/language.dart';
import 'package:graphql/client.dart';

import '../network/graphql_errors.dart';

final _userFieldsProbe = parseString(
  '{ __type(name: "ChapterType") { fields { name } } }',
);

class LegacyUserFieldsDetection {
  bool? _hasUser;
  Future<bool?>? _probe;

  Future<bool?> _detect(Request request, NextLink forward) async {
    try {
      final response = await forward(
        Request(
          operation: Operation(document: _userFieldsProbe),
          context: request.context,
        ),
      ).first;
      if (response.errors?.isNotEmpty ?? false) return null;
      final fields = response.data?['__type']?['fields'];
      if (fields is! List ||
          fields.any((field) => field is! Map || field['name'] is! String)) {
        return null;
      }
      return _hasUser = fields.any((field) => field['name'] == 'user');
    } catch (error) {
      if (isConnectionError(
        error is LinkException
            ? OperationException(linkException: error)
            : error,
      )) {
        rethrow;
      }
      return null;
    }
  }

  Future<bool?> detect(Request request, NextLink forward) async {
    if (_hasUser != null) return _hasUser;
    final probe = _probe ??= _detect(request, forward);
    try {
      return await probe;
    } finally {
      if (identical(_probe, probe)) _probe = null;
    }
  }
}

/// Compatibility with stable servers predating MangaType.user/ChapterType.user.
class LegacyUserFieldsLink extends Link {
  LegacyUserFieldsLink({LegacyUserFieldsDetection? detection, NextLink? probe})
    : _detection = detection ?? LegacyUserFieldsDetection(),
      _probe = probe;

  final LegacyUserFieldsDetection _detection;
  final NextLink? _probe;

  @override
  Stream<Response> request(Request request, [NextLink? forward]) async* {
    final next = forward!;
    if (_detection._hasUser == null &&
        !_LegacyDocument(
          request.operation.document,
          request.variables,
        ).needsRewrite) {
      yield* next(request);
      return;
    }
    final hasUser = await _detection.detect(request, _probe ?? next);
    if (hasUser == null) {
      throw StateError(
        'Server compatibility detection failed; retry the request',
      );
    }
    if (hasUser) {
      yield* next(request);
      return;
    }
    final original = request.operation.document;
    final adapter = _LegacyDocument(original, request.variables);
    final rewritten = transform(original, [adapter]);
    final outgoing = Request(
      operation: Operation(
        document: rewritten,
        operationName: request.operation.operationName,
      ),
      variables: request.variables,
      context: request.context,
    );
    await for (final response in next(outgoing)) {
      yield Response(
        data: adapter.reshape(response.data, request.operation.operationName),
        errors: response.errors,
        response: response.response,
        context: response.context,
      );
    }
  }
}

final _backgroundLinks = <String, LegacyUserFieldsLink>{};

Future<Object?> postWithLegacyUserFields({
  required String endpoint,
  required String query,
  required Map<String, Object?> variables,
  required Future<Object?> Function(
    String query,
    Map<String, Object?> variables,
    bool probe,
  )
  post,
}) async {
  final DocumentNode document;
  try {
    document = parseString(query);
  } catch (_) {
    return post(query, variables, false);
  }
  final original = Request(
    operation: Operation(document: document),
    variables: variables,
  );
  Object? result;
  final response = await (_backgroundLinks[endpoint] ??= LegacyUserFieldsLink())
      .request(original, (outgoing) async* {
        final probe = identical(outgoing.operation.document, _userFieldsProbe);
        result = await post(
          identical(outgoing.operation.document, original.operation.document)
              ? query
              : printNode(outgoing.operation.document),
          outgoing.variables,
          probe,
        );
        yield Response(
          data: result is Map<String, Object?>
              ? (result as Map<String, Object?>).cast<String, dynamic>()
              : null,
          response: const {},
        );
      })
      .first;
  return result is Map<String, Object?> ? response.data : result;
}

const _mangaFields = {
  'inLibrary',
  'inLibraryAt',
  'bookmarkCount',
  'downloadCount',
  'unreadCount',
  'firstUnreadChapter',
  'lastReadChapter',
  'latestReadChapter',
};
const _chapterFields = {
  'isBookmarked',
  'isDownloaded',
  'isRead',
  'lastPageRead',
  'lastReadAt',
};

String _key(FieldNode field) => field.alias?.value ?? field.name.value;

/// A field of a `user`: [type] for its typename, or taken from the object
/// itself through [sets].
typedef _UserField = ({String key, String? type, List<SelectionSetNode> sets});

class _ReshapePlan {
  const _ReshapePlan({
    required this.nested,
    required this.users,
    required this.kept,
    required this.dropsType,
  });

  final List<(String, List<SelectionSetNode>)> nested;
  final List<(String, List<_UserField>)> users;

  /// Keys asked for outside `user` too.
  final Set<String> kept;
  final bool dropsType;
}

class _LegacyDocument extends TransformingVisitor {
  _LegacyDocument(this.document, this.variables)
    : fragments = {
        for (final fragment
            in document.definitions.whereType<FragmentDefinitionNode>())
          fragment.name.value: fragment,
      };

  final DocumentNode document;
  final Map<String, dynamic> variables;
  final Map<String, FragmentDefinitionNode> fragments;

  bool _hoisted(FieldNode field) =>
      field.name.value == 'user' &&
      field.selectionSet != null &&
      field.selectionSet!.selections.isNotEmpty &&
      field.selectionSet!.selections.every(
        (child) =>
            child is FieldNode &&
            (_mangaFields.contains(child.name.value) ||
                _chapterFields.contains(child.name.value) ||
                const {
                  '__typename',
                  'mangaId',
                  'chapterId',
                }.contains(child.name.value)),
      );

  bool get needsRewrite {
    bool containsUser(SelectionSetNode set) => set.selections.any(
      (selection) => switch (selection) {
        FieldNode() =>
          _hoisted(selection) ||
              (selection.selectionSet != null &&
                  containsUser(selection.selectionSet!)),
        InlineFragmentNode() => containsUser(selection.selectionSet),
        _ => false,
      },
    );
    return document.definitions.any(
      (definition) => switch (definition) {
        OperationDefinitionNode() => containsUser(definition.selectionSet),
        FragmentDefinitionNode() => containsUser(definition.selectionSet),
        _ => false,
      },
    );
  }

  @override
  SelectionSetNode visitSelectionSetNode(SelectionSetNode node) {
    return SelectionSetNode(
      selections: [
        for (final selection in node.selections)
          if (selection is FieldNode && _hoisted(selection))
            for (final child
                in selection.selectionSet!.selections.whereType<FieldNode>())
              if (child.name.value != '__typename')
                FieldNode(
                  name:
                      const {'mangaId', 'chapterId'}.contains(child.name.value)
                      ? const NameNode(value: 'id')
                      : child.name,
                  alias:
                      const {'mangaId', 'chapterId'}.contains(child.name.value)
                      ? child.alias ?? child.name
                      : child.alias,
                  arguments: child.arguments,
                  directives: [...selection.directives, ...child.directives],
                  selectionSet: child.selectionSet,
                )
              else
                // Fetch the parent's type, never the legacy user's typename.
                FieldNode(
                  name: const NameNode(value: '__typename'),
                  directives: selection.directives,
                )
          else
            selection,
      ],
    );
  }

  bool _included(List<DirectiveNode> directives) {
    for (final directive in directives) {
      if (!const {'skip', 'include'}.contains(directive.name.value)) continue;
      final value = directive.arguments
          .firstWhere((argument) => argument.name.value == 'if')
          .value;
      final condition = switch (value) {
        BooleanValueNode() => value.value,
        VariableNode() => variables[value.name.value],
        _ => null,
      };
      if (directive.name.value == 'skip' && condition == true ||
          directive.name.value == 'include' && condition == false) {
        return false;
      }
    }
    return true;
  }

  Iterable<FieldNode> _fields(
    SelectionSetNode selection,
    Map<String, dynamic> data, [
    Set<String> seen = const {},
  ]) sync* {
    for (final node in selection.selections) {
      if (node is FieldNode && _included(node.directives)) {
        yield node;
      } else if (node is InlineFragmentNode && _included(node.directives)) {
        final type = node.typeCondition?.on.name.value;
        if (data['__typename'] == null ||
            type == null ||
            data['__typename'] == type) {
          yield* _fields(node.selectionSet, data, seen);
        }
      } else if (node is FragmentSpreadNode &&
          _included(node.directives) &&
          !seen.contains(node.name.value)) {
        final fragment = fragments[node.name.value];
        if (fragment != null &&
            (data['__typename'] == null ||
                data['__typename'] == fragment.typeCondition.on.name.value)) {
          yield* _fields(fragment.selectionSet, data, {
            ...seen,
            node.name.value,
          });
        }
      }
    }
  }

  /// What to do with an object read through the same selections, worked out
  /// once: a library holds thousands of them.
  final _plans =
      Map<List<SelectionSetNode>, Map<Object?, _ReshapePlan>>.identity();

  _ReshapePlan _planFor(
    List<SelectionSetNode> selections,
    Map<String, dynamic> value,
  ) => (_plans[selections] ??= {})[value['__typename']] ??= _plan(
    selections,
    value,
  );

  static List<SelectionSetNode> _setsOf(List<FieldNode> fields) => [
    for (final field in fields) ?field.selectionSet,
  ];

  /// Of [value] only its type counts.
  _ReshapePlan _plan(
    List<SelectionSetNode> selections,
    Map<String, dynamic> value,
  ) {
    final direct = <String, List<FieldNode>>{};
    final users = <String, List<FieldNode>>{};
    for (final set in selections) {
      for (final field in _fields(set, value)) {
        ((_hoisted(field) ? users : direct)[_key(field)] ??= []).add(field);
      }
    }
    return _ReshapePlan(
      nested: [
        for (final MapEntry(:key, value: fields) in direct.entries)
          if (_setsOf(fields) case final sets when sets.isNotEmpty) (key, sets),
      ],
      users: [
        for (final MapEntry(:key, value: fields) in users.entries)
          (key, _userFields(fields, value['__typename'])),
      ],
      kept: direct.keys.toSet(),
      // __typename may have been added solely to identify an ambiguous user.
      dropsType:
          users.isNotEmpty &&
          !(direct['__typename'] ?? const []).any(
            (field) => field.name.value == '__typename',
          ),
    );
  }

  List<_UserField> _userFields(List<FieldNode> fields, Object? parentType) {
    final children = [
      for (final field in fields)
        ...field.selectionSet!.selections.whereType<FieldNode>(),
    ];
    bool any(Set<String> names) =>
        children.any((child) => names.contains(child.name.value));
    final type = any(_mangaFields)
        ? 'MangaUserType'
        : any(_chapterFields)
        ? 'ChapterUserType'
        : switch (parentType) {
            'MangaType' => 'MangaUserType',
            'ChapterType' => 'ChapterUserType',
            _ => null,
          };
    final byKey = <String, List<FieldNode>>{};
    for (final child in children) {
      if (_included(child.directives)) (byKey[_key(child)] ??= []).add(child);
    }
    return [
      for (final MapEntry(:key, value: fields) in byKey.entries)
        if (fields.first.name.value == '__typename')
          ?(type == null
              ? null
              : (key: key, type: type, sets: const <SelectionSetNode>[]))
        else
          (key: key, type: null, sets: _setsOf(fields)),
    ];
  }

  dynamic _reshape(dynamic value, List<SelectionSetNode> selections) {
    if (value is List) {
      return [for (final item in value) _reshape(item, selections)];
    }
    if (value is! Map<String, dynamic>) return value;
    final plan = _planFor(selections, value);
    final result = Map<String, dynamic>.from(value);
    for (final (key, sets) in plan.nested) {
      if (value.containsKey(key)) result[key] = _reshape(value[key], sets);
    }
    for (final (key, fields) in plan.users) {
      final user = <String, dynamic>{};
      for (final field in fields) {
        if (field.type case final type?) {
          user[field.key] = type;
        } else if (value.containsKey(field.key)) {
          user[field.key] = field.sets.isEmpty
              ? value[field.key]
              : _reshape(value[field.key], field.sets);
          if (!plan.kept.contains(field.key)) result.remove(field.key);
        }
      }
      result[key] = user;
    }
    if (plan.dropsType) result.remove('__typename');
    return result;
  }

  Map<String, dynamic>? reshape(Map<String, dynamic>? data, String? name) {
    if (data == null) return null;
    return _reshape(data, _roots[name] ??= _rootOf(name))
        as Map<String, dynamic>;
  }

  /// Kept, as the plans go by it: a subscription answers again and again.
  final _roots = <String?, List<SelectionSetNode>>{};

  List<SelectionSetNode> _rootOf(String? name) {
    final operations = document.definitions
        .whereType<OperationDefinitionNode>();
    final operation = name == null
        ? operations.first
        : operations.firstWhere((operation) => operation.name?.value == name);
    return [operation.selectionSet];
  }
}
