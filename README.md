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
import 'package:mcp_datastore/mcp_datastore.dart';

final registry = DatasourceRegistry()
  ..register(FilesystemSource(id: 'ws', root: '/path/to/workspace'));
final tools = DatastoreTools(registry: registry, policy: DatastorePolicy());
// tools.tools  → the fs.* (and db.*) catalog
// tools.call('fs.read', {'path': 'notes.txt'})
```

## Policy

A request carries the caller's role (`DatastoreTools(role: ...)`). A caller
with a role runs only when the role is in the policy's allowlist; a caller
with no role (`null`) is an unscoped, trusted caller and is not checked
against the allowlist. Destructive verbs (`fs.remove`) return `needs_commit`
unless the policy is built with `requireCommitForDestructive: false`; the tool
surface has no commit argument yet, so a host that needs `fs.remove` turns the
gate off. Every denial surfaces as a coded result, never a host exception, and
the `audit` hook sees every decision.

Filesystem access is jailed to the source's root by a path check: a path that
leaves the root (`..`, an absolute path elsewhere) is refused. The check is on
the text of the path, so a symbolic link inside the root can lead outside it.
`db.query` hands the statement to the database as given, so a statement that
writes also runs through it; table allowlists, row-level rules and transaction
policy are not implemented. `fs.write` / `fs.move` over an existing path
replace it without the commit gate.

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

## Learn more

- **Samples** — runnable examples: [github.com/makemind-academy](https://github.com/makemind-academy)
- **Lessons** — step-by-step courses: [academy.makemind.dev](https://academy.makemind.dev)
- **Magazine** — articles and case studies: [makemind.dev](https://makemind.dev)

## License

MIT.
