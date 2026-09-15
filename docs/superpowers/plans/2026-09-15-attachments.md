# OpenEncoder App 附件功能 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 Flutter App 聊天输入栏支持附加图片/通用文件，以 opencode 官方 file part（base64 data URL）随 prompt 发送，并在历史气泡中渲染附件。

**Architecture:** 全部改动在 Flutter App 内。发送链路扩展 `ApiClient.sendPrompt` 的 parts 数组（file part 在前、text part 在后）；待发附件状态存于 `AppState.pendingAttachment`（与现有状态架构一致，便于测试）；`MessageBubble` 渲染 user 消息中的 file part。服务端 `opencode serve` 与 `ocserve.sh` 零改动。

**Tech Stack:** Flutter/Dart、`http`（现有）、新增 `image_picker`（相册/相机）、`file_picker`（通用文件）。

**Spec:** `docs/superpowers/specs/2026-09-15-attachments-design.md`

## Global Constraints

- 单附件上限 10MB（`10 * 1024 * 1024` 字节），超限拒绝发送
- 单条消息最多 1 个附件，新选替换旧选
- file part JSON 形如 `{"type":"file","mime":<mime>,"filename":<name>,"url":"data:<mime>;base64,<b64>"}`，file part 在 parts 数组第一位；text 为空时不传 text part
- 附件在选取时即读入字节并校验大小；发送失败时输入与附件均保留
- 带附件发送时请求超时 60s，无附件保持现有 10s
- Android Manifest 零修改（image_picker/file_picker 均免权限）
- 不修改 `scripts/ocserve.sh` 与任何服务端内容
- 测试命令在 `app/` 目录执行：`flutter test test/<path>`；全量 `flutter test`；静态检查 `flutter analyze`
- git 提交命令一律在仓库根（`~/projects/opencoder`）执行；测试命令中的 `cd app &&` 只影响该条命令
- 提交信息风格与仓库一致（`feat:` / `fix:` / `docs:` 中文短句）

---

### Task 1: 数据模型——`PendingAttachment`、`mimeFromFilename`、`Part` 扩展

**Files:**
- Modify: `app/lib/api/models.dart`
- Test: `app/test/api/models_test.dart`

**Interfaces:**
- Consumes: 无（纯新增）
- Produces:
  - `class PendingAttachment { static const int maxBytes; final Uint8List bytes; final String mime; final String filename; int get size; String get dataUrl; static PendingAttachment? create(Uint8List bytes, String filename, String mime); }`
  - `String mimeFromFilename(String name)`（顶级函数）
  - `Part` 新增字段 `final String? mime; final String? filename; final String? url;` 与方法 `Part copyWith({String? text, PartState? state})`

- [ ] **Step 1: 写失败测试**

在 `app/test/api/models_test.dart` 的 `main()` 末尾（最后一个 `test(...)` 之后、`}` 之前）追加：

```dart
  test('Part.fromJson 解析 file part 的 mime/filename/url', () {
    final p = Part.fromJson({
      'type': 'file', 'id': 'prt_f', 'messageID': 'm',
      'mime': 'image/png', 'filename': 'shot.png',
      'url': 'data:image/png;base64,AQID',
    });
    expect(p.mime, 'image/png');
    expect(p.filename, 'shot.png');
    expect(p.url, 'data:image/png;base64,AQID');
  });

  test('Part.copyWith 只覆盖指定字段并保留 file 字段', () {
    final p = Part.fromJson({
      'type': 'file', 'id': 'prt_f', 'messageID': 'm',
      'mime': 'image/png', 'filename': 'shot.png',
      'url': 'data:image/png;base64,AQID', 'text': 'a',
    });
    final p2 = p.copyWith(text: 'ab');
    expect(p2.text, 'ab');
    expect(p2.mime, 'image/png');
    expect(p2.filename, 'shot.png');
    expect(p2.url, 'data:image/png;base64,AQID');
    final p3 = p.copyWith(state: PartState.completed);
    expect(p3.state, PartState.completed);
    expect(p3.text, 'a');
  });

  test('mimeFromFilename 常见扩展名映射与兜底', () {
    expect(mimeFromFilename('a.png'), 'image/png');
    expect(mimeFromFilename('b.JPG'), 'image/jpeg');
    expect(mimeFromFilename('c.pdf'), 'application/pdf');
    expect(mimeFromFilename('d.md'), 'text/markdown');
    expect(mimeFromFilename('e.json'), 'application/json');
    expect(mimeFromFilename('noext'), 'application/octet-stream');
    expect(mimeFromFilename('x.weird'), 'application/octet-stream');
  });

  test('PendingAttachment.create 超过 10MB 返回 null', () {
    final ok = PendingAttachment.create(
        Uint8List.fromList([1, 2, 3]), 'a.png', 'image/png');
    expect(ok, isNotNull);
    expect(ok!.size, 3);
    expect(ok.dataUrl, 'data:image/png;base64,AQID');

    final big = Uint8List(10 * 1024 * 1024 + 1);
    expect(PendingAttachment.create(big, 'big.bin', 'application/octet-stream'),
        isNull);
  });
```

