import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/api/sse.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/screens/chat_screen.dart';
import 'package:opencoder/state/app_state.dart';
import 'package:opencoder/widgets/attachment_chip.dart';
import 'package:shared_preferences/shared_preferences.dart';

const pngB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  testWidgets('渲染消息文本与输入栏；空输入不发送', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = MockClient((req) async {
      return http.Response('[]', 200);
    });
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
    );
    s.connected = true;
    s.activeSessionId = 'ses_1';
    s.activeMessages = [
      Message(
          id: 'm1',
          role: 'user',
          parts: [Part(id: 'p', type: 'text', messageID: 'm1', text: '你好')])
    ];
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    expect(find.text('你好'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(find.text('你好'), findsOneWidget);
  });

  testWidgets('运行中显示停止按钮，点击触发 abort', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var aborted = false;
    final api = MockClient((req) async {
      if (req.url.path == '/api/info') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/api/session/ses_1/interrupt') {
        aborted = true;
        return http.Response('true', 200);
      }
      return http.Response('[]', 200);
    });
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
    );
    await s.connect('100.96.20.17', 4096, '');
    s.activeSessionId = 'ses_1';
    s.activeRunning = true;
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    expect(find.text('停止'), findsOneWidget);
    await tester.tap(find.text('停止'));
    await tester.pump();
    expect(aborted, isTrue);
  });

  testWidgets('发送失败时输入保留并提示错误', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = MockClient((req) async {
      if (req.url.path == '/api/info') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/api/session/ses_1/prompt') {
        return http.Response('x', 500);
      }
      return http.Response('[]', 200);
    });
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
    );
    await s.connect('100.96.20.17', 4096, '');
    s.activeSessionId = 'ses_1';
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    await tester.enterText(find.byType(TextField), '会失败的消息');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.pump();
    expect(find.text('会失败的消息'), findsOneWidget);
    expect(find.text('HTTP 500'), findsOneWidget);
  });

  testWidgets('附件 chip 显示于输入栏上方，点 ✕ 移除', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = MockClient((req) async => http.Response('[]', 200));
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
    );
    s.connected = true;
    s.activeSessionId = 'ses_1';
    s.setAttachment(PendingAttachment(
        bytes: base64Decode(pngB64),
        mime: 'image/png',
        filename: 'pic.png'));
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    expect(find.text('pic.png'), findsOneWidget);
    expect(find.byType(AttachmentChip), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.byType(AttachmentChip), findsNothing);
  });

  testWidgets('仅附件无文本也可发送，body 只含 file part', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var promptBody = <String, dynamic>{};
    final api = MockClient((req) async {
      if (req.url.path == '/api/info') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/api/session/ses_1/prompt') {
        promptBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response('', 204);
      }
      return http.Response('[]', 200);
    });
    final sse = MockClient((req) async => http.Response('', 200));
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (cfg, o, {onReconnect}) =>
          SseClient(cfg.baseUrl, onEvent: o, httpClient: sse),
    );
    await s.connect('100.96.20.17', 4096, '');
    addTearDown(s.disconnect);
    s.activeSessionId = 'ses_1';
    s.setAttachment(PendingAttachment(
        bytes: base64Decode(pngB64),
        mime: 'image/png',
        filename: 'pic.png'));
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    final files = promptBody['files'] as List;
    expect(files.length, 1);
    expect(files.single['name'], 'pic.png');
    expect(files.single['uri'], startsWith('data:image/png;base64,'));
    expect(promptBody['text'], '');
    expect(s.pendingAttachment, isNull);
    s.disconnect();
    await tester.pump();
  });

  testWidgets('输入栏出现附件按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = MockClient((req) async => http.Response('[]', 200));
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
    );
    s.connected = true;
    s.activeSessionId = 'ses_1';
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    expect(find.byIcon(Icons.attach_file), findsOneWidget);
  });
}
