## 0.1.1 - 2026-12-02

### Changed
- `mcp_bundle` floor raised to `^0.4.16` (expression integer literals are integers).
- README rewritten against the published API, with links to samples, lessons and the magazine.

## 0.1.0 - 2026-06-25 - First release — data-interface layer (filesystem core)

A policy-gated capability surface over persistent, addressable data stores.
Datastores are queried / CRUD-ed over an address (path, table, key).

### Added
- `DatasourceAdapter` contract + `FsAdapter` / `DbAdapter` family contracts +
  `DatasourceRegistry` (family views + per-family default source).
- `DatastorePolicy` — deny-by-default access control: role allowlist, a
  plan→commit gate for destructive verbs, and an audit hook.
- `FilesystemSource` — built-in `fs.*` adapter over `dart:io`, jailed to a
  single root (every path resolves under the root; escapes are rejected).
  Portable across desktop / mobile.
- `DatastoreTools` — the tool surface: a `tools` catalog plus
  `call(name, args)`. Verbs:
  - `fs.read` · `fs.write` · `fs.list` · `fs.glob` · `fs.stat` · `fs.edit` ·
    `fs.mkdir` · `fs.move` · `fs.remove`.
  - `db.query` · `db.exec` · `db.tx` (exposed only when a `DbAdapter` is
    registered; concrete database backends ship as sibling packages).
  Every call is policy-gated; denials and the commit gate surface as coded
  results, never host exceptions.

### Notes
- The core carries no database-client dependency. Relational / document
  backends plug in as sibling packages (`mcp_datastore_sqlite` and others to
  follow).
