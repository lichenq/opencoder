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

  test('Message.fromJson 拆出 info 与 parts', () {
    final m = Message.fromJson({
      'info': {'id': 'msg_1', 'role': 'assistant'},
      'parts': [
        {'type': 'text', 'text': '你好', 'id': 'prt_1', 'messageID': 'msg_1'},
        {
          'type': 'tool', 'id': 'prt_2', 'messageID': 'msg_1', 'tool': 'read',
          'state': {'status': 'completed', 'input': {'filePath': '/x'},
                    'output': '<x>ok</x>', 'metadata': {'preview': 'ok'}},
        },
      ],
    });
    expect(m.id, 'msg_1');
    expect(m.role, 'assistant');
    expect(m.parts.length, 2);
    expect(m.parts[0].text, '你好');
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
      'id': 'evt_1', 'type': 'message.part.updated',
      'properties': {'sessionID': 'ses_1'},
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
}
