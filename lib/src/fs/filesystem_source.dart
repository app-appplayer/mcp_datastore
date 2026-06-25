/// Built-in filesystem datasource over `dart:io`, jailed to a single root.
///
/// Every path — relative or absolute — resolves under [root]; anything that
/// escapes raises [DatastoreException]. Portable: works on any host with a
/// filesystem (desktop, mobile sandbox), unlike the desktop-only process
/// driver in `mcp_io`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../source/datasource.dart';

class FilesystemSource extends FsAdapter {
  FilesystemSource({required this.id, required String root})
      : _root = p.normalize(p.absolute(root));

  @override
  final String id;

  final String _root;

  /// The jailed root (absolute, normalized).
  String get root => _root;

  /// Resolve [path] under [_root]; reject escapes.
  String _resolve(String path) {
    final abs =
        p.normalize(p.isAbsolute(path) ? path : p.join(_root, path));
    if (abs != _root && !p.isWithin(_root, abs)) {
      throw DatastoreException('path escapes allowed root: $path');
    }
    return abs;
  }

  @override
  Future<void> open() async {
    await Directory(_root).create(recursive: true);
  }

  @override
  Future<void> close() async {}

  @override
  Future<String> readText(String path) => File(_resolve(path)).readAsString();

  @override
  Future<List<int>> readBytes(String path) =>
      File(_resolve(path)).readAsBytes();

  @override
  Future<void> write(String path,
      {String? text, List<int>? bytes, bool createParents = true}) async {
    final file = File(_resolve(path));
    if (createParents) {
      await file.parent.create(recursive: true);
    }
    if (bytes != null) {
      await file.writeAsBytes(bytes);
    } else {
      await file.writeAsString(text ?? '');
    }
  }

  @override
  Future<List<FsEntry>> list(String path, {bool recursive = false}) async {
    final dir = Directory(_resolve(path));
    final out = <FsEntry>[];
    await for (final entity in dir.list(recursive: recursive)) {
      final st = await entity.stat();
      final isDir = st.type == FileSystemEntityType.directory;
      out.add(FsEntry(
        name: p.basename(entity.path),
        path: entity.path,
        isDirectory: isDir,
        size: st.type == FileSystemEntityType.file ? st.size : null,
      ));
    }
    return out;
  }

  @override
  Future<List<String>> glob(String pattern) async {
    final re = _globToRegExp(pattern);
    final base = Directory(_root);
    if (!base.existsSync()) return const <String>[];
    final out = <String>[];
    await for (final entity in base.list(recursive: true)) {
      final rel = p.relative(entity.path, from: _root);
      if (re.hasMatch(rel)) out.add(entity.path);
    }
    return out;
  }

  @override
  Future<FsStat> stat(String path) async {
    final abs = _resolve(path);
    final type = await FileSystemEntity.type(abs);
    if (type == FileSystemEntityType.notFound) {
      return FsStat(path: abs, exists: false, isDirectory: false);
    }
    final st = await FileStat.stat(abs);
    return FsStat(
      path: abs,
      exists: true,
      isDirectory: type == FileSystemEntityType.directory,
      size: st.size,
      modified: st.modified,
    );
  }

  @override
  Future<int> edit(String path,
      {required String oldString,
      required String newString,
      bool all = false}) async {
    final file = File(_resolve(path));
    final content = await file.readAsString();
    int count;
    String result;
    if (all) {
      count = oldString.isEmpty ? 0 : oldString.allMatches(content).length;
      result = content.replaceAll(oldString, newString);
    } else {
      final idx = content.indexOf(oldString);
      if (idx < 0) {
        count = 0;
        result = content;
      } else {
        count = 1;
        result = content.replaceFirst(oldString, newString);
      }
    }
    if (count > 0) await file.writeAsString(result);
    return count;
  }

  @override
  Future<void> mkdir(String path, {bool recursive = true}) =>
      Directory(_resolve(path)).create(recursive: recursive);

  @override
  Future<void> move(String from, String to) async {
    final src = _resolve(from);
    final dst = _resolve(to);
    final type = await FileSystemEntity.type(src);
    if (type == FileSystemEntityType.directory) {
      await Directory(src).rename(dst);
    } else {
      await File(src).rename(dst);
    }
  }

  @override
  Future<void> remove(String path, {bool recursive = false}) async {
    final abs = _resolve(path);
    final type = await FileSystemEntity.type(abs);
    if (type == FileSystemEntityType.directory) {
      await Directory(abs).delete(recursive: recursive);
    } else if (type != FileSystemEntityType.notFound) {
      await File(abs).delete();
    }
  }

  /// Translate a glob (`*`, `**`, `?`) to an anchored [RegExp] over
  /// `/`-separated relative paths.
  static RegExp _globToRegExp(String glob) {
    final sb = StringBuffer('^');
    for (var i = 0; i < glob.length; i++) {
      final c = glob[i];
      if (c == '*') {
        if (i + 1 < glob.length && glob[i + 1] == '*') {
          sb.write('.*');
          i++;
        } else {
          sb.write('[^/]*');
        }
      } else if (c == '?') {
        sb.write('[^/]');
      } else if (r'.+()[]{}^$|\'.contains(c)) {
        sb.write('\\$c');
      } else {
        sb.write(c);
      }
    }
    sb.write(r'$');
    return RegExp(sb.toString());
  }
}
