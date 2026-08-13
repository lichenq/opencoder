import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/widgets/message_bubble.dart';

void main() {
  Message msg(List<Part> parts, {String role = 'assistant'}) =>
      Message(id: 'm', role: role, parts: parts);

  testWidgets('文本 part 渲染为气泡文本', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: MessageBubble(
            message: msg(
                [Part(id: 'p', type: 'text', messageID: 'm', text: '你好')])))));
    expect(find.text('你好'), findsOneWidget);
  });

  testWidgets('reasoning part 渲染为弱化斜体块', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: MessageBubble(
            message: msg([Part(id: 'p', type: 'reasoning', messageID: 'm', text: '思考中')])))));
    expect(find.textContaining('思考'), findsOneWidget);
  });

  testWidgets('tool part 渲染为 ToolCard（工具名）', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: MessageBubble(
            message: msg([Part(id: 'p', type: 'tool', messageID: 'm', toolName: 'read', state: PartState.completed)])))));
    expect(find.text('read'), findsOneWidget);
  });
}
