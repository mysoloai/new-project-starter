#!/usr/bin/env bash
# git-merge-worktree: 把独立 worktree 的分支安全合并回主干(默认 master)
#
# 标准开发流程条款 2 的落地实现:
#   前置校验 → 获取仓库锁 → 跑回归(scripts/regression.sh) → 通过才合并主干 →
#   释放锁 → 自动删除 worktree
# 失败语义: 任何一步失败 → 不合并 + 释放锁 + 保留 worktree(绝不破坏现场)
#
# 用法(在目标 worktree 目录内执行):
#   bash <skill-dir>/scripts/merge_worktree.sh [选项]
#   用 --help 查看全部选项
#
# 环境变量:
#   LOCK_WAIT=60             同 --lock-wait
#   LOCK_TTL=3600            锁最长存活秒数, 超过视为陈旧可夺取
#   MERGE_WORKTREE_UNLOCK=1  强制清理滞留的锁(仅在确认无人在跑时使用)

# 不用 set -e: 全流程失败语义显式控制(关键步骤一律 `|| die`; 条件语句不会被误杀)
set -uo pipefail

die()  { echo "❌ $*" >&2; exit 1; }
warn() { echo "⚠️  $*" >&2; }
info() { echo "$*"; }

usage() {
  cat <<'EOF'
用法: bash merge_worktree.sh [选项]   (在目标 worktree 目录内执行)

选项:
  --worktree <path>      worktree 路径(默认: 当前目录)
  --main-branch <name>   主干分支(默认: master)
  --regression <path>    回归脚本(默认: <worktree>/scripts/regression.sh)
  --skip-regression      显式跳过回归(危险, 会打印警告)
  --no-push              合并后不推送远端(默认推送; 无 origin 时自动跳过)
  --no-remove            合并后不删除 worktree(默认删除)
  --force-remove         删 worktree 时允许未提交/未跟踪文件丢失(默认拒绝)
  --keep-branch          合并后保留本地分支(默认删除; --delete-branch 为兼容别名)
  --lock-wait <sec>      抢不到锁时的等待秒数(默认 60; 0=立即失败)
  --dry-run              只做只读前置校验并打印计划, 不做任何写操作
  -h, --help             显示本帮助

环境变量:
  LOCK_WAIT=60             同 --lock-wait
  LOCK_TTL=3600            锁最长存活秒数, 超过视为陈旧可夺取
  MERGE_WORKTREE_UNLOCK=1  强制清理滞留的锁(仅在确认无人在跑时使用)
EOF
}

# ---------- 参数 ----------
WORKTREE=""; MAIN_BRANCH="master"; REGRESSION=""
SKIP_REGRESSION=0; NO_PUSH=0; NO_REMOVE=0; FORCE_REMOVE=0; KEEP_BRANCH=0; DRY_RUN=0
LOCK_WAIT="${LOCK_WAIT:-60}"
MERGE_SHA=""; TESTED_SHA=""

while [ $# -gt 0 ]; do
  case "$1" in
    --worktree)        [ -n "${2:-}" ] || die "--worktree 需要一个值"; WORKTREE="$2"; shift 2;;
    --main-branch)     [ -n "${2:-}" ] || die "--main-branch 需要一个值"; MAIN_BRANCH="$2"; shift 2;;
    --regression)      [ -n "${2:-}" ] || die "--regression 需要一个值"; REGRESSION="$2"; shift 2;;
    --lock-wait)       [ -n "${2:-}" ] || die "--lock-wait 需要一个值"; LOCK_WAIT="$2"; shift 2;;
    --skip-regression) SKIP_REGRESSION=1; shift;;
    --no-push)         NO_PUSH=1; shift;;
    --no-remove)       NO_REMOVE=1; shift;;
    --force-remove)    FORCE_REMOVE=1; shift;;
    --keep-branch)     KEEP_BRANCH=1; shift;;
    --delete-branch)   shift;;   # 兼容旧参数: 现已默认删除本地分支
    --dry-run)         DRY_RUN=1; shift;;
    -h|--help)         usage; exit 0;;
    *) die "未知参数: $1 (用 --help 查看用法)";;
  esac
done

