import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/widgets/tool_card.dart';

void main() {
  testWidgets('展示工具名与状态，运行中显示指示器', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: ToolCard(part: Part(id: 'p', type: 'tool', messageID: 'm',
            toolName: 'bash', state: PartState.running)))));
    expect(find.text('bash'), findsOneWidget);
    expect(find.text('running'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('completed 显示输出预览（展开后）', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: ToolCard(part: Part(id: 'p', type: 'tool', messageID: 'm',
            toolName: 'read', state: PartState.completed, output: '<p>ok</p>')))));
    await tester.tap(find.text('read'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ok'), findsOneWidget);
  });
}
