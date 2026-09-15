import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class ApiClient {
  final String baseUrl;
  final http.Client _http;
  final Duration timeout;

  /// 响应体下载单独放宽：大会话 body 可达十几 MB，弱网下
  /// 不能用连接超时（10s）去卡整个 body 的传输。
  static const _bodyTimeout = Duration(seconds: 120);

  ApiClient(this.baseUrl,
      {http.Client? httpClient, this.timeout = const Duration(seconds: 10)})
      : _http = httpClient ?? http.Client();

  Future<http.Response> _req(String method, String path,
      {Object? body, Duration? timeout}) async {
    var attempt = 0;
    while (true) {
      try {
        return await _send(method, path, body: body, timeout: timeout);
      } on ApiException {
        rethrow;
      } on TimeoutException {
        if (method != 'GET' || attempt >= 1) throw ApiException('请求超时');
      } on http.ClientException {
        if (method != 'GET' || attempt >= 1) throw ApiException('连接失败');
      }
      attempt++;
    }
  }

  Future<http.Response> _send(String method, String path,
      {Object? body, Duration? timeout}) async {
    final t = timeout ?? this.timeout;
    final uri = Uri.parse('$baseUrl$path');
    final headers = {'Content-Type': 'application/json'};
    final req = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) req.body = body is String ? body : jsonEncode(body);
    final streamed = await _http.send(req).timeout(t);
    final resp =
        await http.Response.fromStream(streamed).timeout(timeout ?? _bodyTimeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException('HTTP ${resp.statusCode}');
    }
    return resp;
  }

  Future<dynamic> _json(String method, String path,
      {Object? body, Duration? timeout}) async {
    final resp = await _req(method, path, body: body, timeout: timeout);
    if (resp.body.isEmpty) return null;
    return jsonDecode(resp.body);
  }

  Future<void> health() async {
    try {
      await _req('GET', '/global/health');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('连接失败：$e');
    }
  }

  Future<List<Session>> listSessions() async {
    final d = await _json('GET', '/session');
    return (d as List).map((e) => Session.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Session> createSession({String? title}) async {
    final d = await _json('POST', '/session', body: title == null ? {} : {'title': title});
    return Session.fromJson(d as Map<String, dynamic>);
  }

  Future<void> deleteSession(String id) async {
    await _json('DELETE', '/session/$id');
  }

  Future<List<Message>> sessionMessages(String id, {int? limit}) async {
    final q = limit == null ? '' : '?limit=$limit';
    final d = await _json('GET', '/session/$id/message$q');
    return (d as List).map((e) => Message.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> sendPrompt(String sessionId, String text,
      {String? agent,
      String? modelID,
      String? modelProvider,
      PendingAttachment? attachment}) async {
    final parts = <Map<String, dynamic>>[
      if (attachment != null)
        {
          'type': 'file',
          'mime': attachment.mime,
          'filename': attachment.filename,
          'url': attachment.dataUrl,
        },
      if (text.isNotEmpty) {'type': 'text', 'text': text},
    ];
    final body = <String, dynamic>{'parts': parts};
    if (agent != null) body['agent'] = agent;
    if (modelID != null) {
      body['model'] = {
        'providerID': modelProvider ?? '',
        'modelID': modelID,
      };
    }
    await _json('POST', '/session/$sessionId/prompt_async',
        body: body,
        timeout: attachment != null ? const Duration(seconds: 60) : null);
  }

  Future<void> abort(String sessionId) async {
    await _json('POST', '/session/$sessionId/abort');
  }

  Future<void> replyPermission(
      String sessionId, String permissionId, PermissionResponse response) async {
    await _json('POST', '/session/$sessionId/permissions/$permissionId',
        body: {'response': permissionResponseName(response)});
  }

  Future<void> replyQuestion(
      String sessionId, String requestId, List<List<String>> answers) async {
    await _json('POST', '/question/$requestId/reply',
        body: {'answers': answers});
  }

  Future<void> rejectQuestion(String sessionId, String requestId) async {
    await _json('POST', '/question/$requestId/reject');
  }

  Future<List<QuestionRequest>> listPendingQuestions() async {
    final d = await _json('GET', '/question');
    return (d as List)
        .map((e) => QuestionRequest.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<AgentInfo>> listAgents() async {
    final d = await _json('GET', '/agent');
    return (d as List).map((e) => AgentInfo.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<ProviderInfo>> listProviders() async {
    final d = await _json('GET', '/config/providers');
    return ((d as Map)['providers'] as List)
        .map((e) => ProviderInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
