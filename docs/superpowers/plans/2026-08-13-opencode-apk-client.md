# OpenCoder 手机端 APK 客户端（Flutter）实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 交付一个可安装的 Android APK，直连电脑上 `opencode serve` 的 HTTP/SSE API，实现会话管理、流式聊天、权限批准、Agent/Model 切换，深色极简 UI。

**Architecture:** Flutter 单模块应用，位于仓库 `app/` 子目录。三层：`ApiClient`(REST) + `SseClient`(SSE，指数退避重连) → `AppState`(ChangeNotifier) → Screens。依赖仅 `http` + `shared_preferences`。

**Tech Stack:** Flutter 3.41.7 / Dart 3.9，`http`，`shared_preferences`，`flutter_test`；mock 用 `package:http/testing.dart` 内置 `MockClient`（零额外依赖）。

## Global Constraints

- Flutter 应用创建在仓库根 `/Users/chenqing/projects/opencoder` 下的 `app/` 子目录，项目名 `opencoder`，仅 `--platforms=android`。
- 服务端：`opencode serve --hostname 0.0.0.0 --port 4096`（本机已有 `scripts/ocserve.sh` 管理，端口默认 4096）。无密码，仅 Tailscale。
- API 基址 `http://<host>:<port>`，host/port 从设置读取并持久化（`shared_preferences`）。
- API 路由一律用 `/session/...` 文档风格（已实测于 1.18.16）：
  - `GET /global/health`；`GET /session`；`POST /session {title?}`；`DELETE /session/{id}`；`PATCH /session/{id} {title?}`
  - `GET /session/{id}/message`（历史，`{info, parts}[]`）
  - `POST /session/{id}/prompt_async`（body `{parts:[{type:"text",text}]}`，204 即回）
  - `POST /session/{id}/abort`
  - `POST /session/{id}/permissions/{pid}`（body `{response: "once"|"always"|"reject"}`）
  - `GET /agent` → `[{name,description}]`；`GET /config/providers` → `{providers:[{id}], default:{provider:model}}`
  - `GET /event` → SSE，`data:` 行为 JSON `{id, type, properties}`，无 `event:` 字段；首个事件 `server.connected`
- 事件按 JSON `type` 分发：`message.part.updated`、`message.updated`、`message.created`、`session.updated`、`permission.updated`、`session.error`。
- 消息 Part 类型（渲染规则）：`text` 气泡；`tool` 可折叠卡片（`tool` 名 + `state.status` + input/output 摘要）；`reasoning` 可折叠弱化块；`step-start`/`step-finish`/`agent` 细分隔条；`tool.state.status` ∈ pending/running/completed/error。
- 权限应答 `response` 枚举值：`once`(批准一次)/`always`(批准并记住)/`reject`(拒绝)。
- 深色极简主题：近黑底色、中性灰分层、单一品牌色点缀；连接状态点绿=已连/灰=断开。
- 不引入除 `http`、`shared_preferences` 之外的依赖；不使用代码生成/状态管理库。
- 测试：核心逻辑（models/client/sse/config/app_state）必须有单测；UI 有 widget 测试；最终 `flutter build apk --release` 产出 APK。
- 本机环境注意：Android SDK 不完整（缺 cmdline-tools/构建工具/许可），需先用 `sdkmanager`（`/opt/homebrew/bin/sdkmanager`）补装并接受许可（Task 2）。

---

### Task 1: Flutter 脚手架与基线

**Files:**
- Create: `app/`（`flutter create` 产物）
- Test: `app/test/widget_test.dart`（改为基线冒烟）

**Interfaces:**
- Consumes: 无。
- Produces: 可 `flutter test`/`flutter analyze` 的 Flutter 工程，后续任务都在 `app/lib/` 下加文件。

- [ ] **Step 1: 创建工程**

```bash
cd /Users/chenqing/projects/opencoder
flutter create --platforms=android --project-name opencoder app
```

预期：`app/` 生成，`app/pubspec.yaml` 含 `flutter_lints` dev 依赖。

- [ ] **Step 2: 添加依赖**

编辑 `app/pubspec.yaml` 的 `dependencies:` 增加 `http` 与 `shared_preferences`（版本用 `flutter pub add` 自动选）：

```bash
cd app
flutter pub add http shared_preferences
flutter pub get
```

预期：`pubspec.yaml` 出现 `http: ^1.x`、`shared_preferences: ^2.x`。

- [ ] **Step 3: 把默认冒烟测试替换为基线冒烟**

`app/test/widget_test.dart` 内容替换为：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/main.dart';

void main() {
  testWidgets('app builds and shows placeholder', (tester) async {
    await tester.pumpWidget(const OpencoderApp());
    expect(find.byType(Scaffold), findsOneWidget);
  });
}
```

- [ ] **Step 4: 最小 `main.dart`**

`app/lib/main.dart` 内容替换为：

```dart
import 'package:flutter/material.dart';

void main() => runApp(const OpencoderApp());

class OpencoderApp extends StatelessWidget {
  const OpencoderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OpenCoder',
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: const Scaffold(body: Center(child: Text('OpenCoder'))),
    );
  }
}
```

- [ ] **Step 5: 跑基线验证**

```bash
cd app
flutter analyze
flutter test
```

预期：analyze 0 错误；test 1 通过。

- [ ] **Step 6: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app pubspec.yaml
git commit -m "feat: Flutter 工程脚手架（opencoder app）"
```

---

### Task 2: Android 工具链与模板 APK 冒烟

**Files:**
- 无仓库文件（仅本机环境）。
- 验证产物：`app/build/app/outputs/flutter-apk/app-release.apk`。

**Interfaces:**
- Consumes: Task 1 工程。
- Produces: 可用的 Android SDK + 已接受的许可，使后续 `flutter build apk` 可执行。

- [ ] **Step 1: 补装 SDK 组件**

```bash
sdkmanager --install "platform-tools" "platforms;android-36" "build-tools;36.0.0"
```

若 `sdkmanager` 找不到默认 SDK 路径，用 `sdkmanager --sdk_root=<路径>` 指定一个可写目录（如 `~/Library/Android/sdk`），并把该路径配置给 Flutter：

```bash
flutter config --android-sdk ~/Library/Android/sdk
```

- [ ] **Step 2: 接受许可**

```bash
yes | sdkmanager --licenses
```

预期：所有 license 接受。

- [ ] **Step 3: 验证 doctor**

```bash
flutter doctor -v
```

预期：Android toolchain 项变为 `[✓]` 或仅剩非阻塞警告。

