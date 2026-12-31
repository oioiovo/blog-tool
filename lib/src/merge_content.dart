import 'dart:convert';

const _missing = Object();

bool _same(Object? a, Object? b) =>
    identical(a, b) ||
    (!identical(a, _missing) &&
        !identical(b, _missing) &&
        jsonEncode(a) == jsonEncode(b));

Object? _combine(Object? base, Object? local, Object? remote) {
  if (_same(local, remote) || _same(base, remote)) return local;
  if (_same(base, local)) return remote;
  if (base is Map && local is Map && remote is Map) {
    Object? field(Map map, dynamic key) =>
        map.containsKey(key) ? map[key] : _missing;
    final result = <String, dynamic>{};
    for (final key in {...local.keys, ...remote.keys, ...base.keys}) {
      final v = _combine(
        field(base, key),
        field(local, key),
        field(remote, key),
      );
      if (!identical(v, _missing)) result[key as String] = v;
    }
    return result;
  }
  if (base is List && local is List && remote is List) {
    for (final key in ['id', 'href', 'group']) {
      if ([base, local, remote].every(
        (list) =>
            list.every(
              (e) => e is Map && e[key] is String && e[key].isNotEmpty,
            ) &&
            list.map((e) => e[key]).toSet().length == list.length,
      )) {
        Map byKey(List list) => {for (final row in list) row[key]: row};
        return (_combine(byKey(base), byKey(local), byKey(remote)) as Map)
            .values
            .toList();
      }
    }
  }
  throw const FormatException('需要人工合并');
}

// 保留 front matter 的原始引号。遇到多行 YAML 或不支持的字段时交给用户。
Map _post(String text) {
  final match = RegExp(
    r'^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)',
  ).firstMatch(text);
  if (match == null) throw const FormatException();
  final meta = <String, String>{};
  for (final line in const LineSplitter().convert(match[1]!)) {
    final key = RegExp(r'^([\w-]+):').firstMatch(line)?[1];
    if (key == null || meta.containsKey(key)) throw const FormatException();
    meta[key] = line;
  }
  return {'meta': meta, 'body': text.substring(match.end)};
}

String? mergeContent(String path, String? base, String? local, String? remote) {
  if (base == null || local == null || remote == null) return null;
  try {
    if (path.endsWith('.json')) {
      return '${const JsonEncoder.withIndent('  ').convert(_combine(jsonDecode(base), jsonDecode(local), jsonDecode(remote)))}\n';
    }
    if (path.endsWith('.md')) {
      final result = _combine(_post(base), _post(local), _post(remote)) as Map;
      return '---\n${(result['meta'] as Map).values.join('\n')}\n---\n${result['body']}';
    }
  } on FormatException {
    return null;
  }
  return null;
}
