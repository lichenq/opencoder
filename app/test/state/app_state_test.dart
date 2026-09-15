import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/api/sse.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/state/app_state.dart';
import 'package:opencoder/state/session_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> makeState(
    {MockClient? api, MockClient? sse, SessionCache? cache}) async {
  SharedPreferences.setMockInitialValues({});
  final a = api ?? MockClient((req) async => http.Response('[]', 200));
  final s = sse ?? MockClient((req) async {
    return http.Response('', 200);
  });
  return AppState(
    store: ConfigStore(),
    clientFactory: (c) => ApiClient(c.baseUrl, httpClient: a),
    sseFactory: (base, onEvent, {onReconnect}) => SseClient(base, onEvent: onEvent, onReconnect: onReconnect, httpClient: s),
    cache: cache,
  );
}

SessionCache tempCache() {
  Directory? dir;
  return SessionCache(resolveDir: () async {
    dir ??= await Directory.systemTemp.createTemp('opencoder_cache_test');
    return dir!;
  });
}

void main() {
  test('load 后 config 为空则未连接', () async {
    final s = await makeState();
    await s.load();
    expect(s.connected, isFalse);
  });

  test('connect 成功：health->sessions->sse', () async {
    var sseStarted = false;
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session') {
        return http.Response('[{"id":"ses_1","title":"t","agent":"build"}]', 200);
      }
      return http.Response('[]', 200);
    });
    final sse = MockClient((req) async {
      sseStarted = req.url.path == '/event';
      return http.Response('', 200);
    });
    final s = await makeState(api: api, sse: sse);
    final ok = await s.connect('100.96.20.17', 4096);
    expect(ok, isTrue);
    expect(s.connected, isTrue);
    expect(s.sessions.single.id, 'ses_1');
    expect(sseStarted, isTrue);
  });

  test('refreshSessions 过滤 subagent(parentID) 与 archived 会话', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session') {
        return http.Response(
            jsonEncode([
              {
                'id': 'ses_root',
                'title': 'main',
                'agent': 'build',
                'time': {'created': 3},
              },
              {
                'id': 'ses_child',
                'title': 'Research (@explore subagent)',
                'parentID': 'ses_root',
                'agent': 'explore',
                'time': {'created': 4},
              },
              {
                'id': 'ses_archived',
                'title': 'archived',
                'agent': 'build',
                'time': {'created': 2, 'archived': 99},
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    final ok = await s.connect('100.96.20.17', 4096);
    expect(ok, isTrue);
    expect(s.sessions.map((e) => e.id), ['ses_root']);
  });

  test('health 失败 connect 返回 false 且 error 非空', () async {
    final api = MockClient((req) async => http.Response('x', 500));
    final s = await makeState(api: api);
    final ok = await s.connect('10.0.0.1', 4096);
    expect(ok, isFalse);
    expect(s.connected, isFalse);
    expect(s.error, isNotNull);
  });

  test('setModel 持久化，重连后恢复', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.setModel('opencode', 'deepseek-v4-flash-free');
    expect(s.activeModel, 'deepseek-v4-flash-free');
    expect(s.activeModelProvider, 'opencode');

    // 模拟重启：新 state 从同一 SharedPreferences 读取
    final s2 = await makeState(api: api);
    await s2.connect('100.96.20.17', 4096);
    expect(s2.activeModel, 'deepseek-v4-flash-free');
    expect(s2.activeModelProvider, 'opencode');
  });

  test('setModel 不设置则不覆盖已恢复值', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.setModel('opencode', 'deepseek-v4-flash-free');

    // 用同一实例再次 connect，恢复逻辑不应重复或丢失
    await s.connect('100.96.20.17', 4096);
    expect(s.activeModel, 'deepseek-v4-flash-free');
    expect(s.activeModelProvider, 'opencode');
  });

  test('openSession 拉消息并置 activeSessionId', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/message') {
        return http.Response(
            '[{"info":{"id":"m1","role":"user"},"parts":[{"type":"text","text":"hi","id":"p","messageID":"m1"}]}]', 200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    await s.openSession('ses_1');
    expect(s.activeSessionId, 'ses_1');
    expect(s.activeMessages.single.parts.single.text, 'hi');
    expect(s.activeLoading, isFalse);
  });

  test('openSession 缓存优先：拉取失败仍显示缓存且不报错', () async {
    final cache = tempCache();
    await cache.save('ses_1', [
      Message(id: 'm1', role: 'user', timeCreated: 1, parts: [
        Part(id: 'p1', type: 'text', messageID: 'm1', text: 'cached'),
      ]),
    ]);
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/message') {
        throw http.ClientException('network down');
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api, cache: cache);
    await s.connect('100.96.20.17', 4096);
    await s.openSession('ses_1');
    expect(s.activeMessages.single.parts.single.text, 'cached');
    expect(s.error, isNull);
    expect(s.activeLoading, isFalse);
  });

  test('openSession 合并缓存与远端并按时间排序，回写缓存', () async {
    final cache = tempCache();
    // 缓存里有窗口外的旧消息 m1 和旧版 m2
    await cache.save('ses_1', [
      Message(id: 'm1', role: 'user', timeCreated: 1, parts: [
        Part(id: 'p1', type: 'text', messageID: 'm1', text: 'old'),
      ]),
      Message(id: 'm2', role: 'assistant', timeCreated: 2, parts: [
        Part(id: 'p2', type: 'text', messageID: 'm2', text: 'short'),
      ]),
    ]);
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/message') {
        expect(req.url.queryParameters['limit'], '50');
        // 滑动窗口：m1 已被挤出，m2 有更完整内容，新增 m3
        return http.Response.bytes(
            utf8.encode(jsonEncode([
              {
                'info': {
                  'id': 'm2',
                  'role': 'assistant',
                  'time': {'created': 2}
                },
                'parts': [
                  {'type': 'text', 'text': 'longer content', 'id': 'p2', 'messageID': 'm2'}
                ]
              },
              {
                'info': {
                  'id': 'm3',
                  'role': 'assistant',
                  'time': {'created': 3}
                },
                'parts': [
                  {'type': 'text', 'text': 'new', 'id': 'p3', 'messageID': 'm3'}
                ]
              },
            ])),
            200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api, cache: cache);
    await s.connect('100.96.20.17', 4096);
    await s.openSession('ses_1');
    expect([for (final m in s.activeMessages) m.id], ['m1', 'm2', 'm3']);
    expect(
        s.activeMessages
            .firstWhere((m) => m.id == 'm2')
            .parts
            .single
            .text,
        'longer content');
    // 回写缓存包含合并结果
    final saved = await cache.load('ses_1');
    expect([for (final m in saved!) m.id], ['m1', 'm2', 'm3']);
    expect(s.activeLoading, isFalse);
  });

  test('deleteSession 同步删除本地缓存', () async {
    final cache = tempCache();
    await cache.save('ses_9', [
      Message(id: 'm1', role: 'user', parts: const []),
    ]);
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session') {
        return http.Response('[{"id":"ses_9","title":"t","agent":"build"}]', 200);
      }
      if (req.url.path == '/session/ses_9') {
        expect(req.method, 'DELETE');
        return http.Response('true', 200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api, cache: cache);
    await s.connect('100.96.20.17', 4096);
    await s.deleteSession('ses_9');
    expect(await cache.load('ses_9'), isNull);
  });

  test('event 驱动：message.part.updated 更新消息块', () async {
    final s = await makeState();
    s.activeSessionId = 'ses_1';
    s.activeMessages = [
      Message.fromJson({
        'info': {'id': 'm1', 'role': 'assistant'},
        'parts': [
          {'type': 'text', 'text': '你好', 'id': 'p1', 'messageID': 'm1'}
        ],
      })
    ];
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e1',
      'type': 'message.part.updated',
      'properties': {
        'sessionID': 'ses_1',
        'part': {'type': 'text', 'text': '你好世界', 'id': 'p1', 'messageID': 'm1'}
      },
    }));
    expect(s.activeMessages.single.parts.single.text, '你好世界');
  });

  test('event 驱动：permission.updated 入列待处理', () async {
    final s = await makeState();
    s.activeSessionId = 'ses_1';
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e1',
      'type': 'permission.updated',
      'properties': {
        'permission': {
          'id': 'per_1',
          'sessionID': 'ses_1',
          'permission': 'bash',
          'patterns': ['*'],
          'metadata': {'cmd': 'ls'},
          'always': ['bash:*'],
        }
      },
    }));
    expect(s.pendingPermissions.single.permission, 'bash');
  });

  test('event 驱动：permission.asked（serve 真实格式，properties 即权限对象）入列待处理', () async {
    final s = await makeState();
    s.activeSessionId = 'ses_1';
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e1',
      'type': 'permission.asked',
      'properties': {
        'id': 'per_9',
        'sessionID': 'ses_1',
        'permission': 'external_directory',
        'patterns': ['/Users/chenqing/.config/opencode/*'],
        'metadata': {'command': 'cat ~/.config/opencode/opencode.json'},
        'always': ['/Users/chenqing/.config/opencode/*'],
        'tool': {'messageID': 'm1', 'callID': 'c1'},
      },
    }));
    expect(s.pendingPermissions.single.permission, 'external_directory');
    expect(s.pendingPermissions.single.id, 'per_9');
  });

  test('event 驱动：permission.replied 从待处理移除', () async {
    final s = await makeState();
    s.activeSessionId = 'ses_1';
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e1',
      'type': 'permission.asked',
      'properties': {
        'id': 'per_9',
        'sessionID': 'ses_1',
        'permission': 'external_directory',
        'patterns': ['/tmp/*'],
        'metadata': <String, dynamic>{},
        'always': <String>[],
      },
    }));
    expect(s.pendingPermissions, hasLength(1));
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e2',
      'type': 'permission.replied',
      'properties': {'sessionID': 'ses_1', 'requestID': 'per_9', 'reply': 'once'},
    }));
    expect(s.pendingPermissions, isEmpty);
  });

  test('part 先于消息到达能组装，message.created 补全 role 且不丢 parts', () async {
    final s = await makeState();
    s.activeSessionId = 'ses_1';
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e1',
      'type': 'message.part.updated',
      'properties': {
        'sessionID': 'ses_1',
        'part': {'type': 'text', 'text': '', 'id': 'p1', 'messageID': 'm1'}
      },
    }));
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e2',
      'type': 'message.part.delta',
      'properties': {
        'sessionID': 'ses_1',
        'messageID': 'm1',
        'partID': 'p1',
        'field': 'text',
        'delta': '你'
      },
    }));
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e3',
      'type': 'message.part.delta',
      'properties': {
        'sessionID': 'ses_1',
        'messageID': 'm1',
        'partID': 'p1',
        'field': 'text',
        'delta': '好'
      },
    }));
    expect(s.activeMessages.single.parts.single.text, '你好');
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e4',
      'type': 'message.created',
      'properties': {
        'sessionID': 'ses_1',
        'info': {'id': 'm1', 'role': 'assistant'}
      },
    }));
    expect(s.activeMessages.single.role, 'assistant');
    expect(s.activeMessages.single.parts.single.text, '你好');
  });

  test('用户消息 part 先到，message.updated 到来后 role 回填为 user', () async {
    final s = await makeState();
    s.activeSessionId = 'ses_1';
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e1',
      'type': 'message.part.updated',
      'properties': {
        'sessionID': 'ses_1',
        'part': {'type': 'text', 'text': '帮我看下', 'id': 'p1', 'messageID': 'm2'}
      },
    }));
    expect(s.activeMessages.single.role, 'assistant');
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e2',
      'type': 'message.updated',
      'properties': {
        'sessionID': 'ses_1',
        'info': {'id': 'm2', 'role': 'user'}
      },
    }));
    expect(s.activeMessages.single.role, 'user');
    expect(s.activeMessages.single.parts.single.text, '帮我看下');
  });

  test('send 成功返回 true 并置运行态；失败返回 false 且 error 非空', () async {
    final apiOk = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/prompt_async') {
        return http.Response('', 204);
      }
      return http.Response('[]', 200);
    });
    final okState = await makeState(api: apiOk);
    await okState.connect('100.96.20.17', 4096);
    okState.activeSessionId = 'ses_1';
    expect(await okState.send('测试消息'), isTrue);
    expect(okState.activeRunning, isTrue);

    final apiFail = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/prompt_async') {
        return http.Response('x', 500);
      }
      return http.Response('[]', 200);
    });
    final failState = await makeState(api: apiFail);
    await failState.connect('100.96.20.17', 4096);
    failState.activeSessionId = 'ses_1';
    expect(await failState.send('会失败'), isFalse);
    expect(failState.error, isNotNull);
  });

  test('question.asked 入列，answer/reject 清除', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path ==
          '/question/que_9/reply') {
        return http.Response('true', 200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    s.handleEvent(ServerEvent.fromJson({
      'id': 'e1',
      'type': 'question.asked',
      'properties': {
        'id': 'que_9',
        'sessionID': 'ses_1',
        'questions': [
          {
            'question': '用哪个？',
            'header': '选择',
            'options': [
              {'label': '选项A', 'description': '说明'},
              {'label': '选项B', 'description': ''}
            ]
          }
        ],
        'tool': {'messageID': 'msg_1', 'callID': 'call_1'},
      },
    }));
    expect(s.pendingQuestions.single.questions.single.options.length, 2);
    await s.answer(s.pendingQuestions.single, [
      ['选项A']
    ]);
    expect(s.pendingQuestions, isEmpty);

    s.handleEvent(ServerEvent.fromJson({
      'id': 'e2',
      'type': 'question.asked',
      'properties': {
        'id': 'que_10',
        'sessionID': 'ses_1',
        'questions': [],
      },
    }));
    await s.reject(s.pendingQuestions.single);
    expect(s.pendingQuestions, isEmpty);
  });

  test('重连重同步按状态择优合并：本地 completed 不被旧快照覆盖', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/message') {
        return http.Response(
            '[{"info":{"id":"m1","role":"assistant"},"parts":[{"type":"tool","id":"p1","messageID":"m1","tool":"bash","state":{"status":"running","output":null}}]}]',
            200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    s.activeMessages = [
      Message(
          id: 'm1',
          role: 'assistant',
          parts: [
            Part(
                id: 'p1',
                type: 'tool',
                messageID: 'm1',
                toolName: 'bash',
                state: PartState.completed,
                output: 'done')
          ])
    ];
    s.handleEvent(ServerEvent.fromJson(
        {'id': 'e1', 'type': 'server.connected', 'properties': {}}));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.activeMessages.single.parts.single.state, PartState.completed);
    expect(s.activeMessages.single.parts.single.output, 'done');
  });

  test('重连重同步按状态择优合并：本地 running 被快照 completed 提升', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/message') {
        return http.Response(
            '[{"info":{"id":"m1","role":"assistant"},"parts":[{"type":"tool","id":"p1","messageID":"m1","tool":"bash","state":{"status":"completed","output":"done2"}}]}]',
            200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    s.activeMessages = [
      Message(
          id: 'm1',
          role: 'assistant',
          parts: [
            Part(
                id: 'p1',
                type: 'tool',
                messageID: 'm1',
                toolName: 'bash',
                state: PartState.running)
          ])
    ];
    s.handleEvent(ServerEvent.fromJson(
        {'id': 'e1', 'type': 'server.connected', 'properties': {}}));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.activeMessages.single.parts.single.state, PartState.completed);
    expect(s.activeMessages.single.parts.single.output, 'done2');
  });

  test('openSession 从 /question 恢复待处理问题（断线后重开不丢面板）', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/message') {
        return http.Response('[]', 200);
      }
      if (req.url.path == '/question') {
        return http.Response.bytes(
            utf8.encode(
                '[{"id":"que_1","sessionID":"ses_1","questions":[{"question":"怎么弄？","header":"选","options":[{"label":"A","description":"d"}]}],"tool":{"messageID":"m","callID":"c"}}]'),
            200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    await s.openSession('ses_1');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.pendingQuestions.single.id, 'que_1');
    expect(s.pendingQuestions.single.questions.single.options.single.label,
        'A');
  });

  test('send 带附件成功后清空 pendingAttachment', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/prompt_async') {
        return http.Response('', 204);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    final att = PendingAttachment(
        bytes: Uint8List.fromList([1]), mime: 'image/png', filename: 'a.png');
    s.setAttachment(att);
    expect(s.pendingAttachment, same(att));
    final ok = await s.send('看图', attachment: att);
    expect(ok, isTrue);
    expect(s.pendingAttachment, isNull);
  });

  test('send 失败时保留 pendingAttachment', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/prompt_async') {
        return http.Response('x', 500);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    final att = PendingAttachment(
        bytes: Uint8List.fromList([1]), mime: 'image/png', filename: 'a.png');
    s.setAttachment(att);
    final ok = await s.send('', attachment: att);
    expect(ok, isFalse);
    expect(s.pendingAttachment, same(att));
  });

  test('closeSession 清空 pendingAttachment，附件不跨会话残留', () async {
    final s = await makeState();
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    s.setAttachment(PendingAttachment(
        bytes: Uint8List.fromList([1]), mime: 'image/png', filename: 'a.png'));
    expect(s.pendingAttachment, isNotNull);
    s.closeSession();
    expect(s.pendingAttachment, isNull);
  });

  test('message.part.updated 合并 file part 时保留 mime/filename/url', () {
    // 直接验证 Part.copyWith 行为在 AppState 合并路径中的约定：
    // _upsertPart 用 copyWith 重建 part，file 字段不丢失。
    final p = Part(
        id: 'p1', type: 'file', messageID: 'm1',
        mime: 'image/png', filename: 'a.png', url: 'data:image/png;base64,AA==');
    final merged = p.copyWith(text: null);
    expect(merged.mime, 'image/png');
    expect(merged.filename, 'a.png');
    expect(merged.url, 'data:image/png;base64,AA==');
  });
}
