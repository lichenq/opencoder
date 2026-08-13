import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/sse.dart';

void main() {
  test('解析单条 data 事件（无 event: 字段，type 在 JSON 内）', () {
    final ev = parseSseEvents(
        'data: {"id":"evt_1","type":"server.connected","properties":{}}\n\n');
    expect(ev.single.type, 'server.connected');
    expect(ev.single.id, 'evt_1');
  });

  test('多条事件分帧', () {
    final ev = parseSseEvents(
        'data: {"id":"a","type":"message.updated","properties":{}}\n\n'
        'data: {"id":"b","type":"session.updated","properties":{}}\n\n');
    expect(ev.map((e) => e.type).toList(),
        ['message.updated', 'session.updated']);
  });

  test('单条 data 跨两行（data 行内 JSON 续行）', () {
    final ev = parseSseEvents(
        'data: {"id":"a","type":"message.part.updated","prop\ndata: erties":{}}\n\n');
    expect(ev.single.type, 'message.part.updated');
  });

  test('忽略注释/空行/非 data 行', () {
    final ev = parseSseEvents(': keep-alive\n\n\nignored\n\n'
        'data: {"id":"c","type":"message.updated","properties":{}}\n\n');
    expect(ev.map((e) => e.type), ['message.updated']);
  });

  test('坏 JSON 行被跳过不抛错', () {
    final ev = parseSseEvents('data: not-json\n\ndata: {"id":"d","type":"x","properties":{}}\n\n');
    expect(ev.single.type, 'x');
  });
}
