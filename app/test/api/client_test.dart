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

  test('health 命中 /api/info，200 即健康', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.toString(), '$base/api/info');
      expect(req.method, 'GET');
      return http.Response('{"version":"2.1.4","pid":1}', 200);
    }));
    await c.health();
  });

  test('authHeader 非空时请求带 Basic Authorization', () async {
    String? auth;
    final c = ApiClient(
      base,
      httpClient: MockClient((req) async {
        auth = req.headers['Authorization'];
        return http.Response('{"version":"2.1.4"}', 200);
      }),
      authHeader: 'Basic b3BlbmNvZGU6cHc=',
    );
    await c.health();
    expect(auth, 'Basic b3BlbmNvZGU6cHc=');
  });

  test('listSessions 解析 {data} 包装', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session');
      return http.Response(
          '{"data":[{"id":"ses_1","title":"t","agent":"build"}]}', 200);
    }));
    final list = await c.listSessions();
    expect(list.single.id, 'ses_1');
  });

  test('createSession 带 title 且解析 {data} 包装', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.url.path, '/api/session');
      expect(jsonDecode(req.body), {'title': 'hi'});
      return http.Response('{"data":{"id":"ses_2","title":"hi"}}', 200);
    }));
    final s = await c.createSession(title: 'hi');
    expect(s.id, 'ses_2');
  });

  test('deleteSession 命中 DELETE /api/session/:id', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.method, 'DELETE');
      expect(req.url.path, '/api/session/ses_9');
      return http.Response('true', 200);
    }));
    await c.deleteSession('ses_9');
  });

  test('sessionMessages 解析 {data:[v2 message]}', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/message');
      return http.Response(
        '{"data":[{"id":"m1","type":"user","time":{"created":1700000000000},"content":[{"type":"text","text":"hi","id":"p1"}]}]}',
        200,
      );
    }));
    final msgs = await c.sessionMessages('ses_1');
    expect(msgs.single.parts.single.text, 'hi');
    expect(msgs.single.role, 'user');
  });

  test('sessionMessages 带 limit 时请求带 ?limit=', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.queryParameters['limit'], '50');
      return http.Response('{"data":[]}', 200);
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
        return http.Response('{"data":[]}', 200);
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

  test('sendPrompt 命中 /api/session/:id/prompt，body 为 {text}', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/prompt');
      expect(jsonDecode(req.body), {'text': 'do it'});
      return http.Response('{"data":{"id":"m1","type":"user"}}', 200);
    }));
    await c.sendPrompt('ses_1', 'do it');
  });

  test('abort 命中 /api/session/:id/interrupt', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/interrupt');
      return http.Response('{"interrupted":true}', 200);
    }));
    await c.abort('ses_1');
  });

  test('replyPermission 发 decision 枚举串', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/permission/per_9/reply');
      expect(jsonDecode(req.body), {'decision': 'always'});
      return http.Response('', 204);
    }));
    await c.replyPermission('ses_1', 'per_9', PermissionResponse.always);
  });

  test('setSessionModel 发 {model:{providerID,id}}', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/model');
      expect(jsonDecode(req.body), {
        'model': {'providerID': 'deepseek', 'id': 'deepseek-v4-pro'}
      });
      return http.Response('', 204);
    }));
    await c.setSessionModel('ses_1', 'deepseek', 'deepseek-v4-pro');
  });

  test('setSessionAgent 发 {agent:id}', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/agent');
      expect(jsonDecode(req.body), {'agent': 'plan'});
      return http.Response('', 204);
    }));
    await c.setSessionAgent('ses_1', 'plan');
  });

  test('listAgents 与 listProviders 解析 v2 {data} 结构', () async {
    final ca = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/agent');
      return http.Response(
          '{"location":{"directory":"/x"},"data":['
          '{"id":"build","name":"Build","description":"d","mode":"primary","hidden":false},'
          '{"id":"sub","name":"Sub","description":"","mode":"subagent","hidden":true}]}',
          200);
    }));
    final agents = await ca.listAgents();
    expect(agents.single.name, 'build');

    final cp = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/model');
      return http.Response(
          '{"location":{"directory":"/x"},"data":['
          '{"id":"m1","modelID":"m1","providerID":"deepseek","name":"M1"},'
          '{"id":"m2","modelID":"m2","providerID":"deepseek","name":"M2"}]}',
          200);
    }));
    final provs = await cp.listProviders();
    expect(provs.single.id, 'deepseek');
    expect(provs.single.models, ['m1', 'm2']);
  });

  test('非 2xx 抛 ApiException，401 提示认证失败', () async {
    final c = clientWith(MockClient((req) async {
      return http.Response('{"_tag":"UnauthorizedError"}', 401);
    }));
    await expectLater(c.health(),
        throwsA(predicate<ApiException>((e) => e.message.contains('认证'))));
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

  test('listForms 解析 v2 form 列表并走 /api 前缀', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/form');
      expect(req.method, 'GET');
      return http.Response(
          '{"data":[{"id":"form_1","sessionID":"ses_1","title":"Questions",'
          '"fields":[{"key":"q0","title":"确认","description":"继续吗？",'
          '"type":"string","options":[],"custom":true}]}]}',
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8'
          });
    }));
    final forms = await c.listForms('ses_1');
    expect(forms.single.id, 'form_1');
    expect(forms.single.fields.single.key, 'q0');
  });

  test('replyForm POST answer 到 reply 端点', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/form/form_1/reply');
      expect(req.method, 'POST');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['answer'], {'q0': ['A']});
      return http.Response('', 204);
    }));
    await c.replyForm('ses_1', 'form_1', {
      'q0': ['A']
    });
  });

  test('cancelForm DELETE，带 message 时走 query', () async {
    var calls = 0;
    final c = clientWith(MockClient((req) async {
      calls++;
      if (calls == 1) {
        expect(req.method, 'DELETE');
        expect(req.url.path, '/api/session/ses_1/form/form_1');
        expect(req.url.queryParameters.containsKey('message'), isFalse);
      } else {
        expect(req.url.queryParameters['message'], '用户拒绝');
      }
      return http.Response('', 204);
    }));
    await c.cancelForm('ses_1', 'form_1');
    await c.cancelForm('ses_1', 'form_1', message: '用户拒绝');
  });

  test('sendPrompt 带附件：files[].uri 为 data URL', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/api/session/ses_1/prompt');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['text'], '看图');
      final files = body['files'] as List;
      expect(files.single['uri'], 'data:image/png;base64,AQID');
      expect(files.single['name'], 'shot.png');
      return http.Response('{"data":{"id":"m1","type":"user"}}', 200);
    }));
    await c.sendPrompt('ses_1', '看图',
        attachment: PendingAttachment(
            bytes: Uint8List.fromList([1, 2, 3]), mime: 'image/png', filename: 'shot.png'));
  });

  test('sendPrompt 仅附件无文本：text 为空串且带 files', () async {
    final c = clientWith(MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['text'], '');
      final files = body['files'] as List;
      expect(files.single['uri'], 'data:application/pdf;base64,AQID');
      expect(files.single['name'], 'a.pdf');
      return http.Response('{"data":{"id":"m1","type":"user"}}', 200);
    }));
    await c.sendPrompt('ses_1', '',
        attachment: PendingAttachment(
            bytes: Uint8List.fromList([1, 2, 3]),
            mime: 'application/pdf',
            filename: 'a.pdf'));
  });
}
