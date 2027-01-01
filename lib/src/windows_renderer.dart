import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Serialize jobs to bound WebView memory. Each child reads one complete request
/// through EOF, so a blocked Windows pipe cannot stall later diagrams.
class WindowsRenderer {
  WindowsRenderer(this.executable);
  final String executable;
  Future<void> _queue = Future.value();

  Future<Uint8List> render(
    String source, {
    bool svg = false,
    bool dark = false,
  }) {
    final next = _queue.then((_) => _request(source, svg, dark));
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<Uint8List> _request(String source, bool svg, bool dark) async {
    final process = await Process.start(executable, const []);
    final timer = Timer(const Duration(seconds: 30), () => process.kill());
    try {
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      process.stdin.writeln(
        jsonEncode({'source': source, 'svg': svg, 'dark': dark}),
      );
      await process.stdin.close();
      final status = await process.exitCode;
      final reply = await output;
      final diagnostics = await errors;
      if (diagnostics.isNotEmpty &&
          Platform.environment['BLOG_PREVIEW_DIAGNOSTICS'] == '1') {
        stderr.write(diagnostics);
      }
      if (!timer.isActive) throw TimeoutException('图表渲染超时');
      if (status != 0 || reply.trim().isEmpty) {
        throw const FormatException('预览进程已退出，请检查 WebView2 运行时。');
      }
      final response = jsonDecode(reply) as Map<String, dynamic>;
      if (response['error'] != null) {
        throw FormatException(response['error'] as String);
      }
      return base64Decode(response['data'] as String);
    } finally {
      timer.cancel();
    }
  }
}
