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

  /// 1x1 透明 PNG，保证 Image.memory 解码成功
  const pngB64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

  testWidgets('user 消息 file part：图片渲染 Image，assistant 不渲染', (tester) async {
    final filePart = Part(
        id: 'p1', type: 'file', messageID: 'm1',
        mime: 'image/png', filename: 'a.png', url: 'data:image/png;base64,$pngB64');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MessageBubble(
                message: Message(
                    id: 'm1', role: 'user', parts: [filePart])))));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('a.png'), findsNothing);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MessageBubble(
                message: Message(
                    id: 'm2', role: 'assistant', parts: [filePart])))));
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('user 消息非图片 file part：文件卡片显示文件名', (tester) async {
    final filePart = Part(
        id: 'p1', type: 'file', messageID: 'm1',
        mime: 'application/pdf', filename: 'report.pdf',
        url: 'data:application/pdf;base64,AQID');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MessageBubble(
                message: Message(
                    id: 'm1', role: 'user', parts: [filePart])))));
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.byIcon(Icons.insert_drive_file), findsOneWidget);
  });

  testWidgets('点击图片附件打开全屏预览', (tester) async {
    final filePart = Part(
        id: 'p1', type: 'file', messageID: 'm1',
        mime: 'image/png', filename: 'a.png', url: 'data:image/png;base64,$pngB64');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MessageBubble(
                message: Message(
                    id: 'm1', role: 'user', parts: [filePart])))));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
  });
}
