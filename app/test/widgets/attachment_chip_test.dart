import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/widgets/attachment_chip.dart';

/// 1x1 透明 PNG，保证 Image.memory 解码成功
const pngB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  PendingAttachment att(String mime, String name) => PendingAttachment(
      bytes: base64Decode(pngB64), mime: mime, filename: name);

  testWidgets('图片附件显示缩略图与文件名', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttachmentChip(
            attachment: att('image/png', 'shot.png'), onRemove: () {}),
      ),
    ));
    expect(find.text('shot.png'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('非图片附件显示文件图标与大小', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttachmentChip(
            attachment: att('application/pdf', 'report.pdf'), onRemove: () {}),
      ),
    ));
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.byIcon(Icons.insert_drive_file), findsOneWidget);
    expect(find.textContaining('B'), findsOneWidget);
  });

  testWidgets('点击移除回调 onRemove', (tester) async {
    var removed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttachmentChip(
            attachment: att('image/png', 'a.png'), onRemove: () => removed = true),
      ),
    ));
    await tester.tap(find.byIcon(Icons.close));
    expect(removed, isTrue);
  });

  test('formatAttachmentSize 单位换算', () {
    expect(formatAttachmentSize(512), '512 B');
    expect(formatAttachmentSize(2048), '2.0 KB');
    expect(formatAttachmentSize(3 * 1024 * 1024), '3.0 MB');
  });
}
