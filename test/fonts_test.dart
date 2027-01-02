import 'package:blog_admin/src/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('明暗主题、正文和编辑器均优先使用内置字体', () {
    for (final brightness in Brightness.values) {
      final theme = buildTheme(brightness: brightness);
      for (final style in [
        theme.textTheme.bodyMedium!,
        theme.textTheme.titleLarge!,
        sans(),
      ]) {
        expect(style.fontFamily, 'Geist');
        expect(style.fontFamilyFallback, ['Noto Sans SC']);
      }
    }
    expect(mono().fontFamily, 'JetBrains Mono');
    expect(mono().fontFamilyFallback, ['Noto Sans SC']);
  });
  test('字体和许可证可离线读取', () async {
    for (final name in ['Geist', 'JetBrainsMono', 'NotoSansSC']) {
      final font = await rootBundle.load('assets/fonts/$name.ttf');
      expect(font.getUint32(0), 0x00010000);
      final license = await rootBundle.loadString('assets/fonts/$name-OFL.txt');
      expect(license, contains('SIL Open Font License'));
    }
  });
}
