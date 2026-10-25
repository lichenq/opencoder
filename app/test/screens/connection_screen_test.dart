import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/screens/connection_screen.dart';
import 'package:opencoder/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppState stateWith({MockClient? api}) => AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api ?? MockClient((r) async => http.Response('[]', 200))),
      sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
    );

void main() {
  testWidgets('渲染地址/端口/密码输入框', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final s = stateWith();
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ConnectionScreen(state: s)));
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.text('连接'), findsOneWidget);
    expect(find.text('连接密码'), findsOneWidget);
  });

  testWidgets('host 为空时点连接不发起请求', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final s = stateWith();
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ConnectionScreen(state: s)));
    await tester.tap(find.text('连接'));
    await tester.pump();
    expect(find.byType(ConnectionScreen), findsOneWidget);
    expect(s.connecting, isFalse);
  });
}