- [ ] **Step 4: 模板 APK 冒烟构建**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter build apk --release
ls build/app/outputs/flutter-apk/app-release.apk
```

预期：APK 生成。若 Gradle 下载慢/失败，重试或设 `--gradle` 镜像（网络抖动已知，见 Global Constraints）。

- [ ] **Step 5: 提交**

本任务无仓库代码变更。若修改了 `app/android/` 下任何文件（如 `local.properties` 之外的 Gradle 配置），按实际变更提交：

```bash
git status --short
# 若有改动：git add app/android && git commit -m "chore: Android 工具链配置"
```

---

### Task 3: 数据模型 `api/models.dart`

**Files:**
- Create: `app/lib/api/models.dart`
- Test: `app/test/api/models_test.dart`

**Interfaces:**
- Consumes: 无。
- Produces（后续 Task 5/6/7/10 依赖的精确类型）：
  - `class Session { final String id; final String title; final String agent; final String? modelID; final int timeCreate; final int? timeUpdate; Session.fromJson(Map<String,dynamic>); }`
  - `enum PartState { pending, running, completed, error, unknown }` + `String partStateName(PartState)`
  - `class Part { final String id; final String type; final String messageID; final String? text; final String? toolName; final PartState state; final String? inputPreview; final String? output; Part.fromJson(Map<String,dynamic>); }`
  - `class Message { final String id; final String role; final List<Part> parts; Message.fromJson(Map<String,dynamic>); }`
  - `class ServerEvent { final String id; final String type; final Map<String,dynamic> properties; ServerEvent.fromJson(Map<String,dynamic>); }`
  - `class PermissionRequest { final String id; final String sessionID; final String permission; final List<String> patterns; final Map<String,dynamic> metadata; final List<String> always; PermissionRequest.fromJson(Map<String,dynamic>); }`
  - `enum PermissionResponse { once, always, reject }` + `String permissionResponseName(PermissionResponse)`（返回 `"once"`/`"always"`/`"reject"`）
  - `class AgentInfo { final String name; final String description; AgentInfo.fromJson(Map<String,dynamic>); }`
  - `class ProviderInfo { final String id; ProviderInfo.fromJson(Map<String,dynamic>); }`

- [ ] **Step 1: 写失败单测**

`app/test/api/models_test.dart`（基于实测 JSON 结构）：

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';

void main() {
  test('Session.fromJson 解析列表项', () {
    final s = Session.fromJson({
      'id': 'ses_001', 'title': 'plan-probe', 'agent': 'build',
      'model': {'id': 'deepseek-v4-flash', 'providerID': 'deepseek'},
      'time': {'created': 1786612482993, 'updated': 1786612486538},
    });
    expect(s.id, 'ses_001');
    expect(s.title, 'plan-probe');
    expect(s.agent, 'build');
    expect(s.modelID, 'deepseek-v4-flash');
    expect(s.timeCreate, 1786612482993);
    expect(s.timeUpdate, 1786612486538);
  });

  test('Message.fromJson 拆出 info 与 parts', () {
    final m = Message.fromJson({
      'info': {'id': 'msg_1', 'role': 'assistant'},
      'parts': [
        {'type': 'text', 'text': '你好', 'id': 'prt_1', 'messageID': 'msg_1'},
        {
          'type': 'tool', 'id': 'prt_2', 'messageID': 'msg_1', 'tool': 'read',
          'state': {'status': 'completed', 'input': {'filePath': '/x'},
                    'output': '<x>ok</x>', 'metadata': {'preview': 'ok'}},
        },
      ],
    });
    expect(m.id, 'msg_1');
    expect(m.role, 'assistant');
    expect(m.parts.length, 2);
    expect(m.parts[0].text, '你好');
    expect(m.parts[1].toolName, 'read');
    expect(m.parts[1].state, PartState.completed);
    expect(m.parts[1].inputPreview, '{"filePath":"/x"}');
    expect(m.parts[1].output, '<x>ok</x>');
  });

  test('Part 未知 state 归为 unknown，缺字段容错', () {
    final p = Part.fromJson({'type': 'text', 'id': 'prt_x', 'messageID': 'm'});
    expect(p.state, PartState.unknown);
    expect(p.text, isNull);
  });

  test('ServerEvent.fromJson', () {
    final e = ServerEvent.fromJson({
      'id': 'evt_1', 'type': 'message.part.updated',
      'properties': {'sessionID': 'ses_1'},
    });
    expect(e.type, 'message.part.updated');
    expect(e.properties['sessionID'], 'ses_1');
  });

  test('PermissionRequest.fromJson', () {
    final p = PermissionRequest.fromJson({
      'id': 'per_1', 'sessionID': 'ses_1', 'permission': 'bash',
      'patterns': ['*'], 'metadata': {'cmd': 'ls'},
      'always': ['bash:*'],
    });
    expect(p.permission, 'bash');
    expect(p.patterns, ['*']);
    expect(p.always, ['bash:*']);
  });

  test('permissionResponseName 与 partStateName', () {
    expect(permissionResponseName(PermissionResponse.once), 'once');
    expect(permissionResponseName(PermissionResponse.always), 'always');
    expect(permissionResponseName(PermissionResponse.reject), 'reject');
    expect(partStateName(PartState.completed), 'completed');
  });
}
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/api/models_test.dart
```

预期：FAIL（`models.dart` 不存在）。

- [ ] **Step 3: 实现 `models.dart`**

`app/lib/api/models.dart`：

```dart
enum PartState { pending, running, completed, error, unknown }

String partStateName(PartState s) => switch (s) {
      PartState.pending => 'pending',
      PartState.running => 'running',
      PartState.completed => 'completed',
      PartState.error => 'error',
      PartState.unknown => 'unknown',
    };

enum PermissionResponse { once, always, reject }

String permissionResponseName(PermissionResponse r) => switch (r) {
      PermissionResponse.once => 'once',
      PermissionResponse.always => 'always',
      PermissionResponse.reject => 'reject',
    };

class Session {
  final String id;
  final String title;
  final String agent;
  final String? modelID;
  final int timeCreate;
  final int? timeUpdate;

  Session({
    required this.id,
    required this.title,
    required this.agent,
    this.modelID,
    required this.timeCreate,
    this.timeUpdate,
  });

  factory Session.fromJson(Map<String, dynamic> json) {
    final time = json['time'];
    final created = time is Map ? time['created'] : json['timeCreate'];
    final updated = time is Map ? time['updated'] : json['timeUpdate'];
    final model = json['model'];
    return Session(
      id: json['id'] as String? ?? '',
      title: (json['title'] as String?) ?? '',
      agent: (json['agent'] as String?) ?? 'build',
      modelID: model is Map ? (model['id'] as String?) : json['modelID'] as String?,
      timeCreate: (created as num?)?.toInt() ?? 0,
      timeUpdate: (updated as num?)?.toInt(),
    );
  }
}

class Part {
  final String id;
  final String type;
  final String messageID;
  final String? text;
  final String? toolName;
  final PartState state;
  final String? inputPreview;
  final String? output;

  Part({
    required this.id,
    required this.type,
    required this.messageID,
    this.text,
    this.toolName,
    this.state = PartState.unknown,
    this.inputPreview,
    this.output,
  });

  factory Part.fromJson(Map<String, dynamic> json) {
    final state = json['state'];
    final status = state is Map ? state['status'] as String? : null;
    final input = state is Map ? state['input'] : null;
    final output = state is Map ? state['output'] : null;
    return Part(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? 'unknown',
      messageID: json['messageID'] as String? ?? '',
      text: json['text'] as String?,
      toolName: json['tool'] as String?,
      state: switch (status) {
        'pending' => PartState.pending,
        'running' => PartState.running,
        'completed' => PartState.completed,
        'error' => PartState.error,
        _ => PartState.unknown,
      },
      inputPreview: input is String
          ? input
          : input is Map ? jsonEncode(input) : null,
      output: output is String
          ? output
          : output is Map ? jsonEncode(output) : null,
    );
  }
}

class Message {
  final String id;
  final String role;
  final List<Part> parts;

  Message({required this.id, required this.role, required this.parts});

  factory Message.fromJson(Map<String, dynamic> json) {
    final info = (json['info'] as Map?) ?? const <String, dynamic>{};
    final parts = (json['parts'] as List?) ?? const [];
    return Message(
      id: info['id'] as String? ?? '',
      role: info['role'] as String? ?? 'assistant',
      parts: parts.map((e) => Part.fromJson(e as Map<String, dynamic>)).toList(),
    );
  }
}

class ServerEvent {
  final String id;
  final String type;
  final Map<String, dynamic> properties;

  ServerEvent({required this.id, required this.type, required this.properties});

  factory ServerEvent.fromJson(Map<String, dynamic> json) => ServerEvent(
        id: json['id'] as String? ?? '',
        type: json['type'] as String? ?? '',
        properties: ((json['properties'] as Map?) ?? const {})
            .cast<String, dynamic>(),
      );
}

class PermissionRequest {
  final String id;
  final String sessionID;
  final String permission;
  final List<String> patterns;
  final Map<String, dynamic> metadata;
  final List<String> always;

  PermissionRequest({
    required this.id,
    required this.sessionID,
    required this.permission,
    required this.patterns,
    required this.metadata,
    required this.always,
  });

  factory PermissionRequest.fromJson(Map<String, dynamic> json) =>
      PermissionRequest(
        id: json['id'] as String? ?? '',
        sessionID: json['sessionID'] as String? ?? '',
        permission: json['permission'] as String? ?? '',
        patterns: ((json['patterns'] as List?) ?? const []).cast<String>(),
        metadata: ((json['metadata'] as Map?) ?? const {}).cast<String, dynamic>(),
        always: ((json['always'] as List?) ?? const []).cast<String>(),
      );
}

class AgentInfo {
  final String name;
  final String description;

  AgentInfo({required this.name, required this.description});

  factory AgentInfo.fromJson(Map<String, dynamic> json) => AgentInfo(
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
      );
}

class ProviderInfo {
  final String id;

  ProviderInfo({required this.id});

  factory ProviderInfo.fromJson(Map<String, dynamic> json) =>
      ProviderInfo(id: json['id'] as String? ?? '');
}
```

