# OpenCoder 手机端快速验证版（Web + Tailscale）设计

日期：2026-08-13

## 背景与目标

在手机上操控电脑上的 opencode CLI，网络用 Tailscale 打通。

本设计为**快速验证版**：不开发自定义 App，先证明「电脑跑 `opencode serve` + 手机浏览器访问」这条路是否满足日常使用。验证通过后，再决定是否做 WebView 壳 APK 或原生 Flutter 客户端。

## 已验证的事实（2026-08-13 实测）

- 本机已安装 `opencode 1.18.16`（`~/.opencode/bin/opencode`）。
- `opencode serve` 在根路径 `/` 直接返回 Web UI 页面，含移动端 viewport meta（`width=device-width`），手机浏览器渲染完整：主页 / 新建会话 / 项目 / 搜索会话 / 设置 / 帮助。
- 默认监听 `127.0.0.1`；加 `--hostname 0.0.0.0 --port 4096` 后，通过本机 Tailscale IP 从外部可访问（实测 `http://100.96.20.17:4199/` 返回 200，`/global/health` 返回 `{healthy:true}`）。
- `opencode serve` 暴露完整的 HTTP + SSE API（`/session`、`/session/:id/message`、`/session/:id/permissions/:pid`、`/event` 等），Web UI 自身就是该 API 的客户端，因此会话/聊天/权限批准/Agent-Model 切换等核心功能在 Web UI 内开箱可用。
- 环境约束：本机 Android SDK 缺 cmdline-tools 组件、访问 github 偶发 SSL 抖动（本阶段不涉及构建，无影响）。

## 交付物

项目根：`/Users/chenqing/projects/opencoder`（当前为空 git 仓库，无远端提交）。

### 1. `scripts/ocserve.sh`

一条命令管理常驻服务。

```
用法：
  ./scripts/ocserve.sh start    启动服务并打印手机访问地址
  ./scripts/ocserve.sh stop     停止服务
  ./scripts/ocserve.sh status   查看运行状态
```

行为约定：

- 启动命令：`opencode serve --hostname 0.0.0.0 --port 4096`。
- 端口固定 `4096`，可用环境变量 `OCSERVE_PORT` 覆盖。
- 日志追加写入 `~/.opencoder/ocserve.log`，进程 PID 写入 `~/.opencoder/ocserve.pid`。
- 启动后自动探测 Tailscale IPv4 地址（优先取 `tailscale ip -4` 首个地址），打印 `手机访问：http://<IP>:4096`。
- `start` 时若端口已被占用或已有实例在跑，给出明确提示并退出（不重复起）。
- `stop` 按 PID 终止进程。
- `status` 报告进程是否存活、监听端口、以及当前可访问地址。

安全说明（打印在 README 与脚本输出中）：

- 服务绑定 `0.0.0.0` 后暴露在整个 Tailnet 内，默认无鉴权（opencode 会打印 `server is unsecured` 警告）。
- 推荐仅在可信 Tailnet 中使用；如需加密码，设 `OPENCODE_SERVER_PASSWORD=<password> opencode serve ...`（用户名默认 `opencode`），脚本支持透传该环境变量。

### 2. `README.md`

三步上手 + 常见问题，内容覆盖：

1. 前置：安装 opencode（`curl -fsSL https://opencode.ai/install | bash`）、启用 Tailscale（手机与电脑同一账号网络）。
2. 启动：`./scripts/ocserve.sh start`。
3. 手机访问：浏览器打开脚本打印的 `http://<IP>:4096`。
4. 验证清单：新建会话、发消息、看流式回复、批准权限请求、切换 Model/Agent。
5. 停止服务、日志位置、端口修改。
6. 安全说明（Tailnet 暴露范围、可选密码）。

## 范围边界（YAGNI）

明确不做：

- 不做任何自定义手机 App / APK / WebView 壳。
- 不做自定义 UI、主题、鉴权界面。
- 不做 launchd 自启动（先手动跑，验证后再考虑）。
- 不改动 opencode 本体或配置。

## 验证标准

在真实手机上（或手机尺寸模拟器）：

- [ ] `ocserve.sh start` 输出可达地址，手机浏览器能打开 Web UI。
- [ ] 手机端可新建会话并发送消息。
- [ ] 能实时看到 agent 流式回复。
- [ ] 触发权限请求（如让 agent 改文件）时能批准/拒绝。
- [ ] `ocserve.sh stop` / `status` 行为正确，服务停止后手机端提示连接失败（可接受）。

## 后续方向（验证通过后讨论，不在本设计范围）

- WebView 壳 APK（全屏加载 Web UI，设置页填地址）。
- 或原生 Flutter 客户端直连 `serve` HTTP/SSE API（会话+聊天+权限+Agent/Model 切换）。