# ---------- 定位仓库与分支 ----------
[ -n "$WORKTREE" ] || WORKTREE="$(pwd)"
[ -d "$WORKTREE" ] || die "worktree 路径不存在: ${WORKTREE}"
cd "$WORKTREE" || die "无法进入 ${WORKTREE}"
git rev-parse --git-dir >/dev/null 2>&1 || die "不是 git 仓库: ${WORKTREE}"

GIT_DIR_ABS="$(git rev-parse --absolute-git-dir)"
GIT_COMMON="$(cd "$(git rev-parse --git-common-dir)" && pwd)"
[ "$GIT_DIR_ABS" != "$GIT_COMMON" ] || die "当前是主工作区(非独立 worktree)。本脚本只用于合并 worktree 分支; 主工作区请手工 git merge。"

WORKTREE="$(git rev-parse --show-toplevel)"     # 归一化到 worktree 根
MAIN_WORKTREE="$(git worktree list --porcelain | sed -n 's/^worktree //p' | head -1)"
[ -n "$MAIN_WORKTREE" ] || die "无法定位主工作区"
[ "$MAIN_WORKTREE" != "$WORKTREE" ] || die "定位到的主工作区与当前 worktree 相同, 异常退出"

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$BRANCH" != "HEAD" ] || die "worktree 处于 detached HEAD, 无法确定要合并的分支"
[ "$BRANCH" != "$MAIN_BRANCH" ] || die "worktree 正处于主干分支(${MAIN_BRANCH}), 拒绝自合并"
git show-ref --verify --quiet "refs/heads/${MAIN_BRANCH}" || die "主干分支 ${MAIN_BRANCH} 不存在(可用 --main-branch 指定)"

AHEAD="$(git rev-list --count "${MAIN_BRANCH}..${BRANCH}")"

HAS_ORIGIN=0
if git -C "$MAIN_WORKTREE" remote get-url origin >/dev/null 2>&1; then HAS_ORIGIN=1; fi
PUSH=1
if [ "$NO_PUSH" = "1" ] || [ "$HAS_ORIGIN" = "0" ]; then PUSH=0; fi

info "════════ git-merge-worktree ════════"
info "  worktree : ${WORKTREE}"
info "  branch   : ${BRANCH} → ${MAIN_BRANCH} (领先 ${AHEAD} 个提交)"
if [ "$HAS_ORIGIN" = "0" ]; then info "  remote   : 无 origin, 仅本地合并"; fi
if [ "$NO_PUSH" = "1" ] && [ "$HAS_ORIGIN" = "1" ]; then info "  remote   : --no-push, 不推送"; fi

# ---------- 前置校验(只读) ----------
# 未跟踪文件一律显式 `-uall` 检查: 用户 gitconfig 的 status.showUntrackedFiles=no
# 会让默认输出里没有未跟踪文件, 守卫形同虚设(code-review 2026-10-12 实证)
WT_MODS="$(git status --porcelain --untracked-files=no)"
WT_UNTRACKED="$(git status --porcelain -uall | grep '^??' || true)"

if [ "$AHEAD" != "0" ] && [ -n "$WT_MODS" ]; then
  echo "$WT_MODS" | sed 's/^/   /' >&2
  die "worktree 有未提交改动(见上)。请先提交或清理后再合并。"
fi
if [ -n "$WT_UNTRACKED" ]; then
  warn "worktree 有未跟踪文件(列前 10):"
  printf '%s\n' "$WT_UNTRACKED" | sed -n '1,10p' | sed 's/^/   /' >&2
  warn "合并不受影响(未跟踪文件不参与合并); 但删除 worktree 时会因此被拒绝——先处理, 或在清理时显式加 --force-remove"
fi

MAIN_HEAD="$(git -C "$MAIN_WORKTREE" rev-parse --abbrev-ref HEAD)"
MAIN_DIRTY="$(git -C "$MAIN_WORKTREE" status --porcelain --untracked-files=no)"
if [ -n "$MAIN_DIRTY" ]; then
  warn "主工作区存在未提交改动(不阻塞; 合并/快进冲突时 git 会自行中止):"
  echo "$MAIN_DIRTY" | sed 's/^/   /' >&2
fi