同时把 `Uint8List` 的 import 加到文件头：

```dart
import 'dart:typed_data';
```

- [ ] **Step 2: 跑测试确认失败**

Run: `cd app && flutter test test/api/models_test.dart`
Expected: FAIL（`mimeFromFilename`、`PendingAttachment` 未定义，`mime`/`filename`/`url`/`copyWith` 不存在）

- [ ] **Step 3: 最小实现**

`app/lib/api/models.dart`：

文件头加 import：

```dart
import 'dart:typed_data';
```

`Part` 类加字段（`output` 字段声明之后）与构造参数（`this.output,` 之后）：

```dart
  final String? mime;
  final String? filename;
  final String? url;
```

构造函数加：

```dart
    this.mime,
    this.filename,
    this.url,
```

`Part` 类内加 `copyWith`（构造函数之后）：

```dart
  Part copyWith({String? text, PartState? state}) => Part(
        id: id,
        type: type,
        messageID: messageID,
        text: text ?? this.text,
        toolName: toolName,
        state: state ?? this.state,
        inputPreview: inputPreview,
        output: output,
        mime: mime,
        filename: filename,
        url: url,
      );
```

`Part.fromJson` 的 return 中（`output: ...` 之后）加：

```dart
      mime: json['mime'] as String?,
      filename: json['filename'] as String?,
      url: json['url'] as String?,
```

文件末尾追加：

```dart
class PendingAttachment {
  static const int maxBytes = 10 * 1024 * 1024;

  final Uint8List bytes;
  final String mime;
  final String filename;

  PendingAttachment(
      {required this.bytes, required this.mime, required this.filename});

  int get size => bytes.length;

  String get dataUrl => 'data:$mime;base64,${base64Encode(bytes)}';

  /// 超过 maxBytes 返回 null，调用方据此拒绝该附件。
  static PendingAttachment? create(
      Uint8List bytes, String filename, String mime) {
    if (bytes.length > maxBytes) return null;
    return PendingAttachment(bytes: bytes, mime: mime, filename: filename);
  }
}

String mimeFromFilename(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  const map = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'bmp': 'image/bmp',
    'heic': 'image/heic',
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'md': 'text/markdown',
    'csv': 'text/csv',
    'html': 'text/html',
    'json': 'application/json',
    'xml': 'application/xml',
    'yaml': 'text/yaml',
    'yml': 'text/yaml',
    'zip': 'application/zip',
  };
  return map[ext] ?? 'application/octet-stream';
}
```

- [ ] **Step 4: 跑测试确认通过**

Run: `cd app && flutter test test/api/models_test.dart`
Expected: PASS（全部用例）

- [ ] **Step 5: 提交**

```bash
git add app/lib/api/models.dart app/test/api/models_test.dart
git commit -m "feat: 数据模型支持附件——PendingAttachment/mimeFromFilename/Part file 字段"
```

---

### Task 2: API 层——`sendPrompt` 支持附件 part 与 60s 超时