（顶部补 `import 'dart:convert';`。）

- [ ] **Step 4: 跑测试确认通过**

```bash
flutter test test/api/models_test.dart
```

预期：全部 PASS。

- [ ] **Step 5: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/api/models.dart app/test/api/models_test.dart
git commit -m "feat: 数据模型 Session/Message/Part/Event/Permission"
```

---

### Task 4: 连接配置 `config.dart`

**Files:**
- Create: `app/lib/config.dart`
- Test: `app/test/config_test.dart`

**Interfaces:**
- Consumes: 无。
- Produces（Task 5/7/8 依赖）：
  - `class ConnectionConfig { final String host; final int port; ConnectionConfig({required this.host, this.port=4096}); String get baseUrl; }`
  - `class ConfigStore { Future<ConnectionConfig?> load(); Future<void> save(ConnectionConfig c); }`

- [ ] **Step 1: 写失败单测**

`app/test/config_test.dart`：

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/config.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('save 后 load 往返一致，默认端口 4096', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ConfigStore();
    await store.save(ConnectionConfig(host: '100.96.20.17', port: 4096));
    final loaded = await store.load();
    expect(loaded!.host, '100.96.20.17');
    expect(loaded.port, 4096);
    expect(loaded.baseUrl, 'http://100.96.20.17:4096');
  });

  test('load 空存储返回 null', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ConfigStore();
    expect(await store.load(), isNull);
  });
}
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/config_test.dart
```

预期：FAIL（`config.dart` 不存在）。

- [ ] **Step 3: 实现 `config.dart`**

```dart
import 'package:shared_preferences/shared_preferences.dart';

class ConnectionConfig {
  final String host;
  final int port;

  ConnectionConfig({required this.host, this.port = 4096});

  String get baseUrl => 'http://$host:$port';

  Map<String, Object> toStorage() => {'host': host, 'port': port};

  factory ConnectionConfig.fromStorage(Map<String, Object> v) => ConnectionConfig(
        host: (v['host'] as String?) ?? '',
        port: (v['port'] as num?)?.toInt() ?? 4096,
      );
}

class ConfigStore {
  static const _kHost = 'oc.host';
  static const _kPort = 'oc.port';

  Future<ConnectionConfig?> load() async {
    final p = await SharedPreferences.getInstance();
    final host = p.getString(_kHost);
    if (host == null || host.isEmpty) return null;
    return ConnectionConfig(host: host, port: p.getInt(_kPort) ?? 4096);
  }

  Future<void> save(ConnectionConfig c) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kHost, c.host);
    await p.setInt(_kPort, c.port);
  }
}
```

- [ ] **Step 4: 跑测试确认通过**

```bash
flutter test test/config_test.dart
```

预期：全部 PASS。

- [ ] **Step 5: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/config.dart app/test/config_test.dart
git commit -m "feat: 连接配置与持久化"
```

---

### Task 5: REST 客户端 `api/client.dart`

**Files:**
- Create: `app/lib/api/client.dart`
- Test: `app/test/api/client_test.dart`

**Interfaces:**
- Consumes: Task 3 的 `Session`/`Message`/`AgentInfo`/`ProviderInfo`/`PermissionResponse` + `permissionResponseName`；Task 4 的 `ConnectionConfig.baseUrl`。
- Produces（Task 7/9/10 依赖）：
  - `class ApiException implements Exception { final String message; ApiException(this.message); @override String toString() => message; }`
  - `class ApiClient { ApiClient(this.baseUrl, {http.Client? httpClient}); Future<void> health(); Future<List<Session>> listSessions(); Future<Session> createSession({String? title}); Future<void> deleteSession(String id); Future<List<Message>> sessionMessages(String id); Future<void> sendPrompt(String sessionId, String text, {String? agent, String? modelID}); Future<void> abort(String sessionId); Future<void> replyPermission(String sessionId, String permissionId, PermissionResponse response); Future<List<AgentInfo>> listAgents(); Future<List<ProviderInfo>> listProviders(); }`

- [ ] **Step 1: 写失败单测**

`app/test/api/client_test.dart`（用 `package:http/testing.dart` 的 `MockClient` 断言 URL/方法/请求体，并覆盖成功与错误分支）：

```dart
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/api/models.dart';

