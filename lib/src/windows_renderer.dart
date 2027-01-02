import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Only one request owns the WebView at a time. Keep draining both pipes
/// between replies, including when the caller has navigated away.
class WindowsRenderer {
  WindowsRenderer(
    this.executable, {
    this.idleTimeout = const Duration(minutes: 1),
    this.requestTimeout = const Duration(seconds: 30),
    this.arguments = const [],
  });
  final String executable;
  final List<String> arguments;
  final Duration idleTimeout;
  final Duration requestTimeout;
  Future<void> _queue = Future.value();
  _Worker? _worker;
  Timer? _idle;
  bool _singleUse = false;
  int? get workerPid => _worker?.process.pid;

  Future<Uint8List> render(String source, {bool dark = false}) {
    final next = _queue.then(
      (_) => _request(jsonEncode({'source': source, 'dark': dark})),
    );
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<Uint8List> _request(String request) async {
    _idle?.cancel();
    if (_worker?.ended == true) close();
    final reused = _worker != null;
    final worker = _worker ??= _Worker(
      await Process.start(executable, arguments),
    );
    Map<String, dynamic> response;
    try {
      final line = await worker
          .send(request, _singleUse)
          .timeout(requestTimeout);
      response = jsonDecode(line) as Map<String, dynamic>;
    } catch (error) {
      worker.process.kill();
      close();
      // Some Windows pipes stop delivering data until EOF. Retry once
      // using the original isolated transport, then stay in that mode.
      if (!_singleUse && (reused || error is TimeoutException)) {
        _singleUse = true;
        return _request(request);
      }
      if (error is TimeoutException) throw TimeoutException('图表渲染超时');
      rethrow;
    }
    if (_singleUse) {
      close();
    } else {
      _idle = Timer(idleTimeout, close);
    }
    if (response['error'] != null) {
      throw FormatException(response['error'].toString());
    }
    return base64Decode(response['data'] as String);
  }

  void close() {
    _idle?.cancel();
    _worker?.stop();
    _worker = null;
  }
}

class _Worker {
  _Worker(this.process) {
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final pending = _reply;
            if (pending != null && !pending.isCompleted) pending.complete(line);
          },
          onError: _fail,
          onDone: () =>
              _fail(const FormatException('预览进程已退出，请检查 WebView2 运行时。')),
        );
    process.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((
      text,
    ) {
      if (Platform.environment['BLOG_PREVIEW_DIAGNOSTICS'] == '1') {
        stderr.write(text);
      }
    }, onError: _fail);
    process.stdin.done.catchError(_fail);
  }

  final Process process;
  Completer<String>? _reply;
  bool ended = false;

  void _fail(Object error) {
    ended = true;
    final pending = _reply;
    if (pending != null && !pending.isCompleted) pending.completeError(error);
  }

  Future<String> send(String request, bool singleUse) {
    final reply = _reply = Completer<String>();
    process.stdin.add(utf8.encode('$request\n'));
    process.stdin
        .flush()
        .then<void>((_) async {
          if (singleUse) await process.stdin.close();
        })
        .catchError(_fail);
    return reply.future;
  }

  void stop() {
    unawaited(process.stdin.close().then<void>((_) {}, onError: (Object _) {}));
  }
}