**Files:**
- Modify: `app/lib/api/client.dart`
- Test: `app/test/api/client_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `PendingAttachment`（`dataUrl`/`mime`/`filename` getter）
- Produces:
  - `sendPrompt(String sessionId, String text, {String? agent, String? modelID, String? modelProvider, PendingAttachment? attachment})`
  - 内部 `_req`/`_json` 增加可选参数 `{Duration? timeout}`（`null` 时用实例默认）

- [ ] **Step 1: 写失败测试**

在 `app/test/api/client_test.dart` 的 `main()` 末尾追加（文件已 import `dart:convert`，无需新增 import；`PendingAttachment` 来自已 import 的 `models.dart`）：

```dart
  test('sendPrompt 带附件：file part 在前且 data URL 正确，text part 在后', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/prompt_async');
      final parts = (jsonDecode(req.body) as Map<String, dynamic>)['parts'] as List;
      expect(parts.length, 2);
      expect(parts[0]['type'], 'file');
      expect(parts[0]['mime'], 'image/png');
      expect(parts[0]['filename'], 'shot.png');
      expect(parts[0]['url'], 'data:image/png;base64,AQID');
      expect(parts[1], {'type': 'text', 'text': '看图'});
      return http.Response('', 204);
    }));
    await c.sendPrompt('ses_1', '看图',
        attachment: PendingAttachment(
            bytes: Uint8List.fromList([1, 2, 3]), mime: 'image/png', filename: 'shot.png'));
  });

  test('sendPrompt 仅附件无文本：只含 file part', () async {
    final c = clientWith(MockClient((req) async {
      final parts = (jsonDecode(req.body) as Map<String, dynamic>)['parts'] as List;
      expect(parts.length, 1);
      expect(parts[0]['type'], 'file');
      expect(parts[0]['url'], 'data:application/pdf;base64,AQID');
      return http.Response('', 204);
    }));
    await c.sendPrompt('ses_1', '',
        attachment: PendingAttachment(
            bytes: Uint8List.fromList([1, 2, 3]),
            mime: 'application/pdf',
            filename: 'a.pdf'));
  });
