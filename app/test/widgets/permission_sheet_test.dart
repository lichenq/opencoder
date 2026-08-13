import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/widgets/permission_sheet.dart';

void main() {
  testWidgets('三个按钮触发对应应答', (tester) async {
    final replies = <PermissionResponse>[];
    final req = PermissionRequest(
        id: 'per_1', sessionID: 'ses_1', permission: 'bash',
        patterns: const ['*'], metadata: const {'cmd': 'ls'}, always: const []);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: PermissionSheet(request: req, onReply: replies.add))));
    await tester.tap(find.text('批准'));
    await tester.tap(find.text('批准并记住'));
    await tester.tap(find.text('拒绝'));
    expect(replies,
        [PermissionResponse.once, PermissionResponse.always, PermissionResponse.reject]);
  });
}
