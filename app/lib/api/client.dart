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

/// opencode v2 server 客户端。
/// - API 前缀 /api；响应统一 {data} 包装（/api/info 除外）。
/// - v2 强制 Basic Auth，通过 [authHeader] 注入。
class ApiClient {
  final String baseUrl;
  final String authHeader;
  final http.Client _http;
  final Duration timeout;

  /// 响应体下载单独放宽：大会话 body 可达十几 MB，弱网下
  /// 不能用连接超时（10s）去卡整个 body 的传输。
  static const _bodyTimeout = Duration(seconds: 120);

  static const _api = '/api';

  ApiClient(this.baseUrl,
      {http.Client? httpClient,
      this.timeout = const Duration(seconds: 10),
      this.authHeader = ''})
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
    final uri = Uri.parse('$baseUrl$_api$path');
    final headers = {'Content-Type': 'application/json'};
    if (authHeader.isNotEmpty) headers['Authorization'] = authHeader;
    final req = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) req.body = body is String ? body : jsonEncode(body);
    final streamed = await _http.send(req).timeout(t);
    final resp =
        await http.Response.fromStream(streamed).timeout(timeout ?? _bodyTimeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException(switch (resp.statusCode) {
        401 => '认证失败：请检查连接密码',
        404 => '服务接口不匹配：请确认电脑端 opencode 为 v2 版本',
        _ => 'HTTP ${resp.statusCode}',
      });
    }
    return resp;
  }

  Future<dynamic> _json(String method, String path,
      {Object? body, Duration? timeout}) async {
    final resp = await _req(method, path, body: body, timeout: timeout);
    if (resp.body.isEmpty) return null;
    return jsonDecode(resp.body);
  }

  /// 解开 v2 统一的 {data} 包装。
  dynamic _unwrap(dynamic d) =>
      d is Map && d.containsKey('data') ? d['data'] : d;

  Future<void> health() async {
    try {
      await _req('GET', '/info');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('连接失败：$e');
    }
  }

  Future<List<Session>> listSessions() async {
    final d = await _json('GET', '/session');
    final list = _unwrap(d) as List? ?? const [];
    return list.map((e) => Session.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Session> createSession({String? title}) async {
    final d = await _json('POST', '/session', body: title == null ? {} : {'title': title});
    return Session.fromJson(_unwrap(d) as Map<String, dynamic>);
  }

  Future<void> deleteSession(String id) async {
    await _json('DELETE', '/session/$id');
  }

  Future<List<Message>> sessionMessages(String id, {int? limit}) async {
    final q = limit == null ? '' : '?limit=$limit';
    final d = await _json('GET', '/session/$id/message$q');
    final list = _unwrap(d) as List? ?? const [];
    return list.map((e) => Message.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> setSessionModel(
      String sessionId, String providerID, String modelID) async {
    await _req('POST', '/session/$sessionId/model',
        body: {'model': {'providerID': providerID, 'id': modelID}});
  }

  Future<void> setSessionAgent(String sessionId, String agent) async {
    await _req('POST', '/session/$sessionId/agent', body: {'agent': agent});
  }

  /// v2 prompt 返回创建的 user 消息，用于本地立即渲染用户气泡。
  Future<Message?> sendPrompt(String sessionId, String text,
      {PendingAttachment? attachment}) async {
    final body = <String, dynamic>{
      'text': text,
      if (attachment != null)
        'files': [
          {
            'uri': attachment.dataUrl,
            'name': attachment.filename,
            'description': attachment.filename,
          }
        ],
    };
    final d = await _json('POST', '/session/$sessionId/prompt',
        body: body,
        timeout: attachment != null ? const Duration(seconds: 60) : null);
    if (d is! Map) return null;
    final data = d.containsKey('data') ? d['data'] : d;
    if (data is! Map || data['id'] == null) return null;
    final mid = data['id'] as String;
    final time = data['time'];
    return Message(
      id: mid,
      role: 'user',
      timeCreated: time is Map ? (time['created'] as num?)?.toInt() : null,
      parts: [
        Part(
            id: '$mid-0',
            type: 'text',
            messageID: mid,
            text: text,
            state: PartState.completed),
      ],
    );
  }

  Future<void> abort(String sessionId) async {
    await _json('POST', '/session/$sessionId/interrupt');
  }

  Future<void> replyPermission(
      String sessionId, String permissionId, PermissionResponse response) async {
    await _json('POST', '/session/$sessionId/permission/$permissionId/reply',
        body: {'decision': permissionResponseName(response)});
  }

  /// v2.1.4：question 工具的待答表单（form 机制）。
  Future<List<FormDetail>> listForms(String sessionId) async {
    final d = await _json('GET', '/session/$sessionId/form');
    final list = _unwrap(d) as List? ?? const [];
    return list
        .map((e) => FormDetail.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> replyForm(
      String sessionId, String formId, Map<String, dynamic> answer) async {
    await _json('POST', '/session/$sessionId/form/$formId/reply',
        body: {'answer': answer});
  }

  Future<void> cancelForm(String sessionId, String formId,
      {String? message}) async {
    final q = message == null || message.isEmpty
        ? ''
        : '?message=${Uri.encodeComponent(message)}';
    await _json('DELETE', '/session/$sessionId/form/$formId$q');
  }

  Future<List<AgentInfo>> listAgents() async {
    final d = await _json('GET', '/agent');
    final list = _unwrap(d) as List? ?? const [];
    return list
        .map((e) => e as Map<String, dynamic>)
        .where((a) => a['hidden'] != true)
        .map((a) => AgentInfo(
              name: a['id'] as String? ?? '',
              description: a['description'] as String? ?? '',
            ))
        .toList();
  }

  /// v2 /api/model 返回扁平模型列表，按 providerID 分组还原 v1 结构。
  Future<List<ProviderInfo>> listProviders() async {
    final d = await _json('GET', '/model');
    final list = _unwrap(d) as List? ?? const [];
    final byProvider = <String, List<String>>{};
    for (final e in list) {
      final m = e as Map<String, dynamic>;
      final pid = m['providerID'] as String? ?? '';
      if (pid.isEmpty) continue;
      final mid = (m['modelID'] ?? m['id']) as String? ?? '';
      if (mid.isEmpty) continue;
      byProvider.putIfAbsent(pid, () => []).add(mid);
    }
    return byProvider.entries
        .map((e) => ProviderInfo(id: e.key, models: e.value))
        .toList();
  }
}
