# OpenCoder 手机端 APK 客户端（Flutter）设计

日期：2026-08-13

## 背景与目标

在手机上操控电脑上的 opencode CLI，网络用 Tailscale 打通。

先前的 Web+Tailscale 快速验证（`docs/superpowers/specs/2026-08-13-opencoder-web-tailscale-design.md`）已证明：

- `opencode serve --hostname 0.0.0.0 --port 4096` 后，手机可通过 Tailscale IP 访问，HTTP API 与 SSE 全部可用。
- **隧道连通性成立**：手机流量下经东京 DERP 中继，小载荷（如 `/global/health`）秒开。
- Web UI 方案在**同 WiFi（直连）**可用，但在**手机流量（中继）**下因 ~5MB 资源包超时不可用；且路由器无 UPnP 权限无法建立直连。因此需要**轻量载荷的原生客户端**——它只传输 JSON/文本，已证实在中继下畅通。

本设计为**原生 Flutter APK 客户端**：直连 `opencode serve` 的 HTTP/SSE API，只做核心功能，深色极简交互。

## 已确认的需求

| 维度 | 结论 |
|---|---|
| 技术栈 | Flutter（Android APK） |
| 核心功能 | 会话列表/新建/删除 + 聊天闭环（发送/流式接收/中止）、权限请求批准/拒绝、项目/Agent/Model 切换 |
| 服务形态 | 电脑常驻 `opencode serve --hostname 0.0.0.0 --port 4096`（已有 `scripts/ocserve.sh` 管理） |
| 安全 | 仅 Tailscale，不设密码（HTTP 层预留可扩展，不做鉴权 UI） |
| 视觉 | 深色极简，简洁大气 |
| 场景 | 远程遥控 + 监控（含手机流量场景） |
| 明确不做 | 文件浏览/diff、多服务器配置管理、鉴权 UI、iOS 端（本期仅 Android APK） |

## 已验证的 API 事实（opencode 1.18.16 serve）

- 认证：`OPENCODE_SERVER_PASSWORD` 设 Basic Auth（本设计不使用）。
- `GET /global/health` → `{healthy, version}`
- `GET /session` / `POST /session {parentID?, title?}` / `GET /session/:id` / `DELETE /session/:id` / `PATCH /session/:id {title?}`
- `GET /session/:id/message` → `{info, parts}[]`；`GET /session/:id/message/:mid`
- `POST /session/:id/message`（阻塞返回完整响应）；`POST /session/:id/prompt_async`（204 立即返回，配合 SSE 流式）
- `POST /session/:id/abort`
- `POST /session/:id/permissions/:permissionID {response, remember?}`
- `GET /agent` → Agent[]；`GET /config/providers` → `{providers, default}`
- `GET /event` → SSE 事件流，首个事件 `server.connected`，后续为 bus 事件

## 架构

```
┌─────────────── Android 手机（Flutter App）──────────────┐      tailscale      ┌──────── 电脑 ────────┐
│  Screens (连接/会话/聊天) ──► ApiClient (REST, http) ──┼── HTTP/JSON ───────► │  opencode serve     │
│         ▲                       EventStream (SSE)     ┼── SSE /event ──────► │  --hostname 0.0.0.0  │
│         │                              │              │                      │  --port 4096        │
│  AppState (ChangeNotifier) ◄───────────┘ (状态通知)     │                      └─────────────────────┘
└─────────────────────────────────────────────────────────┘
```

**组件**：
- `ApiClient`：REST 封装。基址 `http://<host>:<port>`，请求 10s 超时。方法：health、session 列表/新建/删除/改标题、消息历史、prompt_async、abort、permissions 应答、agent 列表、config/providers。
- `EventStream`：手写轻量 SSE 解析（`http` 流式响应按行解析 `event:`/`data:`），指数退避重连（上限 30s），重连后触发全量重同步。不引入额外依赖。
- `AppState`（`ChangeNotifier`）：连接配置、会话列表、当前会话消息（Part 树）、运行态、待处理权限请求。用 Flutter 内置状态管理，不引入 Riverpod 等。
- 依赖仅 `http` + `shared_preferences`。

