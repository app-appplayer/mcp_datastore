import 'dart:io';

import 'package:mcp_datastore/mcp_datastore.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late DatasourceRegistry registry;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('mcp_datastore_tools');
    final fs = FilesystemSource(id: 'ws', root: tmp.path);
    await fs.open();
    registry = DatasourceRegistry()..register(fs);
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  DatastoreTools toolsWith(DatastorePolicy policy) =>
      DatastoreTools(registry: registry, policy: policy);

  test('catalog exposes fs.* only when fs source present, no db.*', () {
    final tools = toolsWith(DatastorePolicy()).tools.map((t) => t.name).toList();
    expect(tools, contains('fs.read'));
    expect(tools, contains('fs.write'));
    expect(tools.where((n) => n.startsWith('db.')), isEmpty);
  });

  test('fs.write then fs.read through the tool surface', () async {
    final tools = toolsWith(DatastorePolicy());
    final w = await tools.call('fs.write', {'path': 'a.txt', 'text': 'hi'});
    expect(w.isError, isFalse);
    final r = await tools.call('fs.read', {'path': 'a.txt'});
    expect((r.value as Map)['text'], 'hi');
  });

  test('fs.edit reports replacement count', () async {
    final tools = toolsWith(DatastorePolicy());
    await tools.call('fs.write', {'path': 'f.txt', 'text': 'x x'});
    final e = await tools.call(
        'fs.edit', {'path': 'f.txt', 'oldString': 'x', 'newString': 'y', 'all': true});
    expect((e.value as Map)['replaced'], 2);
  });

  test('fs.remove is gated to commit by default (deny-by-default)', () async {
    final tools = toolsWith(DatastorePolicy()); // requireCommitForDestructive = true
    await tools.call('fs.write', {'path': 'g.txt', 'text': 'x'});
    final rm = await tools.call('fs.remove', {'path': 'g.txt'});
    expect(rm.isError, isTrue);
    expect(rm.errorCode, 'needs_commit');
    // file still there
    final s = await tools.call('fs.stat', {'path': 'g.txt'});
    expect((s.value as Map)['exists'], isTrue);
  });

  test('fs.remove runs when commit gate disabled', () async {
    final tools =
        toolsWith(DatastorePolicy(requireCommitForDestructive: false));
    await tools.call('fs.write', {'path': 'g.txt', 'text': 'x'});
    final rm = await tools.call('fs.remove', {'path': 'g.txt'});
    expect(rm.isError, isFalse);
    final s = await tools.call('fs.stat', {'path': 'g.txt'});
    expect((s.value as Map)['exists'], isFalse);
  });

  test('role denial blocks the call', () async {
    final tools = DatastoreTools(
      registry: registry,
      policy: DatastorePolicy(allowedRoles: {'operator'}),
      role: 'guest',
    );
    final r = await tools.call('fs.read', {'path': 'a.txt'});
    expect(r.isError, isTrue);
    expect(r.errorCode, 'denied');
  });

  test('path escape surfaces as datastore_error', () async {
    final tools = toolsWith(DatastorePolicy());
    final r = await tools.call('fs.read', {'path': '../escape'});
    expect(r.isError, isTrue);
    expect(r.errorCode, 'datastore_error');
  });

  test('unknown verb / namespace', () async {
    final tools = toolsWith(DatastorePolicy());
    expect((await tools.call('fs.frobnicate', {})).errorCode, 'unknown_verb');
    expect((await tools.call('zz.read', {})).errorCode, 'unknown_namespace');
    expect((await tools.call('noverb', {})).errorCode, 'bad_name');
  });
}
