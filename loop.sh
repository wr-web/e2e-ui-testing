#!/usr/bin/env bash
# ============================================================
# loop.sh — 前沿 e2e/ui 测试方案 自学习循环
#
# 驱动文档：
#   PROMPT.md  提示词模版（每次迭代给 kimi-k3 的执行指令）
#   STATE.md   状态转换文档（状态机 + 当前状态 + 转换日志）
#   QUEUE.md   任务队列文档（由 deepseek-v4-pro 维护/再生成）
#
# 用法：
#   ./loop.sh            # 持续循环（默认 20 次，可用 MAX_ITERS=50 ./loop.sh 覆盖）
#   ./loop.sh once       # 只跑 1 次迭代（调试用）
#   ./loop.sh queue      # 仅强制再生成任务队列
#   touch .stop          # 优雅停止循环（下一轮迭代前退出）
#
# 环境变量：
#   LOOP_MODEL   循环执行模型（默认 opencode-go/kimi-k3）
#   QUEUE_MODEL  队列维护模型（默认 opencode-go/deepseek-v4-pro）
#   MAX_ITERS    最大迭代次数（默认 20）
#   SLEEP_SECS   迭代间隔秒数（默认 10）
# ============================================================
set -uo pipefail
cd "$(dirname "$0")"

LOOP_MODEL="${LOOP_MODEL:-opencode-go/kimi-k3}"
QUEUE_MODEL="${QUEUE_MODEL:-opencode-go/deepseek-v4-pro}"
MAX_ITERS="${MAX_ITERS:-20}"
SLEEP_SECS="${SLEEP_SECS:-10}"
MAX_CONSEC_FAILS=3
ITER_TIMEOUT=1500   # 单次迭代超时秒数（仅当系统有 gtimeout 时生效）

mkdir -p logs knowledge

log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a logs/loop.log; }

# 包装 opencode run：有 gtimeout 则加超时保护
orun() {
  if command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$ITER_TIMEOUT" opencode run --auto "$@"
  else
    opencode run --auto "$@"
  fi
}

# 队列中是否还有 pending 任务
has_pending_tasks() {
  grep -Eq '\|[[:space:]]*pending[[:space:]]*\|' QUEUE.md
}

# 调 deepseek-v4-pro 再生成任务队列（只改 QUEUE.md）
regen_queue() {
  log "队列已空，调用 $QUEUE_MODEL 再生成任务队列…"
  orun -m "$QUEUE_MODEL" --title "queue-regen-$(date +%m%d-%H%M)" \
    "请阅读 QUEUE.md 顶部的《维护规则》并严格遵守：先读 knowledge/INDEX.md 避免与已学主题重复，然后只在 QUEUE.md 的任务表中追加 8~12 个新的前沿 e2e/ui 测试研究任务（状态 pending，ID 递增）。同时可把已 done 的行压缩归档为一行汇总。不要创建或修改其他任何文件。" \
    >> logs/queue.log 2>&1
  local rc=$?
  [ $rc -eq 0 ] && log "队列再生成完成" || log "队列再生成失败 (rc=$rc)"
  return $rc
}

# 跑一轮学习迭代（kimi-k3，全新 session，不累积上下文 = 省 token）
run_iteration() {
  local iter="$1"
  log "迭代 $iter 开始（${LOOP_MODEL}）…"
  orun -m "$LOOP_MODEL" --title "loop-iter-$iter" \
    "请严格按 PROMPT.md 执行一次学习迭代：先读 STATE.md 与 QUEUE.md，按 PLAN→RESEARCH→RECORD→REFLECT 完成一个任务并更新这两个文档。这是第 $iter 次迭代。" \
    > "logs/iter-$(printf '%03d' "$iter").log" 2>&1
  local rc=$?
  if [ $rc -eq 0 ]; then
    log "迭代 $iter 完成"
  else
    log "迭代 $iter 失败 (rc=$rc)，详见 logs/iter-$(printf '%03d' "$iter").log"
  fi
  return $rc
}

# ---------------- 子命令 ----------------
case "${1:-}" in
  once)
    has_pending_tasks || regen_queue
    run_iteration 1
    exit $?
    ;;
  queue)
    regen_queue
    exit $?
    ;;
  "") ;;
  *)
    echo "未知参数: $1（可用: once | queue）" >&2
    exit 2
    ;;
esac

# ---------------- 主循环 ----------------
log "===== 自学习循环启动：模型=${LOOP_MODEL}，队列模型=${QUEUE_MODEL}，MAX_ITERS=${MAX_ITERS} ====="
iter=0
fails=0
while [ "$iter" -lt "$MAX_ITERS" ]; do
  if [ -f .stop ]; then
    log "检测到 .stop 文件，优雅退出"
    break
  fi

  if ! has_pending_tasks; then
    regen_queue
    if ! has_pending_tasks; then
      log "再生成后队列仍无 pending 任务，结束循环"
      break
    fi
  fi

  iter=$((iter + 1))
  if run_iteration "$iter"; then
    fails=0
  else
    fails=$((fails + 1))
    if [ "$fails" -ge "$MAX_CONSEC_FAILS" ]; then
      log "连续失败 $fails 次，退出循环"
      break
    fi
  fi

  sleep "$SLEEP_SECS"
done

log "===== 循环结束，共执行 $iter 次迭代 ====="
