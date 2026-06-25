/// The datastore tool surface — `fs.*` / `db.*` verbs over a
/// [DatasourceRegistry], gated by [DatastorePolicy].
///
/// Shape mirrors `mcp_io`'s `IoTools`: a [tools] catalog plus a single
/// [call] entry point. A host (or the `capability_tools` recipe) maps each
/// `<namespace>.<verb>` onto the registered capability surface so both apps
/// and agents reach the same governed operations.
library;

import 'dart:convert';

import '../policy/datastore_policy.dart';
import '../source/datasource.dart';

/// One tool descriptor (name + schema) for catalog exposure.
class DatastoreToolInfo {
  const DatastoreToolInfo({
    required this.name,
    this.description,
    this.inputSchema,
  });

  final String name;
  final String? description;
  final Map<String, dynamic>? inputSchema;
}

/// Result of a [DatastoreTools.call].
class DatastoreToolResult {
  const DatastoreToolResult.ok(this.value)
      : isError = false,
        errorCode = null,
        errorMessage = null;

  const DatastoreToolResult.failure(this.errorCode, this.errorMessage)
      : isError = true,
        value = null;

  final bool isError;
  final Object? value;
  final String? errorCode;
  final String? errorMessage;
}

const Map<String, dynamic> _objSchema = <String, dynamic>{'type': 'object'};

class DatastoreTools {
  DatastoreTools({
    required this.registry,
    required this.policy,
    this.role,
  });

  final DatasourceRegistry registry;
  final DatastorePolicy policy;

  /// Caller role for policy evaluation (host-supplied).
  final String? role;

  /// Catalog — only families that have a registered source are exposed.
  List<DatastoreToolInfo> get tools {
    final list = <DatastoreToolInfo>[];
    if (registry.fsAdapters.isNotEmpty) list.addAll(_fsTools);
    if (registry.dbAdapters.isNotEmpty) list.addAll(_dbTools);
    return list;
  }

  Future<DatastoreToolResult> call(
      String name, Map<String, dynamic> args) async {
    final dot = name.indexOf('.');
    if (dot <= 0) {
      return DatastoreToolResult.failure(
          'bad_name', 'tool name must be "<namespace>.<verb>": $name');
    }
    final ns = name.substring(0, dot);
    final verb = name.substring(dot + 1);
    try {
      switch (ns) {
        case 'fs':
          return await _callFs(verb, args);
        case 'db':
          return await _callDb(verb, args);
        default:
          return DatastoreToolResult.failure(
              'unknown_namespace', 'unknown namespace: $ns');
      }
    } on DatastoreException catch (e) {
      return DatastoreToolResult.failure('datastore_error', e.message);
    } catch (e) {
      return DatastoreToolResult.failure('error', '$e');
    }
  }

  // ── Gate ────────────────────────────────────────────────────────────────

  /// Returns null when allowed; otherwise a failure result (deny / commit).
  DatastoreToolResult? _gate(
      String ns, String verb, DataSafety safety, String? sourceId) {
    final decision = policy.evaluate(DataRequest(
      namespace: ns,
      verb: verb,
      safety: safety,
      sourceId: sourceId,
      role: role,
    ));
    return switch (decision) {
      PolicyAllow() => null,
      PolicyDeny(:final reason) =>
        DatastoreToolResult.failure('denied', reason),
      PolicyNeedsCommit() => DatastoreToolResult.failure('needs_commit',
          '$ns.$verb is destructive — requires an explicit commit (plan→commit)'),
    };
  }

  // ── fs ──────────────────────────────────────────────────────────────────

  FsAdapter _fs(Map<String, dynamic> args) {
    final id = args['source'] as String?;
    final a = id != null ? registry.get(id) : registry.defaultFs;
    if (a is! FsAdapter) {
      throw DatastoreException(
          'no fs source${id != null ? ' "$id"' : ''} registered');
    }
    return a;
  }

