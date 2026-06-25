# mcp_datastore

A policy-gated **data-interface layer** for the MCP ecosystem — one capability
surface over persistent, addressable data stores (filesystem and databases).

## What it is

A datastore is a persistent store you *query* and *CRUD* over an address — a
path, a table, a key. `mcp_datastore` exposes that as a uniform, policy-gated
tool surface so an agent or app reads and writes data through one governed API.

- **`fs.*`** — `read` · `write` · `list` · `edit` · `glob` · `stat` · `mkdir`
  · `move` · `remove`. Path-addressed byte/text content. Built in (`dart:io`),
  jailed to an allowed root.
- **`db.*`** — `query` · `exec` · `tx`. Query-addressed structured rows.
  Provided by per-backend adapter packages.

Filesystem and databases share the package — one source registry, one
connection / session lifecycle, one policy / sandbox / audit core — but keep
**distinct verbs**: a single forced verb set would leak over byte-paths versus
SQL rows.

## Architecture

- **Core (this package)** — the `DatasourceAdapter` contract, the
  `DatasourceRegistry`, the policy engine, the built-in filesystem adapter, and
  the tool surface (`DatastoreTools`).
- **Backend adapters (sibling packages)** — relational / document databases
  plug in as `mcp_datastore_<backend>` (e.g. `mcp_datastore_sqlite`). The core
  carries no database-client dependency, so a host pulls only the backends it
  uses.

```dart
final registry = DatasourceRegistry()
  ..register(FilesystemSource(id: 'ws', root: '/path/to/workspace'));
final tools = DatastoreTools(registry: registry, policy: DatastorePolicy());
// tools.tools  → the fs.* (and db.*) catalog
// tools.call('fs.read', {'path': 'notes.txt'})
```

## Policy

Access control is deny-by-default: a request runs only when its role is
permitted, and destructive verbs (delete / drop / overwrite) are gated behind
an explicit commit (plan→commit). Filesystem access is jailed to an allowed
root; database access supports table allowlists, read/write separation,
row-level rules, and transaction policy. Every denial surfaces as a coded
result, never a host exception.

## Portability

Adapters use `dart:io` (filesystem) and pure-Dart database clients, so the data
surface runs on desktop, mobile, and web. A bundle app can read and write its
sandboxed files and query a database without any process / execution
privilege — file access is a strictly narrower grant than running commands.

## Consumers

The same surface serves every consumer through the policy core:

- **Apps** via the runtime tool-action dispatch.
- **Agents** (local or remote over the host MCP endpoint) via the registered
  `<namespace>.<verb>` tools.

## License

MIT.
