import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/screens/sessions_screen.dart';
import 'package:opencoder/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> stateWith(List<Session> sessions) async {
  SharedPreferences.setMockInitialValues({});
  final api = MockClient((req) async {
    if (req.url.path == '/session' && req.method == 'GET') {
      final body = sessions.map((s) => {
            'id': s.id,
            'title': s.title,
            'agent': s.agent,
            'time': {'created': s.timeCreate},
          }).toList();
      return http.Response(jsonEncode(body), 200);
    }
    return http.Response('[]', 200);
  });
  return AppState(
    store: ConfigStore(),
    clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
    sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
  );
}

void main() {
  testWidgets('渲染会话标题，点按回调 onOpen', (tester) async {
    final s = await stateWith(
        [Session(id: 'ses_1', title: '修复登录', agent: 'build', timeCreate: 1)]);
    s.connected = true;
    s.sessions = [Session(id: 'ses_1', title: '修复登录', agent: 'build', timeCreate: 1)];
    String? opened;
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: SessionsScreen(state: s, onOpen: (id) => opened = id)));
    expect(find.text('修复登录'), findsOneWidget);
    await tester.tap(find.text('修复登录'));
    expect(opened, 'ses_1');
  });

  testWidgets('空列表显示引导文案', (tester) async {
    final s = await stateWith([]);
    s.connected = true;
    s.sessions = [];
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: SessionsScreen(state: s, onOpen: (_) {})));
    expect(find.text('还没有会话，点击右下角新建'), findsOneWidget);
  });
}