```

文件头加 import：

```dart
import 'dart:typed_data';
```

- [ ] **Step 2: 跑测试确认失败**

Run: `cd app && flutter test test/api/client_test.dart`
Expected: FAIL（`sendPrompt` 无 `attachment` 参数）

- [ ] **Step 3: 最小实现**

`app/lib/api/client.dart`：

`_req` 签名与超时行改为：

```dart
  Future<http.Response> _req(String method, String path,
      {Object? body, Duration? timeout}) async {
    final t = timeout ?? this.timeout;
```

方法体内两处 `.timeout(timeout)` 改为 `.timeout(t)`：

```dart
      final streamed = await _http.send(req).timeout(t);
      final resp = await http.Response.fromStream(streamed).timeout(t);
```

`_json` 改为透传：

```dart
  Future<dynamic> _json(String method, String path,
      {Object? body, Duration? timeout}) async {
    final resp = await _req(method, path, body: body, timeout: timeout);
    if (resp.body.isEmpty) return null;
    return jsonDecode(resp.body);
  }
```

`sendPrompt` 整体替换为：

```dart
  Future<void> sendPrompt(String sessionId, String text,
      {String? agent,
      String? modelID,
      String? modelProvider,
      PendingAttachment? attachment}) async {
    final parts = <Map<String, dynamic>>[
      if (attachment != null)
        {
          'type': 'file',
          'mime': attachment.mime,
          'filename': attachment.filename,
          'url': attachment.dataUrl,
        },
      if (text.isNotEmpty) {'type': 'text', 'text': text},
    ];
    final body = <String, dynamic>{'parts': parts};
    if (agent != null) body['agent'] = agent;
    if (modelID != null) {
      body['model'] = {
        'providerID': modelProvider ?? '',
        'modelID': modelID,
      };
    }
    await _json('POST', '/session/$sessionId/prompt_async',
        body: body,
        timeout: attachment != null ? const Duration(seconds: 60) : null);
  }
```

- [ ] **Step 4: 跑测试确认通过**

Run: `cd app && flutter test test/api/client_test.dart`
Expected: PASS（含原有 sendPrompt 用例——`body['parts']` 由固定 List 改为条件 List 后，纯文本路径行为不变）

- [ ] **Step 5: 提交**

```bash
git add app/lib/api/client.dart app/test/api/client_test.dart
git commit -m "feat: sendPrompt 支持附件 file part（base64 data URL），带附件超时放宽 60s"
```

---

### Task 3: 状态层——`AppState.pendingAttachment` 与发送透传

**Files:**
- Modify: `app/lib/state/app_state.dart`
- Test: `app/test/state/app_state_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `PendingAttachment`；Task 1 的 `Part.copyWith`（用于事件合并时保留 file 字段）
- Produces:
  - `AppState` 新增字段 `PendingAttachment? pendingAttachment`
  - `void setAttachment(PendingAttachment? a)`（置值并 notify）
  - `Future<bool> send(String text, {PendingAttachment? attachment})`——成功后清空 `pendingAttachment`，失败保留

- [ ] **Step 1: 写失败测试**

在 `app/test/state/app_state_test.dart` 的 `main()` 末尾追加（沿用文件内 `makeState` 助手；所需 import 均已存在）：

```dart
  test('send 带附件成功后清空 pendingAttachment', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/prompt_async') {
        return http.Response('', 204);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    final att = PendingAttachment(
        bytes: Uint8List.fromList([1]), mime: 'image/png', filename: 'a.png');
    s.setAttachment(att);
    expect(s.pendingAttachment, same(att));
    final ok = await s.send('看图', attachment: att);
    expect(ok, isTrue);
    expect(s.pendingAttachment, isNull);
  });

  test('send 失败时保留 pendingAttachment', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/prompt_async') {
        return http.Response('x', 500);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    final att = PendingAttachment(
        bytes: Uint8List.fromList([1]), mime: 'image/png', filename: 'a.png');
    s.setAttachment(att);
    final ok = await s.send('', attachment: att);
    expect(ok, isFalse);
    expect(s.pendingAttachment, same(att));
  });

  test('message.part.updated 合并 file part 时保留 mime/filename/url', () {
    // 直接验证 Part.copyWith 行为在 AppState 合并路径中的约定：
    // _upsertPart 用 copyWith 重建 part，file 字段不丢失。
    final p = Part(
        id: 'p1', type: 'file', messageID: 'm1',
        mime: 'image/png', filename: 'a.png', url: 'data:image/png;base64,AA==');
    final merged = p.copyWith(text: null);
    expect(merged.mime, 'image/png');
    expect(merged.filename, 'a.png');
    expect(merged.url, 'data:image/png;base64,AA==');
  });
```

文件头加 import：

```dart
import 'dart:typed_data';
```

- [ ] **Step 2: 跑测试确认失败**

Run: `cd app && flutter test test/state/app_state_test.dart`
Expected: FAIL（`pendingAttachment`/`setAttachment` 不存在，`send` 无 `attachment` 参数）

- [ ] **Step 3: 最小实现**

`app/lib/state/app_state.dart`：

字段区（`List<QuestionRequest> pendingQuestions = [];` 之后）加：

```dart
  PendingAttachment? pendingAttachment;
```

`send` 整体替换为：

```dart
  Future<bool> send(String text, {PendingAttachment? attachment}) async {
    if (!connected || activeSessionId == null) return false;
    final sid = activeSessionId!;
    try {
      await _client.sendPrompt(sid, text,
          agent: activeAgent,
          modelID: activeModel,
          modelProvider: activeModelProvider,
          attachment: attachment);
      activeRunning = true;
      pendingAttachment = null;
      notifyListeners();
      return true;
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
      return false;
    }
  }
```

`setAgent` 方法之前加：

```dart
  void setAttachment(PendingAttachment? a) {
    pendingAttachment = a;
    notifyListeners();
  }
```

`_appendPartDelta` 中 `parts[pIdx] = Part(...)` 整块替换为：

```dart
      parts[pIdx] = p.copyWith(text: (p.text ?? '') + delta);
```

`_upsertPart` 中 `parts[pIdx] = Part(...)` 整块替换为：

```dart
      parts[pIdx] = part.copyWith(text: keepLongerText ? old.text : part.text);
```

（`keepLongerText` 的计算与前后逻辑保持不变。）

- [ ] **Step 4: 跑测试确认通过**

Run: `cd app && flutter test test/state/app_state_test.dart`
Expected: PASS（全部用例，包括原有合并/择优用例——copyWith 语义与原重建等价）

- [ ] **Step 5: 提交**

```bash
git add app/lib/state/app_state.dart app/test/state/app_state_test.dart
git commit -m "feat: AppState 支持待发附件状态，发送成功清空失败保留；part 合并保留 file 字段"
```

---

### Task 4: 附件预览 Chip 组件

**Files:**
- Create: `app/lib/widgets/attachment_chip.dart`
- Test: `app/test/widgets/attachment_chip_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `PendingAttachment`
- Produces:
  - `AttachmentChip({Key? key, required PendingAttachment attachment, required VoidCallback onRemove})`
  - 顶层函数 `String formatAttachmentSize(int bytes)`（KB/MB 文案，供 chip 显示）

- [ ] **Step 1: 写失败测试**

创建 `app/test/widgets/attachment_chip_test.dart`：

```dart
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
```

- [ ] **Step 2: 跑测试确认失败**

Run: `cd app && flutter test test/widgets/attachment_chip_test.dart`
Expected: FAIL（文件不存在）

- [ ] **Step 3: 最小实现**

创建 `app/lib/widgets/attachment_chip.dart`：

```dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../api/models.dart';

String formatAttachmentSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class AttachmentChip extends StatelessWidget {
  final PendingAttachment attachment;
  final VoidCallback onRemove;

  const AttachmentChip(
      {super.key, required this.attachment, required this.onRemove});

  bool get _isImage => attachment.mime.startsWith('image/');

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        _thumb(),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(attachment.filename,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(formatAttachmentSize(attachment.size),
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.close, size: 18),
          tooltip: '移除附件',
          onPressed: onRemove,
        ),
      ]),
    );
  }

  Widget _thumb() {
    if (!_isImage) {
      return const Icon(Icons.insert_drive_file, size: 32);
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(attachment.dataUrl.split('base64,').last);
    } on FormatException {
      return const Icon(Icons.broken_image, size: 32);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.memory(bytes,
          width: 40, height: 40, fit: BoxFit.cover, cacheWidth: 80),
    );
  }
}
```

- [ ] **Step 4: 跑测试确认通过**

Run: `cd app && flutter test test/widgets/attachment_chip_test.dart`
Expected: PASS

- [ ] **Step 5: 提交**

```bash
git add app/lib/widgets/attachment_chip.dart app/test/widgets/attachment_chip_test.dart
git commit -m "feat: 附件预览 AttachmentChip（缩略图/文件图标/大小/移除）"
```

---

### Task 5: 输入栏——附件按钮、来源选择、发送接线

**Files:**
- Modify: `app/lib/screens/chat_screen.dart`
- Modify: `app/pubspec.yaml`（加依赖）
- Test: `app/test/screens/chat_screen_test.dart`

**Interfaces:**
- Consumes: Task 1 `PendingAttachment.create`/`mimeFromFilename`；Task 3 `state.setAttachment`/`state.pendingAttachment`/`state.send(text, attachment:)`；Task 4 `AttachmentChip`
- Produces: 输入栏 `Icons.attach_file` 按钮 → 底部菜单（相册/相机/文件）；附件>10MB 拒绝并 SnackBar；`_send` 允许"仅附件无文本"

- [ ] **Step 1: 添加依赖**

Run: `cd app && flutter pub add image_picker file_picker`
Expected: `pubspec.yaml` dependencies 出现 `image_picker` 与 `file_picker`，`flutter pub get` 成功

- [ ] **Step 2: 写失败测试**

`app/test/screens/chat_screen_test.dart` 文件头加 import：

```dart
import 'dart:convert';
import 'package:opencoder/widgets/attachment_chip.dart';
```

并在 `main()` 之前加常量（1x1 透明 PNG，保证 AttachmentChip 内 Image.memory 解码成功）：

```dart
const pngB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
```

在 `main()` 末尾追加：

```dart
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
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session/ses_1/prompt_async') {
        promptBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response('', 204);
      }
      return http.Response('[]', 200);
    });
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (b, o, {onReconnect}) => throw UnimplementedError(),
    );
    await s.connect('100.96.20.17', 4096);
    s.activeSessionId = 'ses_1';
    s.setAttachment(PendingAttachment(
        bytes: base64Decode(pngB64),
        mime: 'image/png',
        filename: 'pic.png'));
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    final parts = promptBody['parts'] as List;
    expect(parts.length, 1);
    expect(parts[0]['type'], 'file');
    expect(s.pendingAttachment, isNull);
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
```

- [ ] **Step 3: 跑测试确认失败**

Run: `cd app && flutter test test/screens/chat_screen_test.dart`
Expected: FAIL（找不到 `Icons.attach_file`、`AttachmentChip`）

- [ ] **Step 4: 最小实现**

`app/lib/screens/chat_screen.dart`：

文件头 import 区整体替换为：

```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../api/models.dart';
import '../state/app_state.dart';
import '../widgets/attachment_chip.dart';
import '../widgets/message_bubble.dart';
import '../widgets/permission_sheet.dart';
import '../widgets/question_sheet.dart';
```

（`dart:io` 供 file_picker 的 `File` 使用。）

`_send` 整体替换为：

```dart
  Future<void> _send() async {
    final text = _input.text.trim();
    final att = widget.state.pendingAttachment;
    if (text.isEmpty && att == null) return;
    _input.clear();
    final ok = await widget.state.send(text, attachment: att);
    if (!mounted) return;
    if (!ok) {
      _input.text = text;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.state.error ?? '发送失败')));
    }
  }