# ---------- 仓库锁(目录锁; 实现对齐 skill-sync-to-tapir/scripts/repo_lock.sh) ----------
# 锁名与 skill-sync-to-tapir 共用(skill-sync.lock): 两把私锁互不排队 = "各跑各的",
# 正是仓库规约禁止的——同一仓库的工作区变更必须共用同一把锁(code-review 2026-10-12)
LOCK_DIR="$GIT_COMMON/skill-sync.lock"
LOCK_HELD=0
_lock_owner_file() { printf '%s/owner' "$LOCK_DIR"; }
_lock_field() { sed -n "s/^${1}=//p" "${2}" 2>/dev/null | head -1; }
_lock_pid_alive() { [ -n "${1:-}" ] && ps -p "$1" -o pid= >/dev/null 2>&1; }

_lock_describe() {
  local of; of="$(_lock_owner_file)"
  if [ -f "$of" ]; then
    printf '分支=%s pid=%s 主机=%s 用户=%s 开始=%s' \
      "$(_lock_field label "$of")" "$(_lock_field pid "$of")" "$(_lock_field host "$of")" \
      "$(_lock_field user "$of")" "$(_lock_field started "$of")"
  else
    printf '(锁存在但无 owner 信息)'
  fi
}

# 锁目录存在但 owner 文件还没出现: 只可能是持有者刚 mkdir 完、正在写文件的窗口期,
# 宽限 1s 再判; 1s 后仍无 owner 才算残留(崩溃在 mkdir 与写文件之间)
_lock_owner_missing_grace() {
  local i
  for i in 1 2 3 4 5; do
    sleep 0.2
    [ -f "$(_lock_owner_file)" ] && return 1
  done
  return 0
}

# 0=陈旧可夺取, 1=仍有效
# 判定顺序(2026-10-12 code-review 修正): 同主机一律以"持有进程是否存活"为准——
# 存活即有效(哪怕超过 TTL: 长时间回归是合法长任务, TTL 不能反被用来夺取活锁);
# pid/host 字段缺失(owner 写到一半崩溃)→ 判残留; 仅"异主机"才用 TTL 兜底。
_lock_is_stale() {
  local of; of="$(_lock_owner_file)"
  if [ ! -f "$of" ]; then
    if _lock_owner_missing_grace; then
      echo "   (判据: 锁目录存在但 1s 内始终无 owner 信息, 视为残留)" >&2
      return 0
    fi
    return 1
  fi
  local pid host started now
  pid="$(_lock_field pid "$of")"
  host="$(_lock_field host "$of")"
  started="$(_lock_field started_epoch "$of")"
  now="$(date +%s)"
  if [ "$host" = "$(hostname)" ]; then
    if [ -z "$pid" ]; then
      echo "   (判据: owner 缺 pid 字段, 判为崩溃残留)" >&2
      return 0
    fi
    if _lock_pid_alive "$pid"; then
      if [ -n "$started" ] && [ "$(( now - started ))" -gt "${LOCK_TTL:-3600}" ]; then
        echo "   (提示: 已持有 $(( now - started ))s 超过 LOCK_TTL=${LOCK_TTL:-3600}s, 但持有进程 pid=${pid} 仍存活, 不夺取)" >&2
      fi
      return 1
    fi
    echo "   (判据: 同主机且持有进程 pid=${pid} 已不存在)" >&2
    return 0
  fi
  if [ -z "$host" ]; then
    echo "   (判据: owner 缺 host 字段, 判为崩溃残留)" >&2
    return 0
  fi
  if [ -n "$started" ] && [ "$(( now - started ))" -gt "${LOCK_TTL:-3600}" ]; then
    echo "   (判据: 异主机且已持有 $(( now - started ))s, 超过 LOCK_TTL=${LOCK_TTL:-3600}s)" >&2
    return 0
  fi
  return 1
}

# 原子夺取陈旧锁: mv 重命名成功者唯一; 返回非 0 表示别人先夺到了
_lock_steal() {
  local desc stash
  desc="$(_lock_describe)"
  stash="$LOCK_DIR.stale.$$"
  if mv "$LOCK_DIR" "$stash" 2>/dev/null; then
    echo "⚠️  夺取陈旧锁: ${desc}" >&2
    rm -rf "$stash"
    return 0
  fi
  return 1
}

