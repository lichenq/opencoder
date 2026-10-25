# OpenCoder

在手机上遥控电脑上的 opencode CLI（通过 Tailscale）。

## 三步上手

1. 安装 opencode（电脑端）并连接 Tailscale（手机与电脑同一账号的网络）

   ```bash
   curl -fsSL https://opencode.ai/install | bash
   ```

2. 启动服务

   ```bash
   ./scripts/ocserve.sh start
   ```

   首次使用需先安装 launchd 配置（开机自启、崩溃自动拉起）：

   ```bash
   cp scripts/com.opencoder.bridge.plist ~/Library/LaunchAgents/
   ```

   脚本会打印类似「手机访问：http://100.100.100.100:4096」的地址。

3. 手机浏览器打开该地址，即可使用 opencode Web UI。

## 验证清单

- 新建会话并发送消息
- 实时看到 agent 流式回复
- 触发权限请求（例如让 agent 修改文件）时能批准/拒绝
- 切换 Model / Agent

## 常用命令

| 命令 | 说明 |
| --- | --- |
| `./scripts/ocserve.sh start` | 启动服务并打印手机访问地址 |
| `./scripts/ocserve.sh stop` | 停止服务 |
| `./scripts/ocserve.sh status` | 查看运行状态与端口 |
| `tail -f ~/.opencoder/ocserve.log` | 实时查看服务日志 |

- 端口固定 4096，可用 `OCSERVE_PORT=8080 ./scripts/ocserve.sh start` 覆盖。

## 安全说明

- opencode v2（当前 v2.1.4）的 `serve` **强制 HTTP Basic Auth**：未设置 `OPENCODE_SERVER_PASSWORD` 时每次启动随机生成密码（打印在启动输出里），导致手机端无法固定连接。
- 推荐做法：在 launchd plist 里固定密码（见 `scripts/com.opencoder.bridge.plist` 的 `OPENCODE_SERVER_PASSWORD`），用户名固定为 `opencode`。手机 App 连接时在「连接密码」栏填入同一密码。
- 验证：无密码访问 `/api/info` 应返回 401，带 `opencode:<密码>` 应返回 200。
- 服务绑定 0.0.0.0 后暴露在整个 Tailnet 内，仅建议在可信网络中使用，勿做公网端口转发。
- 如需换密码：修改 plist 中的 `OPENCODE_SERVER_PASSWORD` 后 `./scripts/ocserve.sh restart`。

## 常见问题

- **浏览器打不开？** 确认手机与电脑在同一 Tailscale 网络，且地址是脚本打印的 Tailscale IP。
- **端口被占用？** `lsof -nP -iTCP:4096` 查看占用进程，或用 `OCSERVE_PORT` 换端口。
- **tailscale ip 未检测到？** 本机运行 `tailscale status` 确认已登录。
