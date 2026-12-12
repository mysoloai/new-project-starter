#!/usr/bin/env bash
# git-merge-worktree 端到端测试(沙箱, 不碰任何真实仓库)
# 覆盖: happy path / 回归失败 / 缺回归(拒绝 + --skip-regression 放行) / 脏 worktree 拒绝 /
#       无 origin 仅本地 / 双 worktree 并发争锁序列化
# 复跑: bash tests/run_tests.sh
set -uo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$SKILL_DIR/scripts/merge_worktree.sh"
SANDBOX="${TMPDIR:-/tmp}/gmw-test-$$"
[ -f "$SCRIPT" ] || { echo "❌ 脚本不存在: $SCRIPT" >&2; exit 1; }   # 防"脚本被删、测试仍全绿"
PASS=0; FAIL=0

note() { printf '\n== %s ==\n' "$*"; }
ok()   { PASS=$((PASS+1)); echo "  ✅ $*"; }
bad()  { FAIL=$((FAIL+1)); echo "  ❌ $*"; }
assert() { local desc="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi; }

# 注意: 不用 grep -q —— grep 命中即退出会让左侧 git 收到 SIGPIPE(141),
# 在 pipefail 下把"命中"误判成失败(实测: log 第一行即命中的分支随机误报)
have_merge()  { git -C "$1" log --oneline --merges 2>/dev/null | grep -F "$2" >/dev/null; }
no_merge()    { ! git -C "$1" log --oneline --merges 2>/dev/null | grep -F "$2" >/dev/null; }
no_lock()     { [ ! -d "$1/.git/skill-sync.lock" ]; }

make_repo() { # make_repo <root> <yes|no(是否有 origin)>
  local root="$1" with_origin="$2"
  mkdir -p "$root/repo/scripts"
  if [ "$with_origin" = "yes" ]; then
    git init -q --bare -b master "$root/origin.git"
    git -C "$root/repo" init -q -b master
    git -C "$root/repo" remote add origin "$root/origin.git"
  else
    git -C "$root/repo" init -q -b master
  fi
  git -C "$root/repo" config user.email t@example.com
  git -C "$root/repo" config user.name t
  cat > "$root/repo/scripts/regression.sh" <<'EOF'
#!/usr/bin/env bash
echo "regression ok"
exit 0
EOF
  chmod +x "$root/repo/scripts/regression.sh"
  git -C "$root/repo" add -A
  git -C "$root/repo" commit -qm init
  if [ "$with_origin" = "yes" ]; then
    git -C "$root/repo" push -q -u origin master
  fi
}

commit_file() { # commit_file <worktree> <file> <content> <msg>
  printf '%s\n' "$3" > "$1/$2"
  git -C "$1" add -A
  git -C "$1" commit -qm "$4"
}

mkdir -p "$SANDBOX"

# ---------- 用例1: happy path ----------
note "用例1: happy path(锁 → 回归 → 合并 → 推送 → 删 worktree)"
D="$SANDBOX/t1"; make_repo "$D" yes
git -C "$D/repo" worktree add -q -b feat/add "$D/wt" master
commit_file "$D/wt" new.txt "hi" "feat commit"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "exit 0"; else bad "exit=$rc"; sed 's/^/   /' "$D/out.log"; fi
assert "master 出现 merge 提交" have_merge "$D/repo" "feat/add"
assert "已推送 origin" have_merge "$D/origin.git" "feat/add"
if [ ! -d "$D/wt" ]; then ok "worktree 已删除"; else bad "worktree 仍在"; fi
assert "锁已释放" no_lock "$D/repo"
assert "本地 master 与 origin 一致" bash -c "[ \"\$(git -C '$D/repo' rev-parse master)\" = \"\$(git -C '$D/origin.git' rev-parse master)\" ]"

# ---------- 用例2: 回归失败 ----------
note "用例2: 回归失败 → 不合并、保留 worktree、释放锁"
D="$SANDBOX/t2"; make_repo "$D" yes
cat > "$D/repo/scripts/regression.sh" <<'EOF'
#!/usr/bin/env bash
echo "boom"; exit 1
EOF
git -C "$D/repo" commit -qam "regression fail"
git -C "$D/repo" worktree add -q -b feat/x "$D/wt" master
commit_file "$D/wt" f.txt "x" "x"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out.log" 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then ok "非 0 退出(rc=$rc)"; else bad "应当失败却 rc=0"; fi
assert "未合并" no_merge "$D/repo" "feat/x"
if [ -d "$D/wt" ]; then ok "worktree 保留"; else bad "worktree 被误删"; fi
assert "锁已释放" no_lock "$D/repo"
if grep -q "回归失败" "$D/out.log"; then ok "输出指明回归失败"; else bad "输出缺回归失败说明"; fi

# ---------- 用例3: 缺回归脚本 ----------
note "用例3: 缺回归 → 拒绝; --skip-regression 放行"
D="$SANDBOX/t3"; make_repo "$D" yes
git -C "$D/repo" rm -q scripts/regression.sh
git -C "$D/repo" commit -qm "rm regression"
git -C "$D/repo" worktree add -q -b feat/y "$D/wt" master
commit_file "$D/wt" f.txt "y" "y"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out.log" 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then ok "缺回归被拒绝"; else bad "缺回归竟然放行"; fi
if grep -q "未定义回归" "$D/out.log"; then ok "拒绝理由正确(未定义回归)"; else bad "拒绝信息缺失"; fi
assert "未合并" no_merge "$D/repo" "feat/y"
( cd "$D/wt" && bash "$SCRIPT" --skip-regression --lock-wait 5 ) > "$D/out2.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "--skip-regression 放行成功"; else bad "skip rc=$rc"; sed 's/^/   /' "$D/out2.log"; fi
assert "已合并" have_merge "$D/repo" "feat/y"
if [ ! -d "$D/wt" ]; then ok "worktree 已删除"; else bad "worktree 残留"; fi

# ---------- 用例4: 脏 worktree ----------
note "用例4: worktree 有未提交改动 → 拒绝合并"
D="$SANDBOX/t4"; make_repo "$D" yes
git -C "$D/repo" worktree add -q -b feat/z "$D/wt" master
commit_file "$D/wt" f.txt "z" "z"
echo dirty >> "$D/wt/f.txt"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out.log" 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then ok "脏 worktree 被拒绝"; else bad "脏 worktree 竟然放行"; fi
if grep -q "未提交改动" "$D/out.log"; then ok "拒绝理由正确(未提交改动)"; else bad "拒绝信息缺失"; fi
assert "未合并" no_merge "$D/repo" "feat/z"
if [ -d "$D/wt" ]; then ok "worktree 保留"; else bad "worktree 被误删"; fi

# ---------- 用例5: 无 origin ----------
note "用例5: 无 origin → 仅本地合并"
D="$SANDBOX/t5"; make_repo "$D" no
git -C "$D/repo" worktree add -q -b feat/local "$D/wt" master
commit_file "$D/wt" f.txt "l" "l"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "exit 0"; else bad "rc=$rc"; sed 's/^/   /' "$D/out.log"; fi
assert "已本地合并" have_merge "$D/repo" "feat/local"
if grep -q "无 origin" "$D/out.log"; then ok "输出说明仅本地合并"; else bad "缺无 origin 说明"; fi
if [ ! -d "$D/wt" ]; then ok "worktree 已删除"; else bad "worktree 残留"; fi

# ---------- 用例6: 并发争锁 ----------
note "用例6: 双 worktree 并发争锁 → 临界区严格序列化"
D="$SANDBOX/t6"; make_repo "$D" yes
cat > "$D/repo/scripts/regression.sh" <<'EOF'
#!/usr/bin/env bash
TS="$(python3 -c 'import time;print(int(time.time()*1000))')"
echo "start $TS" >> "$REGRESSION_TRACE"
sleep 3
TS2="$(python3 -c 'import time;print(int(time.time()*1000))')"
echo "end $TS2" >> "$REGRESSION_TRACE"
exit 0
EOF
git -C "$D/repo" commit -qam "slow regression"
git -C "$D/repo" worktree add -q -b feat/c1 "$D/wt1" master
git -C "$D/repo" worktree add -q -b feat/c2 "$D/wt2" master
commit_file "$D/wt1" f1.txt "1" "c1"
commit_file "$D/wt2" f2.txt "2" "c2"
export REGRESSION_TRACE="$D/trace.txt"; : > "$REGRESSION_TRACE"
( cd "$D/wt1" && bash "$SCRIPT" --lock-wait 30 ) > "$D/o1.log" 2>&1 & P1=$!
( cd "$D/wt2" && bash "$SCRIPT" --lock-wait 30 ) > "$D/o2.log" 2>&1 & P2=$!
wait "$P1"; R1=$?
wait "$P2"; R2=$?
if [ "$R1" -eq 0 ] && [ "$R2" -eq 0 ]; then
  ok "两个合并全部成功"
else
  bad "rc1=$R1 rc2=$R2"
  tail -6 "$D/o1.log" | sed 's/^/   /'
  tail -6 "$D/o2.log" | sed 's/^/   /'
fi
assert "feat/c1 已并入" have_merge "$D/repo" "feat/c1"
assert "feat/c2 已并入" have_merge "$D/repo" "feat/c2"
ORDER="$(sort -k2 -n "$D/trace.txt" | awk '{print $1}' | tr '\n' ' ')"
if [ "$ORDER" = "start end start end " ]; then
  ok "临界区严格序列化(start end start end, 无交叠)"
else
  bad "临界区交叠: ${ORDER}"
fi
assert "锁已释放" no_lock "$D/repo"
if [ ! -d "$D/wt1" ] && [ ! -d "$D/wt2" ]; then ok "两个 worktree 均已删除"; else bad "worktree 残留"; fi

# ---------- 用例7: --dry-run / --no-remove / 默认删分支 / --keep-branch ----------
note "用例7: --dry-run 无副作用; --no-remove 保留; 默认删分支; --keep-branch 保留分支"
D="$SANDBOX/t7"; make_repo "$D" yes
git -C "$D/repo" worktree add -q -b feat/dry "$D/wt" master
commit_file "$D/wt" f.txt "d" "d"
( cd "$D/wt" && bash "$SCRIPT" --dry-run ) > "$D/out1.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "dry-run exit 0"; else bad "dry-run rc=$rc"; fi
assert "dry-run 未合并" no_merge "$D/repo" "feat/dry"
if [ -d "$D/wt" ]; then ok "dry-run 未动 worktree"; else bad "dry-run 竟删了 worktree"; fi
assert "dry-run 未建锁" no_lock "$D/repo"
( cd "$D/wt" && bash "$SCRIPT" --no-remove --lock-wait 5 ) > "$D/out2.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "--no-remove exit 0"; else bad "no-remove rc=$rc"; sed 's/^/   /' "$D/out2.log"; fi
assert "已合并" have_merge "$D/repo" "feat/dry"
if [ -d "$D/wt" ]; then ok "worktree 保留(--no-remove)"; else bad "worktree 被删"; fi
if git -C "$D/repo" show-ref --verify --quiet refs/heads/feat/dry; then ok "分支保留(worktree 仍检出, 默认删分支如实降级)"; else bad "分支被删(不该)"; fi
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out3.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "待清理场景幂等重跑 exit 0"; else bad "rc=$rc"; sed 's/^/   /' "$D/out3.log"; fi
if [ ! -d "$D/wt" ]; then ok "worktree 已删除(幂等清理)"; else bad "worktree 残留"; fi
if git -C "$D/repo" show-ref --verify --quiet refs/heads/feat/dry; then bad "本地分支未删除(默认应删)"; else ok "本地分支已删除(默认行为)"; fi

# --keep-branch: 分支保留
git -C "$D/repo" worktree add -q -b feat/keep "$D/wt2" master
commit_file "$D/wt2" f2.txt "e" "e"
( cd "$D/wt2" && bash "$SCRIPT" --keep-branch --lock-wait 5 ) > "$D/out4.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "--keep-branch exit 0"; else bad "rc=$rc"; sed 's/^/   /' "$D/out4.log"; fi
if [ ! -d "$D/wt2" ]; then ok "worktree 已删除"; else bad "worktree 残留"; fi
if git -C "$D/repo" show-ref --verify --quiet refs/heads/feat/keep; then ok "分支保留(--keep-branch)"; else bad "--keep-branch 竟删了分支"; fi

# ---------- 用例8: push 失败恢复 ----------
note "用例8: push 失败 → 保留现场(不删 worktree); 修复后重跑幂等补推并清理"
D="$SANDBOX/t8"; make_repo "$D" yes
cat > "$D/origin.git/hooks/pre-receive" <<'EOF'
#!/usr/bin/env bash
echo "rejected by test hook" >&2
exit 1
EOF
chmod +x "$D/origin.git/hooks/pre-receive"
git -C "$D/repo" worktree add -q -b feat/push "$D/wt" master
commit_file "$D/wt" f.txt "p" "p"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out1.log" 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then ok "push 被拒 → 非 0 退出"; else bad "push 被拒却 rc=0"; fi
assert "已合并到本地 master" have_merge "$D/repo" "feat/push"
if [ -d "$D/wt" ]; then ok "worktree 保留(push 未成)"; else bad "worktree 被误删"; fi
if have_merge "$D/origin.git" "feat/push"; then bad "origin 竟收到了推送"; else ok "origin 未更新(符合预期)"; fi
rm -f "$D/origin.git/hooks/pre-receive"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out2.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "修复后重跑 exit 0(幂等补推)"; else bad "重跑 rc=$rc"; sed 's/^/   /' "$D/out2.log"; fi
assert "origin 已补推" have_merge "$D/origin.git" "feat/push"
if [ ! -d "$D/wt" ]; then ok "补推后 worktree 已删除"; else bad "worktree 残留"; fi

# ---------- 用例9: 主工作区有未完成合并 → 拒绝, 不碰用户现场 ----------
note "用例9: 主工作区 MERGE_HEAD 存在 → 前置拒绝, 绝不替用户 abort"
D="$SANDBOX/t9"; make_repo "$D" yes
git -C "$D/repo" worktree add -q -b feat/mh "$D/wt" master
commit_file "$D/wt" f.txt "m" "m"
git -C "$D/repo" checkout -qb side master
commit_file "$D/repo" g.txt "side" "side"
git -C "$D/repo" checkout -q master
commit_file "$D/repo" g.txt "master" "master"
git -C "$D/repo" merge side >/dev/null 2>&1 || true     # 制造冲突 → MERGE_HEAD 存在
if [ -f "$D/repo/.git/MERGE_HEAD" ]; then ok "现场就绪(MERGE_HEAD 存在)"; else bad "未能制造 MERGE_HEAD"; fi
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out.log" 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then ok "被拒绝(非 0)"; else bad "竟放行"; fi
if [ -f "$D/repo/.git/MERGE_HEAD" ]; then ok "用户现场未被 abort(MERGE_HEAD 仍在)"; else bad "用户合并现场被脚本 abort!"; fi
assert "未合并 feat/mh" no_merge "$D/repo" "feat/mh"

# ---------- 用例10: 未跟踪文件守卫 ----------
note "用例10: 未跟踪文件(含 showUntrackedFiles=no 规避场景) → 合并但拒绝删除; --force-remove 可清"
D="$SANDBOX/t10"; make_repo "$D" yes
git -C "$D/repo" config status.showUntrackedFiles no    # 用户提速开关: 守卫必须仍然可见
git -C "$D/repo" worktree add -q -b feat/ut "$D/wt" master
commit_file "$D/wt" f.txt "u" "u"
printf 'notes\n' > "$D/wt/notes.txt"
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out1.log" 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then ok "有未跟踪文件 → 拒绝删除(非 0)"; else bad "竟 rc=0(未跟踪文件已丢!)"; fi
assert "已合并" have_merge "$D/repo" "feat/ut"
if [ -d "$D/wt" ]; then ok "worktree 保留"; else bad "worktree 被删"; fi
if [ -f "$D/wt/notes.txt" ]; then ok "未跟踪文件仍在(没丢)"; else bad "未跟踪文件丢了"; fi
( cd "$D/wt" && bash "$SCRIPT" --force-remove --lock-wait 5 ) > "$D/out2.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "--force-remove 重跑 exit 0"; else bad "rc=$rc"; sed 's/^/   /' "$D/out2.log"; fi
if [ ! -d "$D/wt" ]; then ok "worktree 已清掉(--force-remove)"; else bad "worktree 残留"; fi

# ---------- 用例11: 锁的陈旧判定 ----------
note "用例11: 部分 owner=残留可夺取; 活进程超 TTL=不夺取"
D="$SANDBOX/t11"; make_repo "$D" yes
git -C "$D/repo" worktree add -q -b feat/lk "$D/wt" master
commit_file "$D/wt" f.txt "l" "l"
mkdir -p "$D/repo/.git/skill-sync.lock"
printf 'pid=%s\n' 999999 > "$D/repo/.git/skill-sync.lock/owner"     # 写到一半(缺 host), pid 已死
( cd "$D/wt" && bash "$SCRIPT" --lock-wait 5 ) > "$D/out1.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "部分 owner 残留锁被正确夺取并完成"; else bad "rc=$rc"; grep -E "判据|夺取|超时" "$D/out1.log" | sed 's/^/   /'; fi
assert "已合并" have_merge "$D/repo" "feat/lk"
git -C "$D/repo" worktree add -q -b feat/lk2 "$D/wt2" master
commit_file "$D/wt2" f2.txt "l2" "l2"
sleep 300 & LOCKPID=$!
mkdir -p "$D/repo/.git/skill-sync.lock"
{ printf 'pid=%s\n' "$LOCKPID"; printf 'host=%s\n' "$(hostname)"; printf 'started_epoch=%s\n' "$(( $(date +%s) - 99999 ))"; } > "$D/repo/.git/skill-sync.lock/owner"
( cd "$D/wt2" && LOCK_TTL=3600 bash "$SCRIPT" --lock-wait 3 ) > "$D/out2.log" 2>&1; rc=$?
kill "$LOCKPID" 2>/dev/null
if [ "$rc" -ne 0 ]; then ok "活进程锁(超TTL)未被夺取, 等待超时失败"; else bad "竟然夺取了活进程的锁!"; fi
if [ -f "$D/repo/.git/skill-sync.lock/owner" ]; then ok "锁未被破坏, 仍在"; else bad "锁被夺走了"; fi
assert "未合并(被锁挡住)" no_merge "$D/repo" "feat/lk2"
rm -rf "$D/repo/.git/skill-sync.lock"

# ---------- 结果 ----------
echo ""
echo "════════ 结果: PASS=$PASS FAIL=$FAIL ════════"
if [ "$FAIL" -eq 0 ]; then
  rm -rf "$SANDBOX"
  echo "沙箱已清理。"
  exit 0
else
  echo "沙箱保留供排查: $SANDBOX"
  exit 1
fi