lock_acquire() {
  local wait="${LOCK_WAIT:-60}"
  local deadline=$(( $(date +%s) + wait ))
  local announced=0

  if { [ "${MERGE_WORKTREE_UNLOCK:-0}" = "1" ] || [ "${SKILL_SYNC_UNLOCK:-0}" = "1" ]; } && [ -d "$LOCK_DIR" ]; then
    local fof fpid fhost
    fof="$(_lock_owner_file)"
    fpid="$(_lock_field pid "$fof")"; fhost="$(_lock_field host "$fof")"
    if [ "$fhost" = "$(hostname)" ] && _lock_pid_alive "$fpid"; then
      echo "⚠️  强制清锁: 但持有进程 pid=${fpid} 仍存活! 若不是误杀请立即 Ctrl-C" >&2
    fi
    echo "🔓 强制清理现有锁 ($(_lock_describe))" >&2
    rm -rf "$LOCK_DIR"
  fi

  while :; do
    if mkdir "$LOCK_DIR" 2>/dev/null; then
      if ! {
        printf 'pid=%s\n' "$$"
        printf 'host=%s\n' "$(hostname)"
        printf 'user=%s\n' "$(id -un)"
        printf 'label=%s\n' "${BRANCH}"
        printf 'started=%s\n' "$(date '+%F %T')"
        printf 'started_epoch=%s\n' "$(date +%s)"
      } > "$(_lock_owner_file)" 2>/dev/null; then
        continue                       # 锁目录在写 owner 前被并发夺取, 重试
      fi
      # 回读校验: 确认 owner 仍是自己, 防止"刚夺到又被别人夺走"的极端并发误判
      if [ "$(_lock_field pid "$(_lock_owner_file)")" = "$$" ]; then
        LOCK_HELD=1
        info "🔒 已获取仓库锁: ${BRANCH} (pid $$)"
        return 0
      fi
      continue
    fi

    if _lock_is_stale; then
      _lock_steal && continue          # 夺取成功 → 立刻重试 mkdir
    fi

    if [ "$announced" = "0" ]; then
      echo "⏳ 仓库正被另一个合并占用: $(_lock_describe)" >&2
      if [ "$wait" -gt 0 ]; then
        echo "   等待其释放(最多 ${wait}s; --lock-wait 0 可改为立即失败)..." >&2
      fi
      announced=1
    fi

    if [ "$wait" -le 0 ] || [ "$(date +%s)" -ge "$deadline" ]; then
      echo "❌ 等待仓库锁超时: $(_lock_describe)" >&2
      echo "   处置: ① 等对方会话结束后重跑; ② 确认是崩溃残留(无人在跑)时, MERGE_WORKTREE_UNLOCK=1 重跑强制清理" >&2
      return 1
    fi
    sleep 2
  done
}

lock_release() {
  [ "${LOCK_HELD:-0}" = "1" ] || return 0
  local of pid
  of="$(_lock_owner_file)"
  pid="$(_lock_field pid "$of")"
  if [ "$pid" = "$$" ]; then                # 只释放自己持有的锁
    rm -rf "$LOCK_DIR"
    info "🔓 已释放仓库锁"
  fi
  LOCK_HELD=0
  return 0
}

trap 'lock_release' EXIT
trap 'lock_release; exit 130' INT TERM

# ---------- 回归 ----------
run_regression() {
  if [ "$SKIP_REGRESSION" = "1" ]; then
    warn "--skip-regression: 已显式跳过回归直接合并(风险自负)"
    return 0
  fi
  local reg="${REGRESSION:-$WORKTREE/scripts/regression.sh}"
  [ -f "$reg" ] || die "未定义回归测试: ${reg} 不存在。请先在项目根补 scripts/regression.sh(约定), 或显式 --skip-regression 跳过。"
  local log="/tmp/merge-worktree-regression-$(date +%Y%m%d-%H%M%S)-$$.log"
  info "🧪 跑回归: ${reg}"
  info "   (输出同时写 ${log})"
  local rc=0
  if [ -x "$reg" ]; then
    ( cd "$WORKTREE" && "$reg" ) 2>&1 | tee "$log"
  else
    ( cd "$WORKTREE" && bash "$reg" ) 2>&1 | tee "$log"
  fi
  # 取被测回归进程的退出码(PIPESTATUS[0]); 不能取管道整体码——若下游读者提前退出,
  # tee 会收 SIGPIPE(141), 把"回归通过"误判成失败(code-review 2026-10-12 实证)
  rc="${PIPESTATUS[0]}"
  if [ "$rc" -ne 0 ]; then
    echo "   ---- 回归日志末 30 行 ----" >&2
    tail -30 "$log" >&2
    die "回归失败(exit=${rc}), 未合并。worktree 保留, 修复后重跑。(完整日志: ${log})"
  fi
  info "✅ 回归通过"
}

