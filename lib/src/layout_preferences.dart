import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// 仅存放在应用数据目录。窄窗口的抽屉布局不修改桌面偏好。
class LayoutPreferences {
  LayoutPreferences(Directory? drafts)
    : _file = drafts == null
          ? null
          : File(p.join(drafts.parent.path, 'layout.json')) {
    final file = _file;
    if (file == null || !file.existsSync()) return;
    try {
      final data = jsonDecode(file.readAsStringSync());
      if (data is! Map) return;
      final width = data['width'];
      if (width is num && width.isFinite) {
        preferredWidth = width.toDouble().clamp(minWidth, maxWidth);
      }
      collapsed = data['collapsed'] == true;
      imagesOpen = data['imagesOpen'] == true;
      final imageFolders = data['openImageFolders'];
      if (imageFolders is List) {
        openImageFolders.addAll(imageFolders.whereType<String>());
      }
      final folders = data['closedFolders'];
      if (folders is List) closedFolders.addAll(folders.whereType<String>());
    } on FormatException {
      // 忽略无效的本机设置。
    } on FileSystemException {
      // 默认布局仍可使用。
    }
  }

  final File? _file;
  static const minWidth = 244.0, maxWidth = 520.0;
  double? preferredWidth;
  bool collapsed = false, imagesOpen = false;
  final openImageFolders = <String>{};
  final closedFolders = <String>{};

  // 给正文编辑区至少保留 460 个逻辑像素。
  double _available(double windowWidth) =>
      (windowWidth - 460).clamp(minWidth, maxWidth);

  void resize(double windowWidth, double width) {
    preferredWidth = width.clamp(minWidth, _available(windowWidth));
  }

  double widthFor(double windowWidth) {
    return (preferredWidth ?? (windowWidth < 1000 ? 250.0 : 272.0)).clamp(
      minWidth,
      _available(windowWidth),
    );
  }

  void save() {
    final file = _file;
    if (file == null) return;
    file.parent.createSync(recursive: true);
    final temp = File('${file.path}.tmp');
    temp.writeAsStringSync(
      jsonEncode({
        'width': preferredWidth,
        'collapsed': collapsed,
        'imagesOpen': imagesOpen,
        'openImageFolders': openImageFolders.toList()..sort(),
        'closedFolders': closedFolders.toList()..sort(),
      }),
    );
    temp.renameSync(file.path);
  }
}
