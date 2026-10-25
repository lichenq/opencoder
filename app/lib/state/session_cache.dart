import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../api/models.dart';

/// 会话消息本地缓存：每个会话一个 JSON 文件，存最近窗口的消息。
/// 弱网/无网下打开会话先渲染缓存，远端合并后回写。
class SessionCache {
  final Future<Directory> Function() resolveDir;

  SessionCache({Future<Directory> Function()? resolveDir})
      : resolveDir = resolveDir ?? _defaultDir;

  static Future<Directory> _defaultDir() async {
    final base = await getApplicationCacheDirectory();
    return Directory('${base.path}/session_cache');
  }

  Future<File> _file(String sessionId) async =>
      File('${(await resolveDir()).path}/$sessionId.json');

  /// 未命中或文件损坏返回 null，不影响主流程。
  Future<List<Message>?> load(String sessionId) async {
    try {
      final f = await _file(sessionId);
      if (!await f.exists()) return null;
      final raw = jsonDecode(await f.readAsString());
      final list = ((raw as Map)['messages'] as List?) ?? const [];
      return list
          .map((e) => Message.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String sessionId, List<Message> messages) async {
    try {
      final f = await _file(sessionId);
      await f.parent.create(recursive: true);
      final payload = {
        'version': 1,
        'messages': [for (final m in messages) _messageToJson(m)],
      };
      await f.writeAsString(jsonEncode(payload));
    } catch (_) {
      // 缓存写失败可容忍
    }
  }

  Future<void> delete(String sessionId) async {
    try {
      final f = await _file(sessionId);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Map<String, dynamic> _messageToJson(Message m) => {
        'id': m.id,
        'type': m.role,
        'time': {
          if (m.timeCreated != null) 'created': m.timeCreated,
          if (m.timeCompleted != null) 'completed': m.timeCompleted,
        },
        'content': [for (final p in m.parts) _partToJson(p)],
      };

  /// 字段与 Message.fromJson / v2 content 结构的读取键一一对应，保证往返无损。
  Map<String, dynamic> _partToJson(Part p) {
    if (p.type == 'tool') {
      return {
        'id': p.id,
        'type': 'tool',
        'name': p.toolName,
        'state': {
          'status': partStateName(p.state),
          if (p.inputPreview != null) 'input': p.inputPreview,
          if (p.output != null)
            'content': [
              {'type': 'text', 'text': p.output}
            ],
        },
      };
    }
    return {
      'id': p.id,
      'type': p.type,
      if (p.text != null) 'text': p.text,
      'state': {'status': partStateName(p.state)},
      if (p.mime != null) 'mime': p.mime,
      if (p.filename != null) 'name': p.filename,
      if (p.url != null) 'data': p.url,
    };
  }
}
