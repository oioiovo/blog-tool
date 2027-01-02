// Run with the Dart SDK on both hosts. Echo using real pipes and large frames.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:blog_admin/src/windows_renderer.dart';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty) {
    final lines = stdin.transform(utf8.decoder).transform(const LineSplitter());
    String? delayed;
    await for (final line in lines) {
      final request = jsonDecode(line);
      final source = request['source'] as String;
      if (source == 'exit') exit(1);
      if (source == 'invalid') {
        stdout.writeln('{"error":"invalid"}');
        continue;
      }
      final reply = jsonEncode({
        'data': base64Encode(utf8.encode('$source:${request["dark"]}')),
      });
      if (source == 'eof') {
        // Emulate a pipe that delivers the reply only on EOF.
        delayed = reply;
        continue;
      }
      stdout.writeln(reply);
    }
    if (delayed != null) stdout.writeln(delayed);
    return;
  }
  final r = WindowsRenderer(
    Platform.resolvedExecutable,
    arguments: [Platform.script.toFilePath(), 'echo'],
    idleTimeout: const Duration(milliseconds: 700),
    requestTimeout: const Duration(seconds: 4),
  );
  try {
    await r.render('warm');
    final worker = r.workerPid;
    final batch = [for (var i = 0; i < 8; i++) '图$i\n${'a' * 100000}'];
    final results = await Future.wait([
      for (final source in batch) r.render(source, dark: true),
    ]);
    for (var i = 0; i < batch.length; i++) {
      if (utf8.decode(results[i]) != '${batch[i]}:true') {
        throw StateError('Wrong response $i');
      }
    }
    try {
      await r.render('invalid');
      throw StateError('Expected error');
    } on FormatException catch (e) {
      if (e.message != 'invalid') rethrow;
    }
    await r.render('recover');
    if (worker == null || worker != r.workerPid) {
      throw StateError('Worker changed');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (r.workerPid != null) throw StateError('Idle worker retained');
    try {
      await r.render('exit');
      throw StateError('Expected exit');
    } on FormatException catch (_) {}
    if (utf8.decode(await r.render('eof')) != 'eof:false') {
      throw StateError('Retry failed');
    }
    if (utf8.decode(await r.render('next')) != 'next:false') {
      throw StateError('Queue stalled');
    }
    stdout.writeln('Renderer transport OK');
  } finally {
    r.close();
  }
}
