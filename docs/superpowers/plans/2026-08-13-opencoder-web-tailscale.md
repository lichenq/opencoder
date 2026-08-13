# OpenCoder 手机端快速验证版（Web + Tailscale）实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让用户在手机上通过 Tailscale 浏览器访问电脑上 `opencode serve` 的 Web UI，实现最小可用的遥控验证闭环。

**Architecture:** 一个 bash 启动脚本 `scripts/ocserve.sh` 管理常驻的 `opencode serve --hostname 0.0.0.0 --port 4096` 进程，自动探测并打印 Tailscale IP 访问地址；一个 README 给出三步上手与安全说明。无 App、无自定义 UI。

**Tech Stack:** bash (zsh/macOS)，`opencode` CLI（本机 1.18.16），Tailscale。

## Global Constraints

- 端口固定 `4096`，可用环境变量 `OCSERVE_PORT` 覆盖。
- 日志与 PID 文件路径固定为 `~/.opencoder/ocserve.log` 与 `~/.opencoder/ocserve.pid`。
- 启动命令必须为 `opencode serve --hostname 0.0.0.0 --port <port>`（不加 `--hostname` 手机无法访问）。
- 脚本必须兼容 bash，运行环境为 macOS（darwin），Tailscale CLI 常见路径：`/Applications/Tailscale.app/Contents/MacOS/Tailscale` 与 `tailscale`（PATH）。
- 不引入任何第三方依赖；脚本仅依赖系统自带命令（curl、pgrep、pkill、awk、lsof 或 nc）。
- 不添加 launchd 自启动、不做任何 APK/UI、不修改 opencode 本体。
- 无鉴权设计（仅 Tailnet 暴露）；README 需说明可选 `OPENCODE_SERVER_PASSWORD`。

---

### Task 1: `scripts/ocserve.sh` 启动脚本

**Files:**
- Create: `scripts/ocserve.sh`
- Test: `scripts/ocserve.sh start` / `stop` / `status`（手动冒烟 + 断言脚本）

**Interfaces:**
- Consumes: 无（首个任务）。
- Produces:
  - `scripts/ocserve.sh start|stop|status`，退出码 0 表示成功、非 0 表示失败。
  - 打印到 stdout 的「手机访问：http://<IP>:<PORT>」。
  - 运行时产物 `~/.opencoder/ocserve.log`、`~/.opencoder/ocserve.pid`。

- [ ] **Step 1: 创建目录与脚本骨架**

创建 `scripts/` 目录和 `ocserve.sh`，文件头与命令分发如下：

```bash
#!/usr/bin/env bash
set -euo pipefail

OCSERVE_DIR="${HOME}/.opencoder"
LOG_FILE="${OCSERVE_DIR}/ocserve.log"
PID_FILE="${OCSERVE_DIR}/ocserve.pid"
PORT="${OCSERVE_PORT:-4096}"

usage() {
  echo "用法: $0 {start|stop|status}"
  echo "  start   启动 opencode serve 并打印手机访问地址"
  echo "  stop    停止服务"
  echo "  status  查看运行状态"
  exit 1
}

require_opencode() {
  if ! command -v opencode >/dev/null 2>&1; then
    echo "错误: 未找到 opencode，请先安装: curl -fsSL https://opencode.ai/install | bash" >&2
    exit 1
  fi
}

tailscale_ip() {
  local ip
  if [ -x "/Applications/Tailscale.app/Contents/MacOS/Tailscale" ]; then
    ip=$("/Applications/Tailscale.app/Contents/MacOS/Tailscale" ip -4 2>/dev/null | head -1 || true)
  elif command -v tailscale >/dev/null 2>&1; then
    ip=$(tailscale ip -4 2>/dev/null | head -1 || true)
  fi
  [ -n "$ip" ] && echo "$ip" || true
}

case "${1:-}" in
  start)   cmd_start ;;
  stop)    cmd_stop ;;
  status)  cmd_status ;;
  *)       usage ;;
esac
```

- [ ] **Step 2: 实现 start / stop / status 函数**

在骨架文件末尾（`case` 之前）补全三个函数：

