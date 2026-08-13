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
  if [ -x "/opt/homebrew/bin/opencode" ]; then
    OPENCODE_BIN="/opt/homebrew/bin/opencode"
  elif command -v opencode >/dev/null 2>&1; then
    OPENCODE_BIN="$(command -v opencode)"
  else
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
  nohup "$OPENCODE_BIN" serve --hostname 0.0.0.0 --port "$PORT" >>"$LOG_FILE" 2>&1 &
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
    local pid
    pid="$(cat "$PID_FILE")"
    kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 10); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.5
    done
    if kill -0 "$pid" 2>/dev/null; then
      echo "进程未在 5 秒内退出，强制终止"
      kill -9 "$pid" 2>/dev/null || true
      sleep 1
    fi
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

case "${1:-}" in
  start)   cmd_start ;;
  stop)    cmd_stop ;;
  status)  cmd_status ;;
  *)       usage ;;
esac
