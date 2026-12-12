#!/usr/bin/env bash
# 检查 / 安装 new-project-starter 的依赖。
#
# 用法：
#   bash scripts/install_deps.sh --check   只检查，不安装
#   bash scripts/install_deps.sh           尝试安装能自动安装的依赖
#
# 退出码：
#   0  必需依赖就绪，可以继续
#   1  必需依赖缺失或版本不足（已尝试安装可自动安装的部分）
#   2  还差必须人工完成的步骤（登录 / 系统级安装 / 密钥）
#
# 说明：本技能必需 python3(>=3.11) 与 git；gh 为可选依赖，
# 未安装或未登录只会让生成器跳过 GitHub 建仓，不影响本地骨架。
# 同时探测 brainstorming / grill-me / git-merge-worktree 等可选技能，
# 缺失只提示、不影响退出码；git-merge-worktree 缺失会影响生成项目的合并门禁。
set -euo pipefail

CHECK_ONLY=0
case "${1:-}" in
  --check) CHECK_ONLY=1 ;;
  ""|--install) ;;
  *)
    echo "未知参数：$1（可用：--check）" >&2
    exit 2
    ;;
esac

MISSING=()
MANUAL=()

have() { command -v "$1" >/dev/null 2>&1; }

python_ok() {
  have python3 || return 1
  python3 -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 11) else 1)' 2>/dev/null
}

say() { printf '%s\n' "$*"; }

install_git() {
  if have brew; then
    say "==> 尝试 brew install git"
    brew install git
  elif have apt-get; then
    if [ "$(id -u)" = "0" ]; then
      say "==> 尝试 apt-get install -y git"
      apt-get update && apt-get install -y git
    elif sudo -n true 2>/dev/null; then
      say "==> 尝试 sudo apt-get install -y git"
      sudo -n apt-get update && sudo -n apt-get install -y git
    else
      MANUAL+=("git：需要系统级安装（sudo apt-get install -y git）")
      return 1
    fi
  else
    MANUAL+=("git：请用系统包管理器安装（macOS: brew install git；Debian/Ubuntu: apt-get install -y git）")
    return 1
  fi
}

say "==> 检查 python3 (>=3.11)"
if python_ok; then
  say "    OK: $(python3 --version 2>&1)"
else
  if have python3; then
    say "    版本过低: $(python3 --version 2>&1)，需要 3.11+"
  else
    say "    未找到 python3"
  fi
  MISSING+=("python3>=3.11")
fi

say "==> 检查 git"
if have git; then
  say "    OK: $(git --version)"
else
  say "    未找到 git"
  MISSING+=("git")
fi

say "==> 检查 gh（可选）"
if have gh; then
  say "    OK: $(gh --version | head -1)"
  if gh auth status >/dev/null 2>&1; then
    say "    已登录；生成器可自动创建 GitHub 私有仓库"
  else
    say "    未登录；生成器会跳过 GitHub 建仓。需要时执行: gh auth login"
  fi
else
  say "    未安装；生成器会跳过 GitHub 建仓（可选）"
  say "    需要时安装: macOS 'brew install gh'，Debian/Ubuntu 'apt-get install -y gh'"
fi

say "==> 检查可选技能（缺失只提示，不阻断）"
SKILL_DIRS=(
  "$HOME/.claude/skills"
  "$HOME/.agents/skills"
  "$HOME/.codex/skills"
  "$HOME/.dsh/skills"
  "$HOME/.raven/skills"
  "$HOME/.config/codemaker/skills"
)
for skill in brainstorming grill-me git-merge-worktree; do
  found=""
  for d in "${SKILL_DIRS[@]}"; do
    if [ -e "$d/$skill" ]; then found="$d/$skill"; break; fi
  done
  if [ -n "$found" ]; then
    say "    OK: $skill -> $found"
  else
    case "$skill" in
      git-merge-worktree)
        say "    未找到: $skill（生成的项目默认引用它；缺失时安装，或改生成后的 AGENTS.md 合并入口）"
        ;;
      *)
        say "    未找到: $skill（可选；按 SKILL.md 的降级方式处理）"
        ;;
    esac
  fi
done

# 自动安装：只处理能安全自动安装的依赖；Python 与登录不代做。
if [ "$CHECK_ONLY" = "0" ] && [ "${#MISSING[@]}" -gt 0 ]; then
  for dep in "${MISSING[@]}"; do
    if [ "$dep" = "git" ]; then
      install_git || true
    fi
  done

  # 安装后复核
  REMAIN=()
  for dep in "${MISSING[@]}"; do
    case "$dep" in
      git) have git || REMAIN+=("$dep") ;;
      python3*) python_ok || REMAIN+=("$dep") ;;
      *) REMAIN+=("$dep") ;;
    esac
  done
  MISSING=("${REMAIN[@]+"${REMAIN[@]}"}")
fi

if ! python_ok; then
  MANUAL+=("python3>=3.11：请安装 Python 3.11+（macOS: brew install python@3.12；或使用 pyenv）")
fi

if [ "${#MISSING[@]}" -gt 0 ] || [ "${#MANUAL[@]}" -gt 0 ]; then
  say ""
  say "==> 未就绪项"
  for dep in "${MISSING[@]+"${MISSING[@]}"}"; do say "    - $dep"; done
  for item in "${MANUAL[@]+"${MANUAL[@]}"}"; do say "    - $item"; done
  say ""
  say "gh 是可选依赖；只要 python3>=3.11 与 git 就绪即可生成骨架。"
  exit 1
fi

say ""
say "==> 必需依赖就绪；可以进入 SKILL.md 的 Step 0。"
say "    生成项目命令：python3 scripts/generate_project.py --name <项目名> --stack <python|node|web|script|generic> --description \"<一句话定位>\""
exit 0