## 数据流

1. **启动**：读 `shared_preferences` 服务器地址 → `/global/health` 探活 → 拉会话列表 → 打开 `/event` SSE。
2. **聊天**：进入会话页 `GET /session/:id/message` 拉历史；发消息 `POST /session/:id/prompt_async`（204 即回），增量由 SSE `message.part.updated` 等事件驱动流式渲染。
3. **权限**：SSE `permission.updated`（pending）→ 底部弹层（批准/拒绝/批准并记住）→ `POST /session/:id/permissions/:pid`。
4. **中止**：聊天页运行指示 + 停止按钮 → `POST /session/:id/abort`。
5. **切换**：输入栏 Model/Agent 选择器（`/agent`、`/config/providers`），随消息请求携带。

## SSE 事件 → UI 映射

| 事件 | 动作 |
|---|---|
| `message.part.updated` | 更新对应消息块（流式文字/工具结果实时刷新） |
| `message.updated` / `message.created` | 刷新消息状态（completed/error） |
| `session.updated` | 更新运行态/标题 |
| `permission.updated` (pending) | 弹权限底栏 |
| `session.error` | 显示错误 |

## 消息渲染

- 文本 Part → 用户右侧/助手左侧气泡
- 工具 Part → 可折叠卡片（工具名 + 状态 + 输入/输出摘要）
- 推理 Part → 可折叠弱化块
- Step/Agent Part → 细分隔条

## UI 页面（深色极简）

**连接页（首启）**：服务器地址输入（`host:port`）、连接测试（`/global/health`）、保存。失败停留并显示原因。

**会话列表页（主页）**：顶部当前项目名 + 连接状态点（绿/灰）；列表会话标题 + 最后消息预览 + 运行中指示；FAB 新建；长按/滑动删除；点开进聊天。

**聊天页**：消息流；底部输入栏（多行 + 发送 + Model/Agent 选择器）；顶部返回 + 标题 + 运行指示 + 停止按钮；权限请求底部弹层。

**视觉**：深色底（近黑），中性灰分层，单一品牌色点缀；圆角卡片、克制间距；系统默认无衬线字体。

## 错误处理

- 连接失败 → 回连接页；SSE 断连 → 指数退避重连 + 顶部「重新连接中」横幅 + 重连后重拉会话与当前消息。
- 发消息失败 → 消息旁内联错误提示，不丢输入。
- 权限请求 → 非阻塞弹层，可忽略继续。
- 所有 API 错误统一转「可读 + 重试」提示。

## 文件结构

```
lib/
  main.dart
  config.dart              # 连接配置 + shared_preferences
  api/client.dart          # REST
  api/sse.dart             # SSE 解析 + 重连
  api/models.dart          # Session/Message/Part/Event/PermissionRequest
  state/app_state.dart     # ChangeNotifier
  screens/connection_screen.dart
  screens/sessions_screen.dart
  screens/chat_screen.dart
  widgets/message_bubble.dart
  widgets/tool_card.dart
  widgets/permission_sheet.dart
  theme.dart
```

## 测试策略

- 单测：SSE 解析器（分帧/多行 data/重连状态机）、ApiClient（mock http：health/会话 CRUD/发消息/权限应答）。
- Widget 测试：连接页、会话列表、聊天渲染、权限底栏。
- 手动集成：真机连 serve 全流程（复用 `ocserve.sh` 起的服务）。

## 范围边界（YAGNI）

明确不做：文件浏览/diff、多服务器管理、鉴权 UI、iOS、自定义主题切换、离线缓存。

## 成功标准

- [ ] APK 可在真机安装，输入服务器地址后连接成功。
- [ ] 手机流量下（Tailscale 中继）能新建/列表/删除会话、发消息、流式看回复、批准/拒绝权限、切换 Agent/Model、中止运行。
- [ ] 断网/服务重启后重连自动恢复，消息不丢。
- [ ] 深色极简 UI，交互顺畅。
