import 'dart:io';
import 'dart:ui' as ui;

import 'package:blog_admin/src/local_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('SVG 缩略图及放大预览直接绘制双色矢量图，不请求原生渲染器', (tester) async {
    final dir = Directory.systemTemp.createTempSync('blog-svg');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/图 示.SVG')
      ..writeAsStringSync(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 60">'
        '<rect width="60" height="60" fill="red"/>'
        '<rect x="60" width="60" height="60" fill="blue"/></svg>',
      );
    const channel = MethodChannel('blog_admin/mermaid');
    final messenger = tester.binding.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final thumb = GlobalKey(), full = GlobalKey();
    Widget picture(GlobalKey key, bool thumbnail) => Center(
      child: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: thumbnail ? 60 : 240,
          height: thumbnail ? 30 : 120,
          child: LocalImage(
            file.path,
            thumbnail: thumbnail,
            error: const Text('加载失败'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZoomableImage(
            picture(thumb, true),
            expanded: picture(full, false),
          ),
        ),
      ),
    );
    Future<void> verify(GlobalKey key) async {
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final ok = await tester.runAsync(() async {
          final image = await boundary.toImage();
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final red = data.getUint32(
            (image.width * image.height ~/ 2 + image.width ~/ 4) * 4,
          );
          final blue = data.getUint32(
            (image.width * image.height ~/ 2 + 3 * image.width ~/ 4) * 4,
          );
          image.dispose();
          if (red == 0xff0000ff && blue == 0x0000ffff) return true;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return false;
        });
        if (ok == true) return;
      }
      fail('SVG 未绘制预期的红蓝色块');
    }

    await verify(thumb);
    await tester.tap(find.byKey(thumb));
    await tester.pumpAndSettle();
    await verify(full);
    expect(calls, 0);
  });
}
