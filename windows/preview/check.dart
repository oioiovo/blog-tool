import 'dart:io';

import '../../lib/src/windows_renderer.dart';

// Exercise the same Dart transport and native WebView2 process used by the app.
Future<void> main(List<String> args) async {
  final renderer = WindowsRenderer(args.single);
  try {
    final light = renderer.render('flowchart LR\nA[中文] --> B');
    final dark = renderer.render(
      'sequenceDiagram\nAlice->>Bob: Hello',
      dark: true,
    );
    await File('light.png').writeAsBytes(await light);
    final pid = renderer.workerPid;
    await File('dark.png').writeAsBytes(await dark);
    try {
      await renderer.render('flowchart LR\nA --> [');
      throw StateError('Malformed diagram unexpectedly rendered');
    } on FormatException catch (e) {
      print(
        'Invalid chart rejected: ${e.message.toString().split('\n').first}',
      );
    }
    await File(
      'recovered.png',
    ).writeAsBytes(await renderer.render('flowchart TB\nFirst --> Second'));

    for (var i = 0; i < 5; i++) {
      final bytes = await renderer.render(
        'flowchart LR\nA[中文 $i] --> B',
        dark: i.isOdd,
      );
      if (bytes.length < 8 || bytes[0] != 137 || bytes[1] != 80) {
        throw StateError('Invalid PNG');
      }
    }
    if (pid == null || renderer.workerPid != pid) {
      throw StateError('WebView2 worker was not reused');
    }
  } finally {
    renderer.close();
  }
}