```

`_chooseOptions` 方法之前加以下四个方法：

```dart
  static const int _maxBytes = 10 * 1024 * 1024;

  void _attach() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('相册'),
            onTap: () {
              Navigator.pop(ctx);
              _pickImage(ImageSource.gallery);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('相机'),
            onTap: () {
              Navigator.pop(ctx);
              _pickImage(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.folder),
            title: const Text('文件'),
            onTap: () {
              Navigator.pop(ctx);
              _pickFile();
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final x = await ImagePicker().pickImage(source: source);
      if (x == null) return;
      if (await x.length() > _maxBytes) {
        _toastOverflow();
        return;
      }
      final bytes = await x.readAsBytes();
      _applyAttachment(bytes, x.name, x.mimeType);
    } catch (_) {
      _toastReadFail();
    }
  }

  Future<void> _pickFile() async {
    try {
      final r = await FilePicker.platform.pickFiles();
      final f = r?.files.single;
      if (f == null) return;
      if (f.size > _maxBytes) {
        _toastOverflow();
        return;
      }
      Uint8List bytes;
      if (f.bytes != null) {
        bytes = f.bytes!;
      } else if (f.path != null) {
        bytes = await File(f.path!).readAsBytes();
      } else {
        _toastReadFail();
        return;
      }
      _applyAttachment(bytes, f.name, null);
    } catch (_) {
      _toastReadFail();
    }
  }

  void _applyAttachment(Uint8List bytes, String name, String? mime) {
    final a = PendingAttachment.create(
        bytes, name, mime ?? mimeFromFilename(name));
    if (!mounted) return;
    if (a == null) {
      _toastOverflow();
      return;
    }
    widget.state.setAttachment(a);
  }

  void _toastOverflow() {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('附件超过 10MB 上限')));
  }

  void _toastReadFail() {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('附件读取失败')));
  }
