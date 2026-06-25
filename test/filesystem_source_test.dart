import 'dart:io';

import 'package:mcp_datastore/mcp_datastore.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late FilesystemSource fs;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('mcp_datastore_test');
    fs = FilesystemSource(id: 'ws', root: tmp.path);
    await fs.open();
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('write then read round-trips text', () async {
    await fs.write('a/b.txt', text: 'hello');
    expect(await fs.readText('a/b.txt'), 'hello');
  });

  test('list returns entries', () async {
    await fs.write('one.txt', text: '1');
    await fs.write('sub/two.txt', text: '2');
    final top = await fs.list('.');
    expect(top.map((e) => p.basename(e.path)), containsAll(<String>['one.txt', 'sub']));
  });

  test('edit replaces first occurrence and reports count', () async {
    await fs.write('f.txt', text: 'foo foo');
    expect(await fs.edit('f.txt', oldString: 'foo', newString: 'bar'), 1);
    expect(await fs.readText('f.txt'), 'bar foo');
    expect(await fs.edit('f.txt', oldString: 'zzz', newString: 'x'), 0);
  });

  test('edit all replaces every occurrence', () async {
    await fs.write('f.txt', text: 'a a a');
    expect(await fs.edit('f.txt', oldString: 'a', newString: 'b', all: true), 3);
    expect(await fs.readText('f.txt'), 'b b b');
  });

  test('glob matches by wildcard', () async {
    await fs.write('x/one.dart', text: '');
    await fs.write('x/two.txt', text: '');
    final hits = await fs.glob('x/*.dart');
    expect(hits, hasLength(1));
    expect(p.basename(hits.single), 'one.dart');
  });

  test('stat reports existence + kind', () async {
    await fs.write('p.txt', text: 'x');
    final s = await fs.stat('p.txt');
    expect(s.exists, isTrue);
    expect(s.isDirectory, isFalse);
    final missing = await fs.stat('nope.txt');
    expect(missing.exists, isFalse);
  });

  test('mkdir + move + remove', () async {
    await fs.mkdir('d');
    await fs.write('d/x.txt', text: 'x');
    await fs.move('d/x.txt', 'd/y.txt');
    expect((await fs.stat('d/y.txt')).exists, isTrue);
    expect((await fs.stat('d/x.txt')).exists, isFalse);
    await fs.remove('d', recursive: true);
    expect((await fs.stat('d')).exists, isFalse);
  });

  test('path escaping the root is rejected', () async {
    expect(() => fs.readText('../escape.txt'), throwsA(isA<DatastoreException>()));
    expect(() => fs.write('../../x', text: 'y'), throwsA(isA<DatastoreException>()));
  });

  test('registry family views + defaults', () {
    final reg = DatasourceRegistry()..register(fs);
    expect(reg.fsAdapters, hasLength(1));
    expect(reg.dbAdapters, isEmpty);
    expect(reg.defaultFs, same(fs));
    expect(reg.defaultDb, isNull);
  });

  test('policy: deny-by-default role + destructive needs commit', () {
    final policy = DatastorePolicy(allowedRoles: {'operator'});
    // unknown role denied
    expect(
      policy.evaluate(const DataRequest(
          namespace: 'fs', verb: 'read', safety: DataSafety.read, role: 'guest')),
      isA<PolicyDeny>(),
    );
    // permitted read allowed
    expect(
      policy.evaluate(const DataRequest(
          namespace: 'fs', verb: 'read', safety: DataSafety.read, role: 'operator')),
      isA<PolicyAllow>(),
    );
    // destructive gated to commit
    expect(
      policy.evaluate(const DataRequest(
          namespace: 'fs', verb: 'remove', safety: DataSafety.destructive, role: 'operator')),
      isA<PolicyNeedsCommit>(),
    );
  });
}
