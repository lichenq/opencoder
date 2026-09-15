import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/api/models.dart';

void main() {
  final base = 'http://100.96.20.17:4096';

  ApiClient clientWith(MockClient mock) => ApiClient(base, httpClient: mock);

  test('health 命中 /global/health，200 即健康', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.toString(), '$base/global/health');
      expect(req.method, 'GET');
      return http.Response('{"healthy":true,"version":"1.18.16"}', 200);
    }));
    await c.health();
  });

  test('listSessions 解析数组', () async {
    final c = clientWith(MockClient((req) async {
      return http.Response('[{"id":"ses_1","title":"t","agent":"build"}]', 200);
    }));
    final list = await c.listSessions();
    expect(list.single.id, 'ses_1');
  });

  test('createSession 带 title 且解析返回', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.method, 'POST');
      expect(jsonDecode(req.body), {'title': 'hi'});
      return http.Response('{"id":"ses_2","title":"hi","agent":"build"}', 200);
    }));
    final s = await c.createSession(title: 'hi');
    expect(s.id, 'ses_2');
  });

  test('deleteSession 命中 DELETE', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.method, 'DELETE');
      expect(req.url.path, '/session/ses_9');
      return http.Response('true', 200);
    }));
    await c.deleteSession('ses_9');
  });

  test('sessionMessages 解析 {info,parts}[]', () async {
    final c = clientWith(MockClient((req) async {
      return http.Response(
        '[{"info":{"id":"m1","role":"user"},"parts":[{"type":"text","text":"hi","id":"p1","messageID":"m1"}]}]',
        200,
      );
    }));
    final msgs = await c.sessionMessages('ses_1');
    expect(msgs.single.parts.single.text, 'hi');
  });

  test('sessionMessages 带 limit 时请求带 ?limit=', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.queryParameters['limit'], '50');
      return http.Response('[]', 200);
    }));
    expect(await c.sessionMessages('ses_1', limit: 50), isEmpty);
  });

  test('GET 超时后自动重试一次', () async {
    var calls = 0;
    final c = ApiClient(
      base,
      httpClient: MockClient((req) async {
        calls++;
        if (calls == 1) throw http.ClientException('reset');
        return http.Response('[]', 200);
      }),
    );
    final list = await c.listSessions();
    expect(list, isEmpty);
    expect(calls, 2);
  });

  test('POST 失败不重试', () async {
    var calls = 0;
    final c = clientWith(MockClient((req) async {
      calls++;
      throw http.ClientException('reset');
    }));
    await expectLater(
        c.createSession(), throwsA(isA<ApiException>()));
    expect(calls, 1);
  });

  test('sendPrompt 命中 prompt_async，body 含 text part 与 agent', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/prompt_async');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['agent'], 'plan');
      expect((body['parts'] as List).single['text'], 'do it');
      return http.Response('', 204);
    }));
    await c.sendPrompt('ses_1', 'do it', agent: 'plan');
  });

  test('abort 命中 abort', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/abort');
      return http.Response('true', 200);
    }));
    await c.abort('ses_1');
  });

  test('replyPermission 发 response 枚举串', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/permissions/per_9');
      expect(jsonDecode(req.body), {'response': 'always'});
      return http.Response('true', 200);
    }));
    await c.replyPermission('ses_1', 'per_9', PermissionResponse.always);
  });

  test('listAgents 与 listProviders 解析', () async {
    final ca = clientWith(MockClient((req) async {
      return http.Response('[{"name":"build","description":"d"}]', 200);
    }));
    final agents = await ca.listAgents();
    expect(agents.single.name, 'build');

    final cp = clientWith(MockClient((req) async {
      return http.Response(
        '{"providers":[{"id":"deepseek"}],"default":{"deepseek":"m"}}', 200);
    }));
    final provs = await cp.listProviders();
    expect(provs.single.id, 'deepseek');
  });

  test('非 2xx 抛 ApiException', () async {
    final c = clientWith(MockClient((req) async {
      return http.Response('oops', 500);
    }));
    expect(() => c.health(), throwsA(isA<ApiException>()));
  });

  test('连接失败抛 ApiException', () async {
    final c = clientWith(MockClient((req) async {
      throw http.ClientException('conn refused');
    }));
    expect(() => c.health(), throwsA(isA<ApiException>()));
  });

  test('请求超时抛 ApiException', () async {
    final c = ApiClient(
      base,
      httpClient: MockClient((req) async {
        await Future.delayed(const Duration(milliseconds: 500));
        return http.Response('ok', 200);
      }),
      timeout: const Duration(milliseconds: 50),
    );
    expect(() => c.health(), throwsA(isA<ApiException>()));
  });

  test('replyQuestion 与 rejectQuestion 命中 /question 路由', () async {
    final c = clientWith(MockClient((req) async {
      if (req.url.path == '/question/que_9/reply') {
        expect(req.method, 'POST');
        expect(jsonDecode(req.body), {
          'answers': [
            ['选项A']
          ]
        });
        return http.Response('true', 200);
      }
      expect(req.url.path, '/question/que_9/reject');
      expect(req.method, 'POST');
      return http.Response('true', 200);
    }));
    await c.replyQuestion('ses_1', 'que_9', [
      ['选项A']
    ]);
    await c.rejectQuestion('ses_1', 'que_9');
  });

  test('sendPrompt 的 model 传对象 {providerID, modelID}', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/prompt_async');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['model'],
          {'providerID': 'deepseek', 'modelID': 'deepseek-v4-pro'});
      return http.Response('', 204);
    }));
    await c.sendPrompt('ses_1', 'hi',
        modelID: 'deepseek-v4-pro', modelProvider: 'deepseek');
  });

  test('listPendingQuestions 解析 /question 列表', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/question');
      return http.Response.bytes(
          utf8.encode(
              '[{"id":"que_1","sessionID":"ses_1","questions":[{"question":"怎么弄？","header":"选","options":[{"label":"A","description":"d"}]}],"tool":{"messageID":"m","callID":"c"}}]'),
          200);
    }));
    final qs = await c.listPendingQuestions();
    expect(qs.single.id, 'que_1');
    expect(qs.single.questions.single.options.single.label, 'A');
  });

  test('sendPrompt 带附件：file part 在前且 data URL 正确，text part 在后', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/prompt_async');
      final parts = (jsonDecode(req.body) as Map<String, dynamic>)['parts'] as List;
      expect(parts.length, 2);
      expect(parts[0]['type'], 'file');
      expect(parts[0]['mime'], 'image/png');
      expect(parts[0]['filename'], 'shot.png');
      expect(parts[0]['url'], 'data:image/png;base64,AQID');
      expect(parts[1], {'type': 'text', 'text': '看图'});
      return http.Response('', 204);
    }));
    await c.sendPrompt('ses_1', '看图',
        attachment: PendingAttachment(
            bytes: Uint8List.fromList([1, 2, 3]), mime: 'image/png', filename: 'shot.png'));
  });

  test('sendPrompt 仅附件无文本：只含 file part', () async {
    final c = clientWith(MockClient((req) async {
      final parts = (jsonDecode(req.body) as Map<String, dynamic>)['parts'] as List;
      expect(parts.length, 1);
      expect(parts[0]['type'], 'file');
      expect(parts[0]['url'], 'data:application/pdf;base64,AQID');
      return http.Response('', 204);
    }));
    await c.sendPrompt('ses_1', '',
        attachment: PendingAttachment(
            bytes: Uint8List.fromList([1, 2, 3]),
            mime: 'application/pdf',
            filename: 'a.pdf'));
  });
}
