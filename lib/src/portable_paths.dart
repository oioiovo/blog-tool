import 'dart:convert';

final _device = RegExp(
  r'^(con|prn|aux|nul|conin\$|conout\$|com[1-9¹²³]|lpt[1-9¹²³]) *(\.|$)',
  caseSensitive: false,
);
final _illegal = RegExp(r'[<>:"/\\|?*\x00-\x1f]');

/// Git tree paths use / on every host. Check directory spellings too.
void checkPortablePaths(Iterable<String> paths) {
  final seen = <String, String>{};
  for (final path in paths) {
    var prefix = '';
    for (final part in path.split('/')) {
      if (part.isEmpty ||
          _device.hasMatch(part) ||
          _illegal.hasMatch(part) ||
          part.endsWith('.') ||
          part.endsWith(' ')) {
        throw FormatException('路径不兼容 Windows，请重命名：$path');
      }
      if (utf8.encode(part).length > 255 || path.length >= 260) {
        throw FormatException('文件名或相对路径过长，请缩短：$path');
      }
      prefix = prefix.isEmpty ? part : '$prefix/$part';
      final previous = seen.putIfAbsent(prefix.toLowerCase(), () => prefix);
      if (previous != prefix) {
        throw FormatException('路径大小写冲突：$previous 与 $prefix');
      }
    }
  }
}

/// Leave room for the repository root, extension and collision suffix.
String imageStem(String stem) {
  final clean = stem
      .replaceAll(_illegal, '_')
      .replaceAll(RegExp(r'[. ]+$'), '');
  final short = String.fromCharCodes(clean.runes.take(60));
  if (short.isEmpty) return 'image';
  return _device.hasMatch(short) ? '_$short' : short;
}