```

`_inputBar` 中 `Row(children: [` 里 `IconButton(icon: const Icon(Icons.tune) ...)` 之后、`Expanded(child: TextField` 之前插入：

```dart
          IconButton(
            icon: const Icon(Icons.attach_file),
            tooltip: '添加附件',
            onPressed: _attach,
          ),
```

`_inputBar` 的 `Column(children: [Row(...)])` 改为：SafeArea 内 Padding 的 child 由 `Row` 改为 `Column(children: [附件 chip 行, 原 Row])`：

```dart
  Widget _inputBar(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(children: [
          if (widget.state.pendingAttachment != null)
            AttachmentChip(
              attachment: widget.state.pendingAttachment!,
              onRemove: () => widget.state.setAttachment(null),
            ),
          Row(children: [
            // ……原 Row 内容完全不变……
          ]),
        ]),
      ),
    );
  }
```

注：`dart:io` 已在上方 import 区引入，无需重复添加。

- [ ] **Step 5: 跑测试确认通过**

Run: `cd app && flutter test test/screens/chat_screen_test.dart`
Expected: PASS（含原有 3 个用例）

- [ ] **Step 6: 提交**

```bash
git add app/lib/screens/chat_screen.dart app/pubspec.yaml app/pubspec.lock app/test/screens/chat_screen_test.dart
git commit -m "feat: 聊天输入栏支持选取附件（相册/相机/文件），10MB 上限，仅附件可发送"
```

---

### Task 6: 历史气泡渲染附件

**Files:**
- Modify: `app/lib/widgets/message_bubble.dart`
- Test: `app/test/widgets/message_bubble_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `Part.mime/filename/url`
- Produces: user 消息中 file part 的渲染——图片：缩略图+点击全屏预览；非图片：文件卡片；非 user 角色不渲染

- [ ] **Step 1: 写失败测试**

先看 `app/test/widgets/message_bubble_test.dart` 现有结构，在其 `main()` 末尾追加（沿用该文件已有的 import；若无 `dart:convert` 则补上）：

```dart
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
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
  });
```

- [ ] **Step 2: 跑测试确认失败**

Run: `cd app && flutter test test/widgets/message_bubble_test.dart`
Expected: FAIL（file part 走 default 分支渲染 `SizedBox.shrink`）

- [ ] **Step 3: 最小实现**

`app/lib/widgets/message_bubble.dart`：

文件头加 import：

```dart
import 'dart:convert';
import 'dart:typed_data';
```

`_partWidget` 的 `switch` 中、`case 'step-start':` 之前加：

```dart
      case 'file':
        if (!isUser) return const SizedBox.shrink();
        return _filePart(context, p);
```

类末尾加两个方法：

```dart
  Widget _filePart(BuildContext context, Part p) {
    final url = p.url ?? '';
    final isImage = (p.mime ?? '').startsWith('image/');
    Uint8List? bytes;
    if (isImage && url.startsWith('data:')) {
      try {
        bytes = base64Decode(url.split('base64,').last);
      } on FormatException {
        bytes = null;
      }
    }
    if (bytes != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: GestureDetector(
          onTap: () => _showImagePreview(context, bytes, p.filename),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(bytes,
                width: 200, fit: BoxFit.cover, cacheWidth: 400),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.insert_drive_file, size: 20),
        const SizedBox(width: 6),
        Flexible(
          child: Text(p.filename ?? '附件',
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }

  void _showImagePreview(
      BuildContext context, Uint8List bytes, String? filename) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(children: [
          Center(
            child: InteractiveViewer(
              maxScale: 4,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ),
        ]),
      ),
    );
  }
```

- [ ] **Step 4: 跑测试确认通过**

Run: `cd app && flutter test test/widgets/message_bubble_test.dart`
Expected: PASS（含原有用例）

- [ ] **Step 5: 提交**

```bash
git add app/lib/widgets/message_bubble.dart app/test/widgets/message_bubble_test.dart
git commit -m "feat: 用户消息气泡渲染附件（图片缩略图全屏预览/文件卡片）"
```

---

### Task 7: 全量验证

**Files:**
- 无新改动（验证 + 修复发现的问题）

**Interfaces:**
- Consumes: Task 1-6 全部产物
- Produces: 全量测试与静态检查通过的代码库

- [ ] **Step 1: 全量测试**

Run: `cd app && flutter test`
Expected: PASS（全部测试文件）

- [ ] **Step 2: 静态检查**

Run: `cd app && flutter analyze`
Expected: `No issues found!`（若报 unused import 等问题，修复后重跑 Step 1-2）

- [ ] **Step 3: 手工验收清单（真机，需用户配合）**

1. `./scripts/ocserve.sh start`，App 连接后新建会话
2. 📎 → 相册 → 选图 → 输入「图里有什么」→ 发送 → AI 能描述图片内容
3. 📎 → 相机 → 拍照 → 仅附件无文字 → 发送 → AI 收到图片
4. 📎 → 文件 → 选 PDF（<10MB）→ 发送 → AI 能总结内容
5. 选 >10MB 文件 → SnackBar「附件超过 10MB 上限」，附件未进入输入栏
6. 断开 Tailscale（或停服务）→ 发送失败 → 输入文字与附件 chip 都还在
7. 重进该会话 → 历史用户消息里图片缩略图可见、可点开全屏

- [ ] **Step 4: 若 Step 1-3 有修复，提交**

```bash
git add -A
git commit -m "fix: 附件功能全量验证问题修复"
```

（若无修复则跳过本步。）
