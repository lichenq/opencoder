import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';

void main() {
  test('Session.fromJson 解析列表项', () {
    final s = Session.fromJson({
      'id': 'ses_001', 'title': 'plan-probe', 'agent': 'build',
      'model': {'id': 'deepseek-v4-flash', 'providerID': 'deepseek'},
      'time': {'created': 1786612482993, 'updated': 1786612486538},
    });
    expect(s.id, 'ses_001');
    expect(s.title, 'plan-probe');
    expect(s.agent, 'build');
    expect(s.modelID, 'deepseek-v4-flash');
    expect(s.timeCreate, 1786612482993);
    expect(s.timeUpdate, 1786612486538);
  });

  test('Message.fromJson 解析 v2 消息（type/time/content）', () {
    final m = Message.fromJson({
      'id': 'msg_1',
      'type': 'assistant',
      'time': {'created': 1700000000000, 'completed': 1700000001000},
      'content': [
        {
          'type': 'reasoning',
          'text': 'thinking...',
          'time': {'created': 1, 'completed': 2}
        },
        {'type': 'text', 'text': '你好', 'time': {'created': 3, 'completed': 4}},
        {
          'type': 'tool',
          'id': 'call_1',
          'name': 'read',
          'state': {
            'status': 'completed',
            'input': {'filePath': '/x'},
            'content': [
              {'type': 'text', 'text': '<x>ok</x>'}
            ],
          },
        },
      ],
    });
    expect(m.id, 'msg_1');
    expect(m.role, 'assistant');
    expect(m.timeCreated, 1700000000000);
    expect(m.timeCompleted, 1700000001000);
    // reasoning 不进渲染列表
    expect(m.parts.length, 2);
    expect(m.parts[0].type, 'text');
    expect(m.parts[0].text, '你好');
    expect(m.parts[0].state, PartState.completed);
    expect(m.parts[1].toolName, 'read');
    expect(m.parts[1].state, PartState.completed);
    expect(m.parts[1].inputPreview, '{"filePath":"/x"}');
    expect(m.parts[1].output, '<x>ok</x>');
  });

  test('Part 未知 state 归为 unknown，缺字段容错', () {
    final p = Part.fromJson({'type': 'text', 'id': 'prt_x', 'messageID': 'm'});
    expect(p.state, PartState.unknown);
    expect(p.text, isNull);
  });

  test('ServerEvent.fromJson', () {
    final e = ServerEvent.fromJson({
      'id': 'evt_1',
      'type': 'message.part.updated',
      'location': {'directory': '/x'},
      'data': {'sessionID': 'ses_1'},
    });
    expect(e.type, 'message.part.updated');
    expect(e.properties['sessionID'], 'ses_1');
  });

  test('PermissionRequest.fromJson', () {
    final p = PermissionRequest.fromJson({
      'id': 'per_1', 'sessionID': 'ses_1', 'permission': 'bash',
      'patterns': ['*'], 'metadata': {'cmd': 'ls'},
      'always': ['bash:*'],
    });
    expect(p.permission, 'bash');
    expect(p.patterns, ['*']);
    expect(p.always, ['bash:*']);
  });

  test('permissionResponseName 与 partStateName', () {
    expect(permissionResponseName(PermissionResponse.once), 'once');
    expect(permissionResponseName(PermissionResponse.always), 'always');
    expect(permissionResponseName(PermissionResponse.reject), 'reject');
    expect(partStateName(PartState.completed), 'completed');
  });

  test('ProviderInfo.fromJson 解析 models 列表', () {
    final p = ProviderInfo.fromJson({
      'id': 'deepseek',
      'models': {'deepseek-v4-flash': {}, 'deepseek-v4-pro': {}},
    });
    expect(p.id, 'deepseek');
    expect(p.models, containsAll(['deepseek-v4-flash', 'deepseek-v4-pro']));
  });

  test('Session.fromJson 兼容扁平键与缺省容错', () {
    final s = Session.fromJson({'id': 'ses_x'});
    expect(s.id, 'ses_x');
    expect(s.title, '');
    expect(s.agent, 'build');
    expect(s.timeCreate, 0);
    expect(s.modelID, isNull);
    expect(s.parentID, isNull);
    expect(s.timeArchived, isNull);
    expect(s.isRootVisible, isTrue);
  });

  test('Session.fromJson 解析 parentID 与 time.archived', () {
    final child = Session.fromJson({
      'id': 'ses_child',
      'title': 'Research (@explore subagent)',
      'parentID': 'ses_parent',
      'time': {'created': 1, 'updated': 2},
    });
    expect(child.parentID, 'ses_parent');
    expect(child.isRootVisible, isFalse);

    final archived = Session.fromJson({
      'id': 'ses_old',
      'title': 'archived',
      'time': {'created': 1, 'archived': 99},
    });
    expect(archived.timeArchived, 99);
    expect(archived.isRootVisible, isFalse);
  });

  test('Part.fromJson 解析 file part 的 mime/filename/url', () {
    final p = Part.fromJson({
      'type': 'file', 'id': 'prt_f', 'messageID': 'm',
      'mime': 'image/png', 'filename': 'shot.png',
      'url': 'data:image/png;base64,AQID',
    });
    expect(p.mime, 'image/png');
    expect(p.filename, 'shot.png');
    expect(p.url, 'data:image/png;base64,AQID');
  });

  test('Part.copyWith 只覆盖指定字段并保留 file 字段', () {
    final p = Part.fromJson({
      'type': 'file', 'id': 'prt_f', 'messageID': 'm',
      'mime': 'image/png', 'filename': 'shot.png',
      'url': 'data:image/png;base64,AQID', 'text': 'a',
    });
    final p2 = p.copyWith(text: 'ab');
    expect(p2.text, 'ab');
    expect(p2.mime, 'image/png');
    expect(p2.filename, 'shot.png');
    expect(p2.url, 'data:image/png;base64,AQID');
    final p3 = p.copyWith(state: PartState.completed);
    expect(p3.state, PartState.completed);
    expect(p3.text, 'a');
  });

  test('mimeFromFilename 常见扩展名映射与兜底', () {
    expect(mimeFromFilename('a.png'), 'image/png');
    expect(mimeFromFilename('b.JPG'), 'image/jpeg');
    expect(mimeFromFilename('c.pdf'), 'application/pdf');
    expect(mimeFromFilename('d.md'), 'text/markdown');
    expect(mimeFromFilename('e.json'), 'application/json');
    expect(mimeFromFilename('noext'), 'application/octet-stream');
    expect(mimeFromFilename('x.weird'), 'application/octet-stream');
  });

  test('PendingAttachment.create 超过 10MB 返回 null', () {
    final ok = PendingAttachment.create(
        Uint8List.fromList([1, 2, 3]), 'a.png', 'image/png');
    expect(ok, isNotNull);
    expect(ok!.size, 3);
    expect(ok.dataUrl, 'data:image/png;base64,AQID');

    final big = Uint8List(10 * 1024 * 1024 + 1);
    expect(PendingAttachment.create(big, 'big.bin', 'application/octet-stream'),
        isNull);
  });

  test('FormDetail → QuestionRequest 映射（v2 form 机制）', () {
    final form = FormDetail.fromJson({
      'id': 'form_1',
      'sessionID': 'ses_1',
      'title': 'Questions',
      'fields': [
        {
          'key': 'q0',
          'title': '选片确认',
          'description': '下载哪几部？',
          'type': 'multiselect',
          'options': [
            {'label': 'A. DNW-112', 'description': '街搭素人'},
            {'label': 'B. DSVR-1740', 'description': '时间停止VR'},
          ],
          'custom': true,
        },
        {
          'key': 'q1',
          'title': '补充',
          'description': '还有别的要求吗？',
          'type': 'string',
          'options': [],
        },
      ],
    });
    final req = form.toQuestionRequest();
    expect(req.id, 'form_1');
    expect(req.sessionID, 'ses_1');
    expect(req.questions.length, 2);
    expect(req.questions[0].header, '选片确认');
    expect(req.questions[0].question, '下载哪几部？');
    expect(req.questions[0].multiple, isTrue);
    expect(req.questions[0].custom, isTrue);
    expect(req.questions[0].key, 'q0');
    expect(req.questions[0].options.length, 2);
    expect(req.questions[0].options[0].label, 'A. DNW-112');
    expect(req.questions[1].multiple, isFalse);
    expect(req.questions[1].key, 'q1');
  });

  test('answerPayload 按 v2 form 契约构造（multiselect数组/string标量/空省略）', () {
    final form = FormDetail.fromJson({
      'id': 'form_1',
      'sessionID': 'ses_1',
      'fields': [
        {
          'key': 'q0',
          'title': '多选',
          'description': '',
          'type': 'multiselect',
          'options': [
            {'label': '选项 X', 'description': ''},
            {'label': '选项 Y', 'description': ''},
          ],
          'custom': true,
        },
        {
          'key': 'q1',
          'title': '补充',
          'description': '',
          'type': 'string',
          'options': [],
          'custom': true,
        },
      ],
    });
    final req = form.toQuestionRequest();

    // 多选发数组（可混自由文本），string 发标量
    final payload =
        req.answerPayload([['选项 X', '自由文本'], ['文字回答']]);
    expect(payload, {
      'q0': ['选项 X', '自由文本'],
      'q1': '文字回答',
    });

    // 空值键整个省略（实测空数组会 400）
    final payload2 = req.answerPayload([
      ['选项 Y'],
      []
    ]);
    expect(payload2, {
      'q0': ['选项 Y']
    });

    // key 缺失时回退 q$i
    final noKey = QuestionRequest(id: 'f', sessionID: 's', questions: [
      Question(question: 'a', header: 'a', options: const [], key: ''),
    ]);
    expect(noKey.answerPayload([['x']]), {'q0': 'x'});
  });
}