# ---------- 合并主干 ----------
merge_main() {
  if [ "$AHEAD" != "0" ]; then
    # ① 主工作区必须在主干上——绝不替用户/其他会话切分支(2026-09-18 事故教训, code-review 2026-10-12)
    local head_now
    head_now="$(git -C "$MAIN_WORKTREE" rev-parse --abbrev-ref HEAD)"
    [ "$head_now" = "$MAIN_BRANCH" ] || die "主工作区当前在 ${head_now}(非 ${MAIN_BRANCH})。绝不替用户切分支——请先切回 ${MAIN_BRANCH} 后重跑。"

    # ② 主工作区不能有未完成的合并: 否则本脚本 merge 失败后的 --abort 会毁掉用户正在解决的冲突
    if git -C "$MAIN_WORKTREE" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
      die "主工作区存在未完成的合并(MERGE_HEAD)。请先处理完再重跑——脚本不会替你做 merge --abort。"
    fi

    # ③ 同步主干基线(与推送解耦: --no-push 只表示"不推", 不代表"不同步")
    if [ "$HAS_ORIGIN" = "1" ]; then
      info "⬇️  git fetch origin"
      git -C "$MAIN_WORKTREE" fetch origin || die "fetch origin 失败"
      local l r
      l="$(git -C "$MAIN_WORKTREE" rev-parse "$MAIN_BRANCH")"
      r="$(git -C "$MAIN_WORKTREE" rev-parse "origin/${MAIN_BRANCH}")"
      if [ "$l" != "$r" ]; then
        if git -C "$MAIN_WORKTREE" merge-base --is-ancestor "$r" "$l"; then
          info "ℹ️  本地 ${MAIN_BRANCH} 领先 origin(如上次 --no-push/push 失败的遗留), 将在合并后补推"
        elif git -C "$MAIN_WORKTREE" merge-base --is-ancestor "$l" "$r"; then
          info "⬇️  快进主干到 origin/${MAIN_BRANCH}"
          git -C "$MAIN_WORKTREE" merge --ff-only "origin/${MAIN_BRANCH}" || die "快进 origin/${MAIN_BRANCH} 失败"
        else
          die "本地 ${MAIN_BRANCH} 与 origin/${MAIN_BRANCH} 已分叉, 请手工处理后重跑。"
        fi
      fi
    fi

    # ④ 回归的提交必须与合并的提交是同一个(回归期间出现新提交则拒绝——未经回归的内容不得进主干)
    local tip_now
    tip_now="$(git rev-parse "$BRANCH")"
    [ "$tip_now" = "$TESTED_SHA" ] || die "回归期间 ${BRANCH} 出现新提交(回归=${TESTED_SHA:0:12}, 当前=${tip_now:0:12})——未经回归的内容不得合并。worktree 保留, 请重跑。"

    info "🔀 git merge --no-ff ${BRANCH} → ${MAIN_BRANCH}"
    if ! git -C "$MAIN_WORKTREE" merge --no-ff -m "Merge branch '${BRANCH}' into ${MAIN_BRANCH}" "$BRANCH"; then
      if git -C "$MAIN_WORKTREE" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
        git -C "$MAIN_WORKTREE" merge --abort >/dev/null 2>&1 || warn "merge --abort 未能完成, 请手工检查主工作区状态"
      fi
      die "合并失败(冲突或与主工作区文件冲突), 已回到合并前状态。worktree 保留, 请处理冲突后重跑。"
    fi
    MERGE_SHA="$(git -C "$MAIN_WORKTREE" rev-parse --short HEAD)"
    info "✅ 已合并: ${MERGE_SHA}"
  else
    info "ℹ️  ${BRANCH} 相对 ${MAIN_BRANCH} 无新提交, 跳过合并(幂等模式)"
  fi

  # ⑤ 无论哪条路径: 确保本地主干最终与远端一致(兜底上次 push 失败 / 幂等重跑的场景)
  if [ "$PUSH" = "1" ]; then
    ensure_main_pushed
  fi
}

