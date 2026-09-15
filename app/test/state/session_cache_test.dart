import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/state/session_cache.dart';

void main() {
  late Directory dir;
  late SessionCache cache;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('opencoder_session_cache');
    cache = SessionCache(resolveDir: () async => dir);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Message message(Map<String, dynamic> json) => Message.fromJson(json);

  test('save 后 load 往返无损（text/tool/file part 与时间戳）', () async {
    final msgs = [
      message({
        'info': {
          'id': 'm1',
          'role': 'user',
          'time': {'created': 1700000000000}
        },
        'parts': [
          {'type': 'text', 'text': '你好', 'id': 'p1', 'messageID': 'm1'},
        ],
      }),
      message({
        'info': {
          'id': 'm2',
          'role': 'assistant',
          'time': {'created': 1700000001000}
        },
        'parts': [
          {
            'type': 'tool',
            'id': 'p2',
            'messageID': 'm2',
            'tool': 'bash',
            'state': {
              'status': 'completed',
              'input': 'ls -la',
              'output': 'total 0',
            },
          },
          {
            'type': 'file',
            'id': 'p3',
            'messageID': 'm2',
            'mime': 'image/png',
            'filename': 'shot.png',
            'url': 'data:image/png;base64,AQID',
          },
        ],
      }),
    ];
    await cache.save('ses_1', msgs);
    final loaded = await cache.load('ses_1');
    expect(loaded, isNotNull);
    expect(loaded!.length, 2);
    expect(loaded[0].id, 'm1');
    expect(loaded[0].timeCreated, 1700000000000);
    expect(loaded[0].parts.single.text, '你好');

    final tool = loaded[1].parts[0];
    expect(tool.type, 'tool');
    expect(tool.toolName, 'bash');
    expect(tool.state, PartState.completed);
    expect(tool.inputPreview, 'ls -la');
    expect(tool.output, 'total 0');

    final file = loaded[1].parts[1];
    expect(file.mime, 'image/png');
    expect(file.filename, 'shot.png');
    expect(file.url, 'data:image/png;base64,AQID');
  });

  test('未命中的会话返回 null', () async {
    expect(await cache.load('ses_none'), isNull);
  });

  test('损坏的缓存文件返回 null 而不抛异常', () async {
    await cache.save('ses_bad', const []);
    final f = File('${dir.path}/ses_bad.json');
    await f.writeAsString('{not valid json');
    expect(await cache.load('ses_bad'), isNull);
  });

  test('delete 后 load 返回 null', () async {
    await cache.save('ses_2', const []);
    await cache.delete('ses_2');
    expect(await cache.load('ses_2'), isNull);
  });
}
