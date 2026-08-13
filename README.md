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

- 服务绑定 0.0.0.0 后暴露在整个 Tailnet 内，默认无鉴权，仅建议在可信网络中使用。
- 如需加密码：`OPENCODE_SERVER_PASSWORD=your-password ./scripts/ocserve.sh start`（用户名默认 `opencode`）。
- 请勿将服务直接暴露到公网（不要做端口转发）。

## 常见问题

- **浏览器打不开？** 确认手机与电脑在同一 Tailscale 网络，且地址是脚本打印的 Tailscale IP。
- **端口被占用？** `lsof -nP -iTCP:4096` 查看占用进程，或用 `OCSERVE_PORT` 换端口。
- **tailscale ip 未检测到？** 本机运行 `tailscale status` 确认已登录。
