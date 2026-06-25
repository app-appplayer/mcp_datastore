/// mcp_datastore — policy-gated data-interface layer for the MCP ecosystem.
///
/// A unified capability surface over persistent, addressable data stores.
/// Filesystem (`fs.*`) is built in; databases (`db.*`) plug in as sibling
/// adapter packages. Distinct from device I/O (`mcp_io`): datastores are
/// queried / CRUD-ed, not commanded as devices.
library;

export 'src/source/datasource.dart';
export 'src/policy/datastore_policy.dart';
export 'src/fs/filesystem_source.dart';
export 'src/tools/datastore_tools.dart';
