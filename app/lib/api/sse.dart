import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'client.dart';
import 'models.dart';

List<ServerEvent> parseSseEvents(String chunk) {
  final events = <ServerEvent>[];
  final dataLines = <String>[];
  var firstData = true;

  void flush() {
    if (dataLines.isEmpty) return;
    final raw = dataLines.join('').trim();
    dataLines.clear();
    if (raw.isEmpty) return;
    try {
      events.add(ServerEvent.fromJson(jsonDecode(raw) as Map<String, dynamic>));
    } catch (_) {
      // 坏 JSON 行跳过，不中断流
    }
  }

  for (final line in chunk.split('\n')) {
    if (line.isEmpty) {
      flush();
      continue;
    }
    if (line.startsWith(':')) continue;
    if (line.startsWith('data:')) {
      final value = line.substring(5);
      if (value.startsWith(' ') && !firstData) {
        dataLines.add(value.substring(1));
      } else {
        firstData = false;
        dataLines.add(value.startsWith(' ') ? value.substring(1) : value);
      }
    }
  }
  flush();
  return events;
}

class SseClient {
  final String baseUrl;
  final String authHeader;
  final void Function(ServerEvent) onEvent;
  final void Function()? onReconnect;
  final http.Client _http;
  bool _stopped = false;
  bool _running = false;
  bool _active = false;
  int _attempt = 0;
  Timer? _timer;
  StreamSubscription<String>? _sub;
  String _buffer = '';

  SseClient(this.baseUrl,
      {required this.onEvent,
      this.onReconnect,
      this.authHeader = '',
      http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  bool get running => _running;

  void start() {
    _stopped = false;
    _running = true;
    _connect();
  }

  Future<void> _connect() async {
    if (_stopped || !_running || _active) return;
    _active = true;
    try {
      final req = http.Request('GET', Uri.parse('$baseUrl/api/event'));
      if (authHeader.isNotEmpty) req.headers['Authorization'] = authHeader;
      final resp = await _http.send(req);
      if (resp.statusCode != 200) {
        throw ApiException('SSE HTTP ${resp.statusCode}');
      }
      _attempt = 0;
      _sub = resp.stream.transform(utf8.decoder).listen(
        (text) {
          _buffer += text;
          var idx = _buffer.indexOf('\n\n');
          while (idx >= 0) {
            final frame = _buffer.substring(0, idx + 2);
            _buffer = _buffer.substring(idx + 2);
            for (final e in parseSseEvents(frame)) {
              onEvent(e);
            }
            idx = _buffer.indexOf('\n\n');
          }
        },
        onDone: _onDisconnect,
        onError: (Object _) => _onDisconnect(),
        cancelOnError: true,
      );
    } catch (_) {
      _onDisconnect();
    }
  }

  void _onDisconnect() {
    _active = false;
    _sub = null;
    _buffer = '';
    if (_stopped || !_running) return;
    onReconnect?.call();
    final delay = _backoffSeconds(_attempt++);
    _timer = Timer(Duration(seconds: delay), _connect);
  }

  static int _backoffSeconds(int attempt) {
    var s = 1;
    for (var i = 0; i < attempt; i++) {
      s *= 2;
      if (s >= 30) return 30;
    }
    return s;
  }

  void stop() {
    _stopped = true;
    _running = false;
    _timer?.cancel();
    _timer = null;
    _sub?.cancel();
    _sub = null;
  }
}