  Future<DatastoreToolResult> _callFs(
      String verb, Map<String, dynamic> args) async {
    final safety = _fsSafety[verb];
    if (safety == null) {
      return DatastoreToolResult.failure('unknown_verb', 'unknown fs verb: $verb');
    }
    final blocked = _gate('fs', verb, safety, args['source'] as String?);
    if (blocked != null) return blocked;

    final fs = _fs(args);
    switch (verb) {
      case 'read':
        final path = _str(args, 'path');
        if (args['bytes'] == true) {
          return DatastoreToolResult.ok(<String, Object?>{
            'bytes': base64Encode(await fs.readBytes(path)),
          });
        }
        return DatastoreToolResult.ok(
            <String, Object?>{'text': await fs.readText(path)});
      case 'list':
        final entries = await fs.list(_str(args, 'path'),
            recursive: args['recursive'] as bool? ?? false);
        return DatastoreToolResult.ok(<String, Object?>{
          'entries': <Map<String, Object?>>[for (final e in entries) e.toJson()],
        });
      case 'glob':
        return DatastoreToolResult.ok(
            <String, Object?>{'paths': await fs.glob(_str(args, 'pattern'))});
      case 'stat':
        return DatastoreToolResult.ok((await fs.stat(_str(args, 'path'))).toJson());
      case 'write':
        final bytes = args['bytes'] is String
            ? base64Decode(args['bytes'] as String)
            : null;
        await fs.write(_str(args, 'path'),
            text: args['text'] as String?,
            bytes: bytes,
            createParents: args['createParents'] as bool? ?? true);
        return const DatastoreToolResult.ok(<String, Object?>{'ok': true});
      case 'edit':
        final n = await fs.edit(_str(args, 'path'),
            oldString: _str(args, 'oldString'),
            newString: _str(args, 'newString'),
            all: args['all'] as bool? ?? false);
        return DatastoreToolResult.ok(<String, Object?>{'replaced': n});
      case 'mkdir':
        await fs.mkdir(_str(args, 'path'),
            recursive: args['recursive'] as bool? ?? true);
        return const DatastoreToolResult.ok(<String, Object?>{'ok': true});
      case 'move':
        await fs.move(_str(args, 'from'), _str(args, 'to'));
        return const DatastoreToolResult.ok(<String, Object?>{'ok': true});
      case 'remove':
        await fs.remove(_str(args, 'path'),
            recursive: args['recursive'] as bool? ?? false);
        return const DatastoreToolResult.ok(<String, Object?>{'ok': true});
      default:
        return DatastoreToolResult.failure('unknown_verb', 'unknown fs verb: $verb');
    }
  }

  // ── db ──────────────────────────────────────────────────────────────────

  DbAdapter _db(Map<String, dynamic> args) {
    final id = args['source'] as String?;
    final a = id != null ? registry.get(id) : registry.defaultDb;
    if (a is! DbAdapter) {
      throw DatastoreException(
          'no db source${id != null ? ' "$id"' : ''} registered');
    }
    return a;
  }

  Future<DatastoreToolResult> _callDb(
      String verb, Map<String, dynamic> args) async {
    final safety = _dbSafety[verb];
    if (safety == null) {
      return DatastoreToolResult.failure('unknown_verb', 'unknown db verb: $verb');
    }
    final blocked = _gate('db', verb, safety, args['source'] as String?);
    if (blocked != null) return blocked;

    final db = _db(args);
    final params = (args['params'] as List?)?.cast<Object?>() ?? const <Object?>[];
    switch (verb) {
      case 'query':
        return DatastoreToolResult.ok(<String, Object?>{
          'rows': await db.query(_str(args, 'statement'), params: params),
        });
      case 'exec':
        return DatastoreToolResult.ok(<String, Object?>{
          'affected': await db.exec(_str(args, 'statement'), params: params),
        });
      case 'tx':
        final stmts = <DbStatement>[
          for (final s in (args['statements'] as List? ?? const <Object?>[]))
            DbStatement((s as Map)['statement'] as String,
                params: ((s)['params'] as List?)?.cast<Object?>() ??
                    const <Object?>[]),
        ];
        await db.tx(stmts);
        return const DatastoreToolResult.ok(<String, Object?>{'ok': true});
      default:
        return DatastoreToolResult.failure('unknown_verb', 'unknown db verb: $verb');
    }
  }

  // ── helpers ───────────────────────────────────────────────────────────────

  static String _str(Map<String, dynamic> args, String key) {
    final v = args[key];
    if (v is! String || v.isEmpty) {
      throw DatastoreException('"$key" (non-empty string) is required');
    }
    return v;
  }

  static const Map<String, DataSafety> _fsSafety = <String, DataSafety>{
    'read': DataSafety.read,
    'list': DataSafety.read,
    'glob': DataSafety.read,
    'stat': DataSafety.read,
    'write': DataSafety.mutate,
    'edit': DataSafety.mutate,
    'mkdir': DataSafety.mutate,
    'move': DataSafety.mutate,
    'remove': DataSafety.destructive,
  };

  static const Map<String, DataSafety> _dbSafety = <String, DataSafety>{
    'query': DataSafety.read,
    'exec': DataSafety.mutate,
    'tx': DataSafety.mutate,
  };

  static const List<DatastoreToolInfo> _fsTools = <DatastoreToolInfo>[
    DatastoreToolInfo(name: 'fs.read', description: 'Read a file (text, or base64 bytes when {bytes:true}).', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.write', description: 'Write a file from {text} or base64 {bytes}.', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.list', description: 'List a directory ({recursive} optional).', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.glob', description: 'Match paths under the root by glob {pattern}.', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.stat', description: 'File metadata ({exists,isDirectory,size,modified}).', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.edit', description: 'Replace {oldString} with {newString} ({all} optional).', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.mkdir', description: 'Create a directory.', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.move', description: 'Move/rename {from} to {to}.', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'fs.remove', description: 'Delete a path ({recursive} optional). Destructive.', inputSchema: _objSchema),
  ];

  static const List<DatastoreToolInfo> _dbTools = <DatastoreToolInfo>[
    DatastoreToolInfo(name: 'db.query', description: 'Run a read query; returns {rows}.', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'db.exec', description: 'Run a non-query statement; returns {affected}.', inputSchema: _objSchema),
    DatastoreToolInfo(name: 'db.tx', description: 'Run {statements} in one transaction.', inputSchema: _objSchema),
  ];
}