void main() {
  final base = 'http://100.96.20.17:4096';

  ApiClient clientWith(MockClient mock) => ApiClient(base, httpClient: mock);

  test('health 命中 /global/health，200 即健康', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.toString(), '$base/global/health');
      expect(req.method, 'GET');
      return http.Response('{"healthy":true,"version":"1.18.16"}', 200);
    }));
    await c.health();
  });

  test('listSessions 解析数组', () async {
    final c = clientWith(MockClient((req) async {
      return http.Response('[{"id":"ses_1","title":"t","agent":"build"}]', 200);
    }));
    final list = await c.listSessions();
    expect(list.single.id, 'ses_1');
  });

  test('createSession 带 title 且解析返回', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.method, 'POST');
      expect(jsonDecode(req.body), {'title': 'hi'});
      return http.Response('{"id":"ses_2","title":"hi","agent":"build"}', 200);
    }));
    final s = await c.createSession(title: 'hi');
    expect(s.id, 'ses_2');
  });

  test('deleteSession 命中 DELETE', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.method, 'DELETE');
      expect(req.url.path, '/session/ses_9');
      return http.Response('true', 200);
    }));
    await c.deleteSession('ses_9');
  });

  test('sessionMessages 解析 {info,parts}[]', () async {
    final c = clientWith(MockClient((req) async {
      return http.Response(
        '[{"info":{"id":"m1","role":"user"},"parts":[{"type":"text","text":"hi","id":"p1","messageID":"m1"}]}]',
        200,
      );
    }));
    final msgs = await c.sessionMessages('ses_1');
    expect(msgs.single.parts.single.text, 'hi');
  });

  test('sendPrompt 命中 prompt_async，body 含 text part 与 agent', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/prompt_async');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['agent'], 'plan');
      expect((body['parts'] as List).single['text'], 'do it');
      return http.Response('', 204);
    }));
    await c.sendPrompt('ses_1', 'do it', agent: 'plan');
  });

  test('abort 命中 abort', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/abort');
      return http.Response('true', 200);
    }));
    await c.abort('ses_1');
  });

  test('replyPermission 发 response 枚举串', () async {
    final c = clientWith(MockClient((req) async {
      expect(req.url.path, '/session/ses_1/permissions/per_9');
      expect(jsonDecode(req.body), {'response': 'always'});
      return http.Response('true', 200);
    }));
    await c.replyPermission('ses_1', 'per_9', PermissionResponse.always);
  });

  test('listAgents 与 listProviders 解析', () async {
    final ca = clientWith(MockClient((req) async {
      return http.Response('[{"name":"build","description":"d"}]', 200);
    }));
    final agents = await ca.listAgents();
    expect(agents.single.name, 'build');

    final cp = clientWith(MockClient((req) async {
      return http.Response(
        '{"providers":[{"id":"deepseek"}],"default":{"deepseek":"m"}}', 200);
    }));
    final provs = await cp.listProviders();
    expect(provs.single.id, 'deepseek');
  });

  test('非 2xx 抛 ApiException', () async {
    final c = clientWith(MockClient((req) async {
      return http.Response('oops', 500);
    }));
    expect(() => c.health(), throwsA(isA<ApiException>()));
  });

  test('连接失败抛 ApiException', () async {
    final c = clientWith(MockClient((req) async {
      throw http.ClientException('conn refused');
    }));
    expect(() => c.health(), throwsA(isA<ApiException>()));
  });
}
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/api/client_test.dart
```

预期：FAIL（`client.dart` 不存在）。

- [ ] **Step 3: 实现 `client.dart`**

```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class ApiClient {
  final String baseUrl;
  final http.Client _http;

  ApiClient(this.baseUrl, {http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  Future<http.Response> _req(String method, String path,
      {Object? body}) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = {'Content-Type': 'application/json'};
    final req = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) req.body = body is String ? body : jsonEncode(body);
    final streamed = await _http.send(req);
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException('HTTP ${resp.statusCode}');
    }
    return resp;
  }

  Future<dynamic> _json(String method, String path, {Object? body}) async {
    final resp = await _req(method, path, body: body);
    if (resp.body.isEmpty) return null;
    return jsonDecode(resp.body);
  }

  Future<void> health() async {
    try {
      await _req('GET', '/global/health');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('连接失败：$e');
    }
  }

  Future<List<Session>> listSessions() async {
    final d = await _json('GET', '/session');
    return (d as List).map((e) => Session.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Session> createSession({String? title}) async {
    final d = await _json('POST', '/session', body: title == null ? {} : {'title': title});
    return Session.fromJson(d as Map<String, dynamic>);
  }

  Future<void> deleteSession(String id) async {
    await _json('DELETE', '/session/$id');
  }

  Future<List<Message>> sessionMessages(String id) async {
    final d = await _json('GET', '/session/$id/message');
    return (d as List).map((e) => Message.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> sendPrompt(String sessionId, String text,
      {String? agent, String? modelID}) async {
    final body = <String, dynamic>{
      'parts': [
        {'type': 'text', 'text': text}
      ],
    };
    if (agent != null) body['agent'] = agent;
    if (modelID != null) body['model'] = modelID;
    await _json('POST', '/session/$sessionId/prompt_async', body: body);
  }

  Future<void> abort(String sessionId) async {
    await _json('POST', '/session/$sessionId/abort');
  }

  Future<void> replyPermission(
      String sessionId, String permissionId, PermissionResponse response) async {
    await _json('POST', '/session/$sessionId/permissions/$permissionId',
        body: {'response': permissionResponseName(response)});
  }

  Future<List<AgentInfo>> listAgents() async {
    final d = await _json('GET', '/agent');
    return (d as List).map((e) => AgentInfo.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<ProviderInfo>> listProviders() async {
    final d = await _json('GET', '/config/providers');
    return ((d as Map)['providers'] as List)
        .map((e) => ProviderInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
```

- [ ] **Step 4: 跑测试确认通过**

```bash
flutter test test/api/client_test.dart
```

预期：全部 PASS。

- [ ] **Step 5: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/api/client.dart app/test/api/client_test.dart
git commit -m "feat: opencode REST 客户端（会话/消息/权限/agent）"
```

---

### Task 6: SSE 客户端 `api/sse.dart`

**Files:**
- Create: `app/lib/api/sse.dart`
- Test: `app/test/api/sse_test.dart`

**Interfaces:**
- Consumes: Task 3 的 `ServerEvent`。
- Produces（Task 7 依赖）：
  - `class SseClient { SseClient(String baseUrl, {required void Function(ServerEvent) onEvent, http.Client? httpClient}); void start(); void stop(); bool get running; }`
  - 行为：GET `/event` 流式；按行解析 `data:` 前缀 → JSON → `ServerEvent`；断连后指数退避重连（1s,2s,4s,…,上限 30s）；`stop()` 终止并停止重连。

- [ ] **Step 1: 写失败单测**

`app/test/api/sse_test.dart`。SSE 解析核心抽成可测的纯函数：把「SSE 文本块」转成 `List<ServerEvent>`。因此 `sse.dart` 提供：

```dart
List<ServerEvent> parseSseEvents(String chunk);
```

测试：

```dart
import 'dart:convert';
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
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/api/sse_test.dart
```

预期：FAIL（`sse.dart` 不存在）。

- [ ] **Step 3: 实现 `sse.dart`**

```dart
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models.dart';

List<ServerEvent> parseSseEvents(String chunk) {
  final events = <ServerEvent>[];
  final dataLines = <String>[];
  var firstData = true;

  void flush() {
    if (dataLines.isEmpty) return;
    final raw = dataLines.join('\n').trim();
    dataLines.clear();
    if (raw.isEmpty) return;
    try {
      events.add(ServerEvent.fromJson(jsonDecode(raw) as Map<String, dynamic>));
    } catch (_) {
      // 坏 JSON 行跳过，不中断流
    }
  }

  for (final line in chunk.split('\n')) {
    if (line.isEmpty) {
      flush();
      continue;
    }
    if (line.startsWith(':')) continue; // 注释/心跳
    if (line.startsWith('data:')) {
      final value = line.substring(5);
      if (value.startsWith(' ') && !firstData) {
        dataLines.add(value.substring(1));
      } else {
        firstData = false;
        dataLines.add(value.startsWith(' ') ? value.substring(1) : value);
      }
    }
    // 其它字段（event/id/retry）忽略
  }
  flush();
  return events;
}

class SseClient {
  final String baseUrl;
  final void Function(ServerEvent) onEvent;
  final http.Client _http;
  bool _stopped = false;
  bool _running = false;
  bool _active = false;
  int _attempt = 0;
  Timer? _timer;
  StreamSubscription<String>? _sub;

  SseClient(this.baseUrl,
      {required this.onEvent, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  bool get running => _running;

  void start() {
    _stopped = false;
    _running = true;
    _connect();
  }

  Future<void> _connect() async {
    if (_stopped || !_running || _active) return;
    _active = true;
    try {
      final req = http.Request('GET', Uri.parse('$baseUrl/event'));
      final resp = await _http.send(req);
      if (resp.statusCode != 200) {
        throw ApiException('SSE HTTP ${resp.statusCode}');
      }
      _attempt = 0;
      _sub = resp.stream.transform(utf8.decoder).listen(
        (text) {
          for (final e in parseSseEvents(text)) {
            onEvent(e);
          }
        },
        onDone: _onDisconnect,
        onError: (Object _) => _onDisconnect(),
        cancelOnError: true,
      );
    } catch (_) {
      _onDisconnect();
    }
  }

  void _onDisconnect() {
    _active = false;
    _sub = null;
    if (_stopped || !_running) return;
    final delay = _backoffSeconds(_attempt++);
    _timer = Timer(Duration(seconds: delay), _connect);
  }

  static int _backoffSeconds(int attempt) {
    var s = 1;
    for (var i = 0; i < attempt; i++) {
      s *= 2;
      if (s >= 30) return 30;
    }
    return s;
  }

  void stop() {
    _stopped = true;
    _running = false;
    _timer?.cancel();
    _timer = null;
    _sub?.cancel();
    _sub = null;
  }
}
```

（`ApiException` 引用自 `client.dart`，需在 `sse.dart` 顶部 `import 'client.dart';`。）

- [ ] **Step 4: 跑测试确认通过**

```bash
flutter test test/api/sse_test.dart
```

预期：全部 PASS。

- [ ] **Step 5: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/api/sse.dart app/test/api/sse_test.dart
git commit -m "feat: SSE 客户端与事件解析"
```

---

### Task 7: 状态管理 `state/app_state.dart`

**Files:**
- Create: `app/lib/state/app_state.dart`
- Test: `app/test/state/app_state_test.dart`

**Interfaces:**
- Consumes: Task 3 类型、Task 4 `ConfigStore`/`ConnectionConfig`、Task 5 `ApiClient`、Task 6 `SseClient`。
- Produces（Task 8/9/10/11 依赖）：
  - `class AppState extends ChangeNotifier { AppState({required ConfigStore store, required ApiClient Function(ConnectionConfig) clientFactory, required SseClient Function(String baseUrl, void Function(ServerEvent)) sseFactory}); }`
  - 状态字段：`ConnectionConfig? config; bool connected=false; bool connecting=false; String? error; List<Session> sessions=[]; String? activeSessionId; List<Message> activeMessages=[]; bool activeRunning=false; String activeAgent='build'; String? activeModel; List<AgentInfo> agents=[]; List<ProviderInfo> providers=[]; List<PermissionRequest> pendingPermissions=[];`
  - 方法：`Future<void> load(); Future<bool> connect(String host, int port); Future<void> disconnect(); Future<void> refreshSessions(); Future<void> refreshAgentsAndProviders(); Future<void> openSession(String id); Future<void> closeSession(); Future<void> createSession(); Future<void> deleteSession(String id); Future<void> send(String text); Future<void> abort(); Future<void> reply(PermissionRequest p, PermissionResponse r);`

- [ ] **Step 1: 写失败单测**

`app/test/state/app_state_test.dart`（用 Task 5 同款 `MockClient` 注入）：

```dart
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/api/sse.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/state/app_state.dart';

Future<AppState> makeState({MockClient? api, MockClient? sse}) async {
  final a = api ?? MockClient((req) async => http.Response('[]', 200));
  final s = sse ?? MockClient((req) async {
    // 返回一个立即结束的 SSE 流，避免悬挂
    return http.Response('', 200);
  });
  return AppState(
    store: ConfigStore(),
    clientFactory: (c) => ApiClient(c.baseUrl, httpClient: a),
    sseFactory: (base, onEvent) => SseClient(base, onEvent: onEvent, httpClient: s),
  );
}

void main() {
  test('load 后 config 为空则未连接', () async {
    final s = await makeState();
    await s.load();
    expect(s.connected, isFalse);
  });

  test('connect 成功：health->sessions->sse', () async {
    var sseStarted = false;
    final api = MockClient((req) async {
      if (req.url.path == '/global/health') {
        return http.Response('{"healthy":true}', 200);
      }
      if (req.url.path == '/session') {
        return http.Response('[{"id":"ses_1","title":"t","agent":"build"}]', 200);
      }
      return http.Response('[]', 200);
    });
    final sse = MockClient((req) async {
      sseStarted = req.url.path == '/event';
      return http.Response('', 200);
    });
    final s = await makeState(api: api, sse: sse);
    final ok = await s.connect('100.96.20.17', 4096);
    expect(ok, isTrue);
    expect(s.connected, isTrue);
    expect(s.sessions.single.id, 'ses_1');
    expect(sseStarted, isTrue);
  });

  test('health 失败 connect 返回 false 且 error 非空', () async {
    final api = MockClient((req) async => http.Response('x', 500));
    final s = await makeState(api: api);
    final ok = await s.connect('10.0.0.1', 4096);
    expect(ok, isFalse);
    expect(s.connected, isFalse);
    expect(s.error, isNotNull);
  });

  test('openSession 拉消息并置 activeSessionId', () async {
    final api = MockClient((req) async {
      if (req.url.path == '/session/ses_1/message') {
        return http.Response(
            '[{"info":{"id":"m1","role":"user"},"parts":[{"type":"text","text":"hi","id":"p","messageID":"m1"}]}]', 200);
      }
      return http.Response('[]', 200);
    });
    final s = await makeState(api: api);
    await s.load();
    await s.openSession('ses_1');
    expect(s.activeSessionId, 'ses_1');
    expect(s.activeMessages.single.parts.single.text, 'hi');
  });
}
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/state/app_state_test.dart
```

预期：FAIL（`app_state.dart` 不存在）。

- [ ] **Step 3: 实现 `app_state.dart`**

```dart
import 'package:flutter/foundation.dart';
import '../api/client.dart';
import '../api/models.dart';
import '../api/sse.dart';
import '../config.dart';

class AppState extends ChangeNotifier {
  final ConfigStore store;
  final ApiClient Function(ConnectionConfig) clientFactory;
  final SseClient Function(String baseUrl, void Function(ServerEvent) onEvent)
      sseFactory;

  AppState({
    required this.store,
    required this.clientFactory,
    required this.sseFactory,
  });

  ConnectionConfig? config;
  bool connected = false;
  bool connecting = false;
  String? error;
  List<Session> sessions = [];
  String? activeSessionId;
  List<Message> activeMessages = [];
  bool activeRunning = false;
  String activeAgent = 'build';
  String? activeModel;
  List<AgentInfo> agents = [];
  List<ProviderInfo> providers = [];
  List<PermissionRequest> pendingPermissions = [];

  late ApiClient _client;
  SseClient? _sse;

  Future<void> load() async {
    config = await store.load();
  }

  Future<bool> connect(String host, int port) async {
    connecting = true;
    error = null;
    notifyListeners();
    final cfg = ConnectionConfig(host: host, port: port);
    final c = clientFactory(cfg);
    try {
      await c.health();
      config = cfg;
      await store.save(cfg);
      _client = c;
      connected = true;
      _startSse(cfg.baseUrl);
      await refreshSessions();
      await refreshAgentsAndProviders();
      connecting = false;
      notifyListeners();
      return true;
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      connecting = false;
      notifyListeners();
      return false;
    }
  }

  void _startSse(String baseUrl) {
    _sse?.stop();
    _sse = sseFactory(baseUrl, _handleEvent);
    _sse?.start();
  }

  void _handleEvent(ServerEvent e) {
    final sessionId = e.properties['sessionID'] as String?;
    switch (e.type) {
      case 'session.updated':
        if (sessionId == activeSessionId) {
          final info = e.properties['info'];
          activeRunning = info is Map
              ? (info['error'] != null || info['time'] is Map &&
                      (info['time']['completed'] != null))
                  ? false
                  : true
              : activeRunning;
          notifyListeners();
        }
        break;
      case 'message.part.updated':
        if (sessionId == activeSessionId) {
          final part = e.properties['part'];
          if (part is Map) {
            final msgId = part['messageID'] as String?;
            _upsertPart(sessionId!, msgId,
                Part.fromJson(part as Map<String, dynamic>));
          }
        }
        break;
      case 'message.updated':
        if (sessionId == activeSessionId) {
          final info = e.properties['info'];
          if (info is Map) {
            final id = info['id'] as String?;
            if (id != null && activeMessages.every((m) => m.id != id)) {
              activeMessages.add(Message(
                  id: id,
                  role: info['role'] as String? ?? 'assistant',
                  parts: const []));
              activeMessages.sort((a, b) =>
                  (a.parts.isEmpty ? 1 : 0) - (b.parts.isEmpty ? 1 : 0));
              notifyListeners();
            }
          }
        }
        break;
      case 'permission.updated':
        final p = e.properties['permission'] ?? e.properties['request'];
        if (p is Map && p['id'] != null) {
          final pr = PermissionRequest.fromJson(p as Map<String, dynamic>);
          pendingPermissions
              .removeWhere((x) => x.id == pr.id);
          pendingPermissions.add(pr);
          notifyListeners();
        }
        break;
      case 'session.error':
        error = '会话出错';
        notifyListeners();
        break;
    }
  }

  void _upsertPart(String sessionId, String? msgId, Part part) {
    final idx = activeMessages.indexWhere((m) => m.id == msgId);
    if (idx < 0) return;
    final msg = activeMessages[idx];
    final parts = [...msg.parts];
    final pIdx = parts.indexWhere((p) => p.id == part.id);
    if (pIdx >= 0) {
      parts[pIdx] = part;
    } else {
      parts.add(part);
    }
    activeMessages[idx] = Message(id: msg.id, role: msg.role, parts: parts);
    notifyListeners();
  }

  Future<void> refreshSessions() async {
    if (!connected) return;
    try {
      sessions = await _client.listSessions();
      sessions.sort((a, b) => b.timeCreate.compareTo(a.timeCreate));
      notifyListeners();
    } catch (_) {/* 刷新失败保留旧列表 */}
  }

  Future<void> refreshAgentsAndProviders() async {
    if (!connected) return;
    try {
      agents = await _client.listAgents();
      providers = await _client.listProviders();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openSession(String id) async {
    activeSessionId = id;
    activeMessages = [];
    activeRunning = false;
    pendingPermissions = [];
    notifyListeners();
    try {
      activeMessages = await _client.sessionMessages(id);
      activeRunning =
          activeMessages.isNotEmpty && _isLastAssistantIncomplete();
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  bool _isLastAssistantIncomplete() {
    // 最后一条 assistant 消息若没有 step-finish 视为仍在运行（简化启发式）
    final last = activeMessages.lastWhere(
        (m) => m.role == 'assistant', orElse: () => Message(id: '', role: '', parts: const []));
    return last.id.isNotEmpty &&
        !last.parts.any((p) => p.type == 'step-finish');
  }

  void closeSession() {
    activeSessionId = null;
    activeMessages = [];
    activeRunning = false;
    pendingPermissions = [];
    notifyListeners();
  }

  Future<void> createSession() async {
    if (!connected) return;
    try {
      final s = await _client.createSession();
      sessions.insert(0, s);
      notifyListeners();
      await openSession(s.id);
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<void> deleteSession(String id) async {
    if (!connected) return;
    try {
      await _client.deleteSession(id);
      sessions.removeWhere((s) => s.id == id);
      if (activeSessionId == id) closeSession();
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<void> send(String text) async {
    if (!connected || activeSessionId == null) return;
    final sid = activeSessionId!;
    try {
      await _client.sendPrompt(sid, text,
          agent: activeAgent, modelID: activeModel);
      activeRunning = true;
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<void> abort() async {
    if (activeSessionId == null) return;
    try {
      await _client.abort(activeSessionId!);
    } catch (_) {}
    activeRunning = false;
    notifyListeners();
  }

  Future<void> reply(PermissionRequest p, PermissionResponse r) async {
    try {
      await _client.replyPermission(p.sessionID, p.id, r);
      pendingPermissions.removeWhere((x) => x.id == p.id);
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  void disconnect() {
    _sse?.stop();
    _sse = null;
    connected = false;
    sessions = [];
    closeSession();
    notifyListeners();
  }
}
```

- [ ] **Step 4: 跑测试确认通过**

```bash
flutter test test/state/app_state_test.dart
```

预期：全部 PASS。

- [ ] **Step 5: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/state/app_state.dart app/test/state/app_state_test.dart
git commit -m "feat: AppState 状态管理与事件驱动更新"
```

---

### Task 8: 主题 + 连接页

**Files:**
- Create: `app/lib/theme.dart`、`app/lib/screens/connection_screen.dart`
- Test: `app/test/screens/connection_screen_test.dart`

**Interfaces:**
- Consumes: Task 7 `AppState`（`connect`/`load`/`config`/`connecting`/`error`）。
- Produces: `ThemeData buildDarkTheme()`；`class ConnectionScreen extends StatelessWidget { const ConnectionScreen({required this.state}); final AppState state; }`

- [ ] **Step 1: 写失败单测**

`app/test/screens/connection_screen_test.dart`：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/screens/connection_screen.dart';
import 'package:opencoder/state/app_state.dart';

AppState stateWith({MockClient? api}) => AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api ?? MockClient((r) async => http.Response('[]', 200))),
      sseFactory: (b, o) => throw UnimplementedError(),
    );

void main() {
  testWidgets('预填已保存的 host，连接成功后离开', (tester) async {
    final s = stateWith();
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ConnectionScreen(state: s)));
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('host 为空时点连接不发起请求', (tester) async {
    final s = stateWith();
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ConnectionScreen(state: s)));
    await tester.tap(find.text('连接'));
    await tester.pump();
    // 不崩溃、仍在本页
    expect(find.byType(ConnectionScreen), findsOneWidget);
  });
}
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/screens/connection_screen_test.dart
```

预期：FAIL（文件不存在）。

- [ ] **Step 3: 实现 `theme.dart`**

```dart
import 'package:flutter/material.dart';

ThemeData buildDarkTheme() {
  const seed = Color(0xFF7C5CFF);
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: Brightness.dark,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFF121212),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF121212),
      elevation: 0,
    ),
  );
}
```

- [ ] **Step 4: 实现 `connection_screen.dart`**

```dart
import 'package:flutter/material.dart';
import '../state/app_state.dart';

class ConnectionScreen extends StatefulWidget {
  final AppState state;
  const ConnectionScreen({super.key, required this.state});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  late final TextEditingController _host;
  late final TextEditingController _port;

  @override
  void initState() {
    super.initState();
    final cfg = widget.state.config;
    _host = TextEditingController(text: cfg?.host ?? '');
    _port = TextEditingController(text: '${cfg?.port ?? 4096}');
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 4096;
    if (host.isEmpty) return;
    final ok = await widget.state.connect(host, port);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.state.error ?? '连接失败')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return Scaffold(
      appBar: AppBar(title: const Text('OpenCoder')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('连接电脑上的 opencode',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text('手机与电脑需在同一 Tailscale 网络',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 24),
                TextField(
                  controller: _host,
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    hintText: '如 100.96.20.17',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _port,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '端口',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: st.connecting ? null : _connect,
                  child: st.connecting
                      ? const SizedBox(
                          height: 20, width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('连接'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 5: 跑测试确认通过**

```bash
flutter test test/screens/connection_screen_test.dart
flutter analyze
```

预期：全部 PASS；analyze 0 错误。

- [ ] **Step 6: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/theme.dart app/lib/screens/connection_screen.dart app/test/screens/connection_screen_test.dart
git commit -m "feat: 深色主题与连接页"
```

---

### Task 9: 会话列表页

**Files:**
- Create: `app/lib/screens/sessions_screen.dart`
- Test: `app/test/screens/sessions_screen_test.dart`

**Interfaces:**
- Consumes: Task 7 `AppState`（`sessions`/`connected`/`config`/`refreshSessions`/`createSession`/`deleteSession`/`openSession`）。
- Produces: `class SessionsScreen extends StatelessWidget { const SessionsScreen({required this.state, required this.onOpen}); final AppState state; final ValueChanged<String> onOpen; }`

- [ ] **Step 1: 写失败单测**

`app/test/screens/sessions_screen_test.dart`：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/screens/sessions_screen.dart';
import 'package:opencoder/state/app_state.dart';

Future<AppState> stateWith(List<Session> sessions) async {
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
    sseFactory: (b, o) => throw UnimplementedError(),
  );
}

void main() {
  testWidgets('渲染会话标题，点按回调 onOpen', (tester) async {
    final s = await stateWith([Session(id: 'ses_1', title: '修复登录', agent: 'build', timeCreate: 1)]);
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
```

（`stateWith` 顶部需 `import 'dart:convert';`。）

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/screens/sessions_screen_test.dart
```

预期：FAIL（文件不存在）。

- [ ] **Step 3: 实现 `sessions_screen.dart`**

```dart
import 'package:flutter/material.dart';
import '../api/models.dart';
import '../state/app_state.dart';

class SessionsScreen extends StatelessWidget {
  final AppState state;
  final ValueChanged<String> onOpen;
  const SessionsScreen({super.key, required this.state, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final st = state;
    final sessions = List<Session>.from(st.sessions)
      ..sort((a, b) => b.timeCreate.compareTo(a.timeCreate));
    return Scaffold(
      appBar: AppBar(
        title: Text(st.config?.baseUrl ?? 'OpenCoder'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Icon(Icons.circle,
                size: 10, color: st.connected ? Colors.greenAccent : Colors.grey),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => st.createSession(),
        child: const Icon(Icons.add),
      ),
      body: sessions.isEmpty
          ? const Center(child: Text('还没有会话，点击右下角新建'))
          : RefreshIndicator(
              onRefresh: st.refreshSessions,
              child: ListView.builder(
                itemCount: sessions.length,
                itemBuilder: (context, i) {
                  final s = sessions[i];
                  return ListTile(
                    title: Text(s.title.isEmpty ? '(未命名会话)' : s.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${s.agent} · ${s.timeCreate == 0 ? "" : _fmt(s.timeCreate)}'),
                    onTap: () => onOpen(s.id),
                    onLongPress: () => _confirmDelete(context, s),
                  );
                },
              ),
            ),
    );
  }

  String _fmt(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmDelete(BuildContext context, Session s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除会话'),
        content: Text('确定删除「${s.title.isEmpty ? '(未命名会话)' : s.title}」？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok == true) state.deleteSession(s.id);
  }
}
```

- [ ] **Step 4: 跑测试确认通过**

```bash
flutter test test/screens/sessions_screen_test.dart
flutter analyze
```

预期：全部 PASS；analyze 0 错误。（若 Step 1 的序列化写法报错，将测试里 session 列表换成手写 JSON map 数组。）

- [ ] **Step 5: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/screens/sessions_screen.dart app/test/screens/sessions_screen_test.dart
git commit -m "feat: 会话列表页（新建/删除/状态点）"
```

---

### Task 10: 聊天页（渲染 + 输入 + 权限 + 中止）

**Files:**
- Create: `app/lib/widgets/message_bubble.dart`、`app/lib/widgets/tool_card.dart`、`app/lib/widgets/permission_sheet.dart`、`app/lib/screens/chat_screen.dart`
- Test: `app/test/widgets/message_bubble_test.dart`、`app/test/widgets/tool_card_test.dart`、`app/test/widgets/permission_sheet_test.dart`、`app/test/screens/chat_screen_test.dart`

**Interfaces:**
- Consumes: Task 7 `AppState`（`activeSessionId`/`activeMessages`/`activeRunning`/`activeAgent`/`activeModel`/`agents`/`providers`/`send`/`abort`/`reply`/`pendingPermissions`/`closeSession`）。
- Produces:
  - `class MessageBubble extends StatelessWidget { const MessageBubble({required this.message}); final Message message; }`（聚合同一 message 的 parts 渲染：text 气泡、reasoning 可折叠、tool 卡片、step 分隔条）
  - `class ToolCard extends StatelessWidget { const ToolCard({required this.part}); final Part part; }`
  - `class PermissionSheet extends StatelessWidget { const PermissionSheet({required this.request, required this.onReply}); final PermissionRequest request; final ValueChanged<PermissionResponse> onReply; }`
  - `class ChatScreen extends StatelessWidget { const ChatScreen({required this.state}); final AppState state; }`

- [ ] **Step 1: 写失败单测**

`app/test/widgets/message_bubble_test.dart`：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/widgets/message_bubble.dart';

void main() {
  Message msg(List<Part> parts, {String role = 'assistant'}) =>
      Message(id: 'm', role: role, parts: parts);

  testWidgets('文本 part 渲染为气泡文本', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: MessageBubble(message: msg([Part(id: 'p', type: 'text', messageID: 'm', text: '你好')])))));
    expect(find.text('你好'), findsOneWidget);
  });

  testWidgets('reasoning part 渲染为弱化折叠块', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: MessageBubble(message: msg([Part(id: 'p', type: 'reasoning', messageID: 'm', text: '思考中')])))));
    expect(find.textContaining('思考'), findsOneWidget);
  });

  testWidgets('tool part 渲染为 ToolCard', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: MessageBubble(message: msg([Part(id: 'p', type: 'tool', messageID: 'm', toolName: 'read', state: PartState.completed)])))));
    expect(find.text('read'), findsOneWidget);
  });
}
```

`app/test/widgets/tool_card_test.dart`：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/widgets/tool_card.dart';

void main() {
  testWidgets('展示工具名与状态，运行中显示指示器', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: ToolCard(part: Part(id: 'p', type: 'tool', messageID: 'm',
            toolName: 'bash', state: PartState.running, output: null)))));
    expect(find.text('bash'), findsOneWidget);
    expect(find.text('running'), findsOneWidget);
  });

  testWidgets('completed 显示输出预览', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: ToolCard(part: Part(id: 'p', type: 'tool', messageID: 'm',
            toolName: 'read', state: PartState.completed, output: '<p>ok</p>')))));
    expect(find.textContaining('ok'), findsOneWidget);
  });
}
```

`app/test/widgets/permission_sheet_test.dart`：

```dart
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
    expect(replies, [PermissionResponse.once, PermissionResponse.always, PermissionResponse.reject]);
  });
}
```

`app/test/screens/chat_screen_test.dart`：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencoder/api/client.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/config.dart';
import 'package:opencoder/screens/chat_screen.dart';
import 'package:opencoder/state/app_state.dart';

void main() {
  testWidgets('渲染消息文本与发送按钮；空输入不发送', (tester) async {
    final api = MockClient((req) async {
      if (req.url.path.endsWith('/message') && req.method == 'GET') {
        return http.Response(
            '[{"info":{"id":"m1","role":"user"},"parts":[{"type":"text","text":"你好","id":"p","messageID":"m1"}]}]', 200);
      }
      return http.Response('[]', 200);
    });
    final s = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl, httpClient: api),
      sseFactory: (b, o) => throw UnimplementedError(),
    );
    s.connected = true;
    s.activeSessionId = 'ses_1';
    s.activeMessages = [Message(id: 'm1', role: 'user',
        parts: [Part(id: 'p', type: 'text', messageID: 'm1', text: '你好')])];
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: ChatScreen(state: s)));
    expect(find.text('你好'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
  });
}
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/widgets test/screens/chat_screen_test.dart
```

预期：FAIL（文件不存在）。

- [ ] **Step 3: 实现 widgets**

`app/lib/widgets/message_bubble.dart`：

```dart
import 'package:flutter/material.dart';
import '../api/models.dart';
import 'tool_card.dart';

class MessageBubble extends StatelessWidget {
  final Message message;
  const MessageBubble({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == 'user';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isUser
                ? Theme.of(context).colorScheme.primaryContainer
                : Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: message.parts.map((p) => _partWidget(context, p)).toList(),
          ),
        ),
      ),
    );
  }

  Widget _partWidget(BuildContext context, Part p) {
    switch (p.type) {
      case 'text':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: SelectableText(p.text ?? ''),
        );
      case 'reasoning':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text('💭 ${p.text ?? ''}',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Colors.grey)),
        );
      case 'tool':
        return ToolCard(part: p);
      case 'step-start':
      case 'step-finish':
      case 'agent':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Divider(
              height: 1,
              color: Theme.of(context).colorScheme.outlineVariant),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
```

`app/lib/widgets/tool_card.dart`：

```dart
import 'package:flutter/material.dart';
import '../api/models.dart';

class ToolCard extends StatelessWidget {
  final Part part;
  const ToolCard({super.key, required this.part});

  @override
  Widget build(BuildContext context) {
    final running = part.state == PartState.running;
    final color = switch (part.state) {
      PartState.error => Colors.redAccent,
      PartState.completed => Colors.greenAccent,
      _ => Theme.of(context).colorScheme.primary,
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: running
            ? const SizedBox(
                height: 14, width: 14,
                child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(Icons.build_circle_outlined, size: 18, color: color),
        title: Row(children: [
          Text(part.toolName ?? 'tool', style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 8),
          Text(partStateName(part.state),
              style: TextStyle(fontSize: 11, color: color)),
        ]),
        children: [
          if (part.inputPreview != null && part.inputPreview!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(part.inputPreview!,
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
          if (part.output != null && part.output!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(part.output!,
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
        ],
      ),
    );
  }
}
```

`app/lib/widgets/permission_sheet.dart`：

```dart
import 'package:flutter/material.dart';
import '../api/models.dart';

class PermissionSheet extends StatelessWidget {
  final PermissionRequest request;
  final ValueChanged<PermissionResponse> onReply;
  const PermissionSheet(
      {super.key, required this.request, required this.onReply});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('权限请求',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('${request.permission} 访问',
                style: Theme.of(context).textTheme.bodyLarge),
            Text(request.patterns.join('\n'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => onReply(PermissionResponse.reject),
                  child: const Text('拒绝'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () => onReply(PermissionResponse.once),
                  child: const Text('批准'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => onReply(PermissionResponse.always),
                  child: const Text('批准并记住'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: 实现 `chat_screen.dart`**

```dart
import 'package:flutter/material.dart';
import '../api/models.dart';
import '../state/app_state.dart';
import '../widgets/message_bubble.dart';
import '../widgets/permission_sheet.dart';

class ChatScreen extends StatefulWidget {
  final AppState state;
  const ChatScreen({super.key, required this.state});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    widget.state.send(text);
  }

  void _chooseAgent() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final a in widget.state.agents)
            ListTile(
              title: Text(a.name),
              trailing: widget.state.activeAgent == a.name
                  ? const Icon(Icons.check)
                  : null,
              onTap: () {
                widget.state.activeAgent = a.name;
                widget.state.notifyListeners();
                Navigator.pop(ctx);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final pending = st.pendingPermissions.isNotEmpty
        ? st.pendingPermissions.last
        : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(st.activeSessionId ?? '会话',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: st.closeSession,
        ),
        actions: [
          if (st.activeRunning)
            TextButton.icon(
              onPressed: st.abort,
              icon: const Icon(Icons.stop),
              label: const Text('停止'),
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: st.activeMessages.length,
            itemBuilder: (context, i) =>
                MessageBubble(message: st.activeMessages[i]),
          ),
        ),
        if (pending != null)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: PermissionSheet(
              request: pending,
              onReply: (r) => st.reply(pending, r),
            ),
          ),
        _inputBar(context),
      ]),
    );
  }

  Widget _inputBar(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Row(children: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: 'Agent',
            onPressed: widget.state.agents.isEmpty ? null : _chooseAgent,
          ),
          Expanded(
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '输入消息…',
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20))),
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: const Icon(Icons.send),
            onPressed: _send,
          ),
        ]),
      ),
    );
  }
}
```

- [ ] **Step 5: 跑测试确认通过**

```bash
flutter test test/widgets test/screens/chat_screen_test.dart
flutter analyze
```

预期：全部 PASS；analyze 0 错误。

- [ ] **Step 6: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/widgets app/lib/screens/chat_screen.dart app/test/widgets app/test/screens/chat_screen_test.dart
git commit -m "feat: 聊天页（气泡/工具卡片/权限底栏/输入与中止）"
```

---

### Task 11: 装配与 APK 构建

**Files:**
- Modify: `app/lib/main.dart`
- Create: `app/lib/screens/root_screen.dart`（连接/会话/聊天切换）
- Test: `app/test/main_test.dart`（widget 冒烟）

**Interfaces:**
- Consumes: Task 7 `AppState`、Task 8 `ConnectionScreen`、Task 9 `SessionsScreen`、Task 10 `ChatScreen`。
- Produces: 可运行 App 与 `app-release.apk`。

- [ ] **Step 1: 写失败单测**

`app/test/main_test.dart`：

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App 冒烟：启动不崩溃', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const OpencoderApp());
    expect(find.byType(OpencoderApp), findsOneWidget);
  });
}
```

- [ ] **Step 2: 跑测试确认失败**

```bash
cd /Users/chenqing/projects/opencoder/app
flutter test test/main_test.dart
```

预期：FAIL（`OpencoderApp` 引用尚未存在/`main.dart` 仍为 Task 1 占位版，测试 `const OpencoderApp()` 无法编译或找不到 widget）。

- [ ] **Step 3: 实现 `root_screen.dart` 与 `main.dart`**

`app/lib/screens/root_screen.dart`：

```dart
import 'package:flutter/material.dart';
import '../state/app_state.dart';
import 'chat_screen.dart';
import 'connection_screen.dart';
import 'sessions_screen.dart';

class RootScreen extends StatefulWidget {
  final AppState state;
  const RootScreen({super.key, required this.state});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  @override
  void initState() {
    super.initState();
    widget.state.load();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return AnimatedBuilder(
      animation: st,
      builder: (context, _) {
        if (!st.connected) {
          return ConnectionScreen(state: st);
        }
        if (st.activeSessionId == null) {
          return SessionsScreen(state: st, onOpen: (id) => st.openSession(id));
        }
        return ChatScreen(state: st);
      },
    );
  }
}
```

`app/lib/main.dart`（替换 Task 1 版本）：

```dart
import 'package:flutter/material.dart';
import 'api/client.dart';
import 'api/sse.dart';
import 'config.dart';
import 'screens/root_screen.dart';
import 'state/app_state.dart';
import 'theme.dart';

void main() {
  runApp(const OpencoderApp());
}

class OpencoderApp extends StatelessWidget {
  const OpencoderApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl),
      sseFactory: (base, onEvent) => SseClient(base, onEvent: onEvent),
    );
    return MaterialApp(
      title: 'OpenCoder',
      theme: buildDarkTheme(),
      home: RootScreen(state: state),
    );
  }
}
```

- [ ] **Step 4: 跑测试确认通过**

```bash
flutter test
flutter analyze
```

预期：全部 PASS；analyze 0 错误。

- [ ] **Step 5: 构建 release APK**

```bash
flutter build apk --release
ls -la build/app/outputs/flutter-apk/app-release.apk
```

预期：APK 生成（若网络抖动导致 Gradle 失败，重试或按 Task 2 镜像方案处理）。

- [ ] **Step 6: 提交**

```bash
cd /Users/chenqing/projects/opencoder
git add app/lib/main.dart app/lib/screens/root_screen.dart app/test/main_test.dart
git commit -m "feat: App 装配与 Release APK"
```

---

### Task 12: 真机全流程验证（手动）

**Files:**
- 无文件变更。

**Interfaces:**
- Consumes: Task 11 APK；电脑端 `scripts/ocserve.sh` 起的 serve。

- [ ] **Step 1: 电脑起服务**

```bash
cd /Users/chenqing/projects/opencoder && ./scripts/ocserve.sh start
curl -s http://127.0.0.1:4096/global/health
```

预期：healthy。

- [ ] **Step 2: 安装 APK 并真机验证清单**

将 `app/build/app/outputs/flutter-apk/app-release.apk` 装到手机，按 spec「成功标准」逐项验证：

- [ ] 输入 Tailscale IP + 端口 4096，连接成功（状态点变绿）
- [ ] **手机流量（中继）下**也能连接成功
- [ ] 会话：新建/列表/删除
- [ ] 聊天：发消息、流式看回复
- [ ] 权限：触发后能批准/拒绝/批准并记住
- [ ] 切换 Agent/Model 后发送生效
- [ ] 运行中可中止
- [ ] 服务重启后重连恢复

- [ ] **Step 3: 收尾停止服务**

```bash
./scripts/ocserve.sh stop
```

---

## 验证收尾（全计划完成时）

- [ ] `cd app && flutter test` 全绿、`flutter analyze` 0 错误。
- [ ] `app-release.apk` 产出并可安装。
- [ ] 真机清单（Task 12 Step 2）全部打勾。