# 本地主干与 origin 对齐: 相等=过; 本地领先=补推(上次 push 失败的恢复路径); 本地落后=快进; 分叉=报错
ensure_main_pushed() {
  git -C "$MAIN_WORKTREE" fetch origin || die "fetch origin 失败"
  local l r
  l="$(git -C "$MAIN_WORKTREE" rev-parse "$MAIN_BRANCH")"
  r="$(git -C "$MAIN_WORKTREE" rev-parse "origin/${MAIN_BRANCH}")"
  if [ "$l" = "$r" ]; then
    info "ℹ️  ${MAIN_BRANCH} 与 origin 已一致"
    return 0
  fi
  if git -C "$MAIN_WORKTREE" merge-base --is-ancestor "$r" "$l"; then
    info "⬆️  本地 ${MAIN_BRANCH} 领先 origin, 补推送"
    git -C "$MAIN_WORKTREE" push origin "$MAIN_BRANCH" || die "已合入本地 ${MAIN_BRANCH}, 但 push 失败。请手工 push; 重跑本脚本可继续幂等收尾。"
    info "✅ 已推送 origin/${MAIN_BRANCH}"
  elif git -C "$MAIN_WORKTREE" merge-base --is-ancestor "$l" "$r"; then
    info "⬇️  本地 ${MAIN_BRANCH} 落后 origin, 快进"
    git -C "$MAIN_WORKTREE" merge --ff-only "origin/${MAIN_BRANCH}" || die "快进 origin/${MAIN_BRANCH} 失败"
  else
    die "本地 ${MAIN_BRANCH} 与 origin/${MAIN_BRANCH} 已分叉, 请手工处理后重跑。"
  fi
}

# ---------- 清理 ----------
cleanup() {
  if [ "$NO_REMOVE" != "1" ]; then
    # 删除守卫: tracked 改动 或 未跟踪文件 任一存在即拒绝(除非 --force-remove);
    # `-uall` 覆盖用户 gitconfig 的 status.showUntrackedFiles=no(code-review 2026-10-12)
    local st
    st="$(git -C "$WORKTREE" status --porcelain -uall)"
    if [ "$FORCE_REMOVE" != "1" ] && [ -n "$st" ]; then
      echo "$st" | sed 's/^/   /' >&2
      die "worktree 在流程中产生了未提交/未跟踪文件(见上), 拒绝删除以防丢失。处理后重跑可继续清理(已合并的会幂等跳过); 确认可丢弃时用 --force-remove。"
    fi

    # 分支已并入主干校验: 用 git 原语, 不解析 branch 输出
    # (worktree 场景中"正被其他 worktree 检出"的分支带 + 前缀, 文本解析易误判)
    if ! git -C "$MAIN_WORKTREE" merge-base --is-ancestor "$BRANCH" "$MAIN_BRANCH"; then
      die "分支 ${BRANCH} 未被确认已并入 ${MAIN_BRANCH}, 拒绝删除 worktree。"
    fi

    # ignored 文件: 列清单后随 worktree 删除(默认行为; 要保留用 --no-remove);
    # 枚举失败不静默——"清单为空"绝不能与"没有产物可丢"混同
    local ig n rc_clean=0
    ig="$(git -C "$WORKTREE" clean -ndX 2>&1)" || rc_clean=$?
    if [ "$rc_clean" != "0" ]; then
      warn "ignored 文件清单获取失败: $(printf '%s\n' "$ig" | sed -n '1,3p')"
      warn "无法确认是否有需保留的构建产物——请自行确认(或改用 --no-remove 保留 worktree)"
    else
      ig="$(printf '%s\n' "$ig" | sed 's/^Would remove //')"
      if [ -n "$ig" ]; then
        warn "以下 ignored 文件将随 worktree 一起删除(如需保留请先拷贝):"
        printf '%s\n' "$ig" | sed -n '1,20p' | sed 's/^/   /' >&2
        n="$(printf '%s\n' "$ig" | wc -l | tr -d ' ')"
        if [ "$n" -gt 20 ]; then echo "   ...(共 ${n} 项)" >&2; fi
      fi
    fi

    cd "$MAIN_WORKTREE" 2>/dev/null || cd /    # 离开待删目录, 避免自己的 cwd 被删
    if [ "$FORCE_REMOVE" = "1" ]; then
      git -C "$MAIN_WORKTREE" worktree remove --force "$WORKTREE" || die "worktree 删除失败(--force)"
    else
      git -C "$MAIN_WORKTREE" worktree remove "$WORKTREE" || die "worktree 删除失败(有未跟踪文件? 可用 --force-remove 强制)"
    fi
    info "🧹 已删除 worktree: ${WORKTREE}"
  else
    info "ℹ️  --no-remove: 保留 worktree"
  fi

  # 分支清理独立于 --no-remove 生效(worktree 仍在检出时 git 会拒绝删除——如实报告, 不静默忽略)
  if [ "$KEEP_BRANCH" = "1" ]; then
    info "ℹ️  --keep-branch: 保留本地分支 ${BRANCH}"
  elif git -C "$MAIN_WORKTREE" branch -d "$BRANCH" >/dev/null 2>&1; then
    info "🧹 已删除本地分支 ${BRANCH}"
  else
    warn "本地分支 ${BRANCH} 删除失败(未完全并入主干, 或仍被 worktree 检出), 已保留"
  fi
}

