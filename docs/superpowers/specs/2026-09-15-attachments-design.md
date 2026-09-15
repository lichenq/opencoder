# OpenEncoder App 附件功能设计

日期：2026-09-15
状态：已确认（用户逐节过审）

## 背景与目标

OpenEncoder 是遥控电脑端 opencode CLI 的 Flutter Android App，当前聊天只支持纯文本（`client.dart:sendPrompt` 只构造 text part）。目标：允许用户在消息中附带图片或通用文件发给 AI。

上游 opencode 的 prompt API 原生支持 file part（TUI 自身发图/PDF 即此格式），故服务端与 ocserve.sh 零改动。

## 需求决策（已确认）

| 决策点 | 结论 |
| --- | --- |
| 附件类型 | 图片 + 通用文件（PDF/文本/代码等），均以 base64 data URL 发送 |
| 选取来源 | 相册 + 相机 + 系统文件选择器（底部菜单三选一） |
| 大小限制 | 单附件 > 10MB 拒绝发送（base64 膨胀 33%，防请求体过大） |
| 历史展示 | 用户消息气泡内展示：图片缩略图（可全屏预览）/ 文件卡片 |
| 多附件 | 不支持，单条消息最多 1 个附件，新选替换旧选 |

## 方案选型

采用方案 A：官方 file part + base64 data URL。

- 备选 B（自建代理上传落盘 + file:// 引用）：多维护一个常驻服务，过度设计，弃。
- 备选 C（base64 塞进 text part）：AI 无法真正读图，不可行，弃。

## 数据流

```
选附件(相册/相机/文件)
  → App 内暂存 PendingAttachment{bytes, mime, filename, size}
  → 输入栏上方预览 chip（可移除，新选替换旧选）
  → 发送：读字节 → base64 → parts = [file part, text part]
       file part: {type:"file", mime, filename, url:"data:<mime>;base64,<data>"}
  → POST /session/:id/prompt_async（现有接口，body 结构不变只加 part）
历史加载：GET /session/:id/message 返回的 parts 已含 file part → 气泡直接渲染
```

- `sendPrompt` 扩展签名：`sendPrompt(sessionId, text, {agent, modelID, modelProvider, attachment})`，`attachment` 为单个 `PendingAttachment?`。
- text 为空且有附件时：parts 只含 file part；text 非空：file part 在前、text part 在后。
- mime 来源：`image_picker`/`file_picker` 返回值优先，兜底按扩展名映射，最终兜底 `application/octet-stream`。

## UI 交互

输入栏（chat_screen.dart）：

- 在 `Icons.tune` 与 TextField 之间新增 `Icons.attach_file` IconButton。
- 点击弹底部菜单：相册（image_picker gallery）/ 相机（image_picker camera）/ 文件（file_picker）。
- 选中即校验大小：>10MB → SnackBar「附件超过 10MB 上限」并丢弃。
- 附件就绪：输入栏上方显示预览 chip；图片为小缩略图+文件名，其它为图标+文件名+大小；✕ 移除。
- 发送后清空附件；发送失败（send 返回 false）时输入与附件均保留。

历史气泡（message_bubble.dart）：

- user 消息的 file part：`image/*` 用 `Image.memory` 缩略图（`cacheWidth` 控内存），点击全屏预览；其它类型显示文件卡片（图标+文件名）。
- 非 user 角色的 file part 不渲染。

权限（AndroidManifest）：

- 无需修改 Manifest：Android 13+ 相册走系统 Photo Picker 免权限；相机经由系统相机 App intent（声明 `CAMERA` 反而要求自行处理运行时权限，image_picker 官方不建议）；`file_picker` 免权限。

## 错误处理

- 附件在选取时即读入字节并校验：读取/base64 失败 → SnackBar「附件读取失败」并丢弃该附件（无可保留内容）。
- 发送阶段失败（超时/网络/服务端非 2xx，走现有 `ApiException` 流程）→ 输入与附件均保留可重试。
- 带附件发送时请求超时放宽：10s → 60s（base64 大请求体）。

## 测试

- `client_test.dart`：带附件 sendPrompt 断言 parts 结构（file part 的 type/mime/filename/data URL 前缀）与顺序。
- `chat_screen_test.dart`：附件预览 chip 显示与移除；>10MB 拒绝。
- `message_bubble_test.dart`：user 消息含 file part 渲染缩略图/文件卡片；assistant 忽略。
- 手工验收：真机发图问图内容；发 PDF 让 AI 总结；断网发送失败后附件与文本保留。

## 新增依赖

- `image_picker`（相册/相机）
- `file_picker`（通用文件）