```bash
is_running() {
  [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null
}

port_in_use() {
  (lsof -nP -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null || true) | grep -q .
}

cmd_start() {
  require_opencode
  mkdir -p "$OCSERVE_DIR"

  if is_running; then
    echo "opencode serve 已在运行 (PID $(cat "$PID_FILE"))"
    cmd_status
    return 0
  fi

  if port_in_use; then
    echo "错误: 端口 $PORT 已被占用，请先释放或用 OCSERVE_PORT 换端口" >&2
    exit 1
  fi

  echo "启动 opencode serve (端口 $PORT)..."
  nohup opencode serve --hostname 0.0.0.0 --port "$PORT" >>"$LOG_FILE" 2>&1 &
  echo $! > "$PID_FILE"

  sleep 2
  if ! is_running; then
    echo "错误: 服务启动失败，日志见 $LOG_FILE" >&2
    exit 1
  fi

  local ip
  ip=$(tailscale_ip)
  if [ -n "$ip" ]; then
    echo "手机访问：http://$ip:$PORT"
  else
    echo "未检测到 Tailscale IP，请在本机运行 tailscale status 确认已登录"
    echo "服务已在 http://<本机局域网IP>:$PORT"
  fi
  echo "日志: $LOG_FILE (tail -f 可实时查看)"
  echo "停止: $0 stop"
}

cmd_stop() {
  if is_running; then
    kill "$(cat "$PID_FILE")" 2>/dev/null || true
    rm -f "$PID_FILE"
    echo "已停止"
  else
    rm -f "$PID_FILE"
    echo "服务未在运行"
  fi
}

cmd_status() {
  local ip
  ip=$(tailscale_ip)
  if is_running; then
    echo "状态: 运行中 (PID $(cat "$PID_FILE"))"
  else
    echo "状态: 未运行"
  fi
  [ -n "$ip" ] && echo "Tailscale IP: $ip" || echo "Tailscale IP: 未检测到"
  if port_in_use; then
    echo "端口 $PORT: 被占用"
  else
    echo "端口 $PORT: 空闲"
  fi
}
```

- [ ] **Step 3: 设置可执行权限并冒烟测试 start**

```bash
chmod +x scripts/ocserve.sh
./scripts/ocserve.sh start
```

预期：输出包含「启动 opencode serve」和「手机访问：http://100.x.x.x:4096」，且 `curl -s http://127.0.0.1:4096/global/health` 返回 `{"healthy":true,...}`。

- [ ] **Step 4: 幂等与冲突场景验证**

```bash
./scripts/ocserve.sh start    # 应提示「已在运行」，不重复起进程，退出码 0
./scripts/ocserve.sh status   # 应显示「运行中」+ 端口被占用
```

预期：进程数不增加（对比 `pgrep -fc 'opencode serve'` 前后一致）。

- [ ] **Step 5: 验证 stop 与停止后 status**

```bash
./scripts/ocserve.sh stop
./scripts/ocserve.sh status
```

预期：`stop` 输出「已停止」；`status` 显示「未运行」、端口空闲；`curl http://127.0.0.1:4096/global/health` 连接失败。

- [ ] **Step 6: 提交**

```bash
git add scripts/ocserve.sh
git commit -m "feat: ocserve 一键启动脚本（Tailscale 手机访问）"
```

---

### Task 2: README 使用说明

**Files:**
- Create: `README.md`

**Interfaces:**
- Consumes: Task 1 的 `scripts/ocserve.sh`（start/stop/status 行为、打印的「手机访问」地址、`~/.opencoder/` 日志与 PID 位置、`OCSERVE_PORT` 环境变量）。
- Produces: 最终交付文档，无下游代码依赖。

- [ ] **Step 1: 编写 README.md**

```markdown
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
```

- [ ] **Step 2: 校对文档**

逐项核对 README 中的命令、路径、环境变量与 Task 1 脚本实现一致（端口 4096、`OCSERVE_PORT`、`~/.opencoder/ocserve.log`、start/stop/status）。发现不一致立即修正脚本或文档。

- [ ] **Step 3: 提交**

```bash
git add README.md
git commit -m "docs: 手机遥控 opencode 三步上手与安全说明"
```

---

### Task 3: 真实设备验证（手动）

**Files:**
- 无文件变更。

**Interfaces:**
- Consumes: Task 1 脚本、Task 2 README。

- [ ] **Step 1: 启动并自测**

```bash
./scripts/ocserve.sh start
curl -s http://127.0.0.1:4096/global/health
```

预期：脚本打印「手机访问：http://<TailscaleIP>:4096」，health 返回 healthy。

- [ ] **Step 2: 手机端验证清单**

在手机上完成 spec「验证标准」全部项：

- [ ] 手机浏览器打开 `http://<TailscaleIP>:4096` 能看到 Web UI
- [ ] 能新建会话并发送消息
- [ ] 能实时看到流式回复
- [ ] 权限请求可批准/拒绝
- [ ] 手机浏览器关闭后，电脑端 `./scripts/ocserve.sh status` 仍显示运行中

- [ ] **Step 3: 收尾停止服务**

```bash
./scripts/ocserve.sh stop
```

预期：输出「已停止」，`status` 显示未运行。

---

## 验证收尾（全计划完成时）

- [ ] 全仓 `git status` 干净，仅包含 spec、plan、脚本、README。
- [ ] `./scripts/ocserve.sh start` / `stop` / `status` 全流程通过（Task 1 已验）。
- [ ] 手机真机验证清单全部打勾（Task 3）。