# ---------- 主流程 ----------
if [ "$DRY_RUN" = "1" ]; then
  reg="${REGRESSION:-$WORKTREE/scripts/regression.sh}"
  info "🔎 --dry-run: 前置校验通过, 计划如下(未执行任何写操作):"
  if [ -f "$reg" ]; then
    info "   1) 跑回归: ${reg}"
  else
    info "   1) 跑回归: 脚本缺失(!) ${reg} —— 正式执行会被拒绝(除非 --skip-regression)"
  fi
  info "   2) 获取仓库锁(并发合并排队)"
  if [ "$AHEAD" = "0" ]; then
    info "   3) 跳过合并(无新提交)"
  else
    if [ "$PUSH" = "1" ]; then
      info "   3) 合并: ${MAIN_WORKTREE}: git merge --no-ff ${BRANCH} → ${MAIN_BRANCH}, 并 push origin"
    else
      info "   3) 合并: ${MAIN_WORKTREE}: git merge --no-ff ${BRANCH} → ${MAIN_BRANCH}(不推送)"
    fi
  fi
  if [ "$NO_REMOVE" = "1" ]; then
    info "   4) 释放锁; 保留 worktree(--no-remove)"
  else
    info "   4) 释放锁; 删除 worktree ${WORKTREE}"
  fi
  if [ "$KEEP_BRANCH" = "1" ]; then
    info "   5) 保留本地分支 ${BRANCH}(--keep-branch)"
  else
    info "   5) 删除本地分支 ${BRANCH}(默认; --keep-branch 保留)"
  fi
  exit 0
fi

if [ "$AHEAD" = "0" ] && [ "$NO_REMOVE" = "1" ] && [ "$KEEP_BRANCH" != "1" ]; then
  info "ℹ️  无新提交且 --no-remove, 无事可做。"
  exit 0
fi

lock_acquire || exit 1

if [ "$AHEAD" != "0" ]; then
  TESTED_SHA="$(git rev-parse "$BRANCH")"   # 钉住被回归验证的提交(合并前复核, 防回归期间新提交混入)
  run_regression
fi
merge_main                      # 两条路径都进: 幂等模式也会兜底补推(推送开启时)

lock_release                    # 按标准流程顺序: 合并后先释放锁, 再清理 worktree
cleanup

echo ""
echo "════════ git-merge-worktree 完成 ════════"
echo "  worktree : ${WORKTREE}"
echo "  branch   : ${BRANCH} → ${MAIN_BRANCH}"
if [ -n "$MERGE_SHA" ]; then
  if [ "$PUSH" = "1" ]; then
    echo "  merge    : ${MERGE_SHA} (已推送 origin/${MAIN_BRANCH})"
  else
    echo "  merge    : ${MERGE_SHA} (未推送)"
  fi
fi
if [ "$AHEAD" = "0" ]; then echo "  提交     : 无新提交, 已跳过合并"; fi
exit 0
