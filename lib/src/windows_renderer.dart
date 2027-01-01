import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Serializes WebView2 snapshots. Idle helpers exit on EOF or after one minute.
class WindowsRenderer {
  WindowsRenderer(this.executable);
  final String executable;
  Process? _worker;
  StreamIterator<String>? _lines;
  Future<void> _queue = Future.value();
  Timer? _idle;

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
    _idle?.cancel();
    if (_worker == null) {
      final process = await Process.start(executable, const []);
      _worker = process;
      if (Platform.environment["BLOG_PREVIEW_DIAGNOSTICS"] == "1") {
        process.stderr.transform(utf8.decoder).listen(stderr.write);
      } else {
        unawaited(process.stderr.drain<void>());
      }
      _lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
    }
    final worker = _worker!;
    final lines = _lines!;
    Map<String, dynamic> response;
    try {
      worker.stdin.add(
        utf8.encode(
          '${jsonEncode({'source': source, 'svg': svg, 'dark': dark})}\n',
        ),
      );
      if (!await lines.moveNext().timeout(const Duration(seconds: 30))) {
        throw const FormatException('预览进程已退出，请检查 WebView2 运行时。');
      }
      response = jsonDecode(lines.current) as Map<String, dynamic>;
    } catch (_) {
      close();
      worker.kill();
      rethrow;
    }
    _idle = Timer(const Duration(minutes: 1), close);
    if (response['error'] != null) {
      throw FormatException(response['error'] as String);
    }
    return base64Decode(response['data'] as String);
  }

  void close() {
    _idle?.cancel();
    final process = _worker;
    if (process == null) return;
    _worker = null;
    unawaited(process.stdin.close().catchError((Object _) {}));
    unawaited(_lines!.cancel());
    _lines = null;
  }
}
