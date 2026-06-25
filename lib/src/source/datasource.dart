/// Datastore source registry.
///
/// The port contracts ([DatasourceAdapter] / [FsAdapter] / [DbAdapter] and the
/// [FsEntry] / [FsStat] / [DbRow] / [DbStatement] / [DatastoreException] types)
/// are defined in `package:mcp_bundle/ports.dart` and re-exported here for
/// convenience. This file holds the [DatasourceRegistry] — the concrete holder
/// of a host's active sources.
library;

import 'package:mcp_bundle/ports.dart';

export 'package:mcp_bundle/ports.dart'
    show
        DatasourceAdapter,
        FsAdapter,
        DbAdapter,
        FsEntry,
        FsStat,
        DbRow,
        DbStatement,
        DatastoreException;

/// Holds the active datasources for a host. Lookups are by id; family views
/// (`fsAdapters` / `dbAdapters`) drive the per-namespace tool surface.
class DatasourceRegistry {
  final Map<String, DatasourceAdapter> _byId = <String, DatasourceAdapter>{};

  void register(DatasourceAdapter adapter) => _byId[adapter.id] = adapter;

  DatasourceAdapter? get(String id) => _byId[id];

  Iterable<DatasourceAdapter> get all => _byId.values;

  Iterable<FsAdapter> get fsAdapters => _byId.values.whereType<FsAdapter>();

  Iterable<DbAdapter> get dbAdapters => _byId.values.whereType<DbAdapter>();

  /// The default source for a family when a call omits an explicit `source`
  /// (the first registered of that family), or null when none exist.
  FsAdapter? get defaultFs => fsAdapters.isEmpty ? null : fsAdapters.first;
  DbAdapter? get defaultDb => dbAdapters.isEmpty ? null : dbAdapters.first;

  Future<void> closeAll() async {
    for (final a in _byId.values) {
      try {
        await a.close();
      } catch (_) {/* best-effort */}
    }
    _byId.clear();
  }
}
