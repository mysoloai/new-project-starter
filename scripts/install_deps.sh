#!/usr/bin/env bash
# 检查 / 安装 new-project-starter 的依赖。
#
# 用法：
#   bash scripts/install_deps.sh --check
#       只检查，不安装；可选技能缺失时打印默认可信源与安装命令
#   bash scripts/install_deps.sh
#       尝试安装能自动安装的必需依赖（不代登录、不装系统 Python）
#   bash scripts/install_deps.sh --install-skill <name> [--skills-dir <dir>] [--force]
#       从默认可信源安装可选技能（GitHub 原始项目，不使用内网 SkillHub）：
#         brainstorming / grill-me / grilling -> GitHub 上游原始项目（固定 tag）
#         git-merge-worktree                  -> 本仓库 vendor/git-merge-worktree/
#
# 退出码：
#   0  必需依赖就绪，可以继续
#   1  必需依赖缺失或版本不足（已尝试安装可自动安装的部分）
#   2  还差必须人工完成的步骤（登录 / 系统级安装 / 密钥）
#
# 说明：本技能必需 python3(>=3.11) 与 git；gh 为可选依赖，
# 未安装或未登录只会让生成器跳过 GitHub 建仓，不影响本地骨架。
# 可选技能缺失只提示、不阻断；安装只允许从默认可信源（GitHub 原始项目）进行。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODE="install"          # check | install | install-skill
INSTALL_SKILL=""
SKILLS_DIR=""
FORCE=0
TMP_DIR=""

usage() {
  cat <<'EOF'
用法：
  bash scripts/install_deps.sh --check
  bash scripts/install_deps.sh
  bash scripts/install_deps.sh --install-skill <name> [--skills-dir <dir>] [--force]

可选技能（默认可信源：GitHub 原始项目，不使用内网 SkillHub）：
  brainstorming                         GitHub obra/superpowers v7.1.0
  grill-me / grilling                   GitHub mattpocock/skills v1.3.2
  git-merge-worktree                    本仓库 vendor/git-merge-worktree/

参数：
  --check              只检查，不安装
  --install-skill N    从默认可信源安装指定可选技能
  --skills-dir DIR     安装目标目录（默认探测 ~/.claude/skills 等常见目录）
  --force              覆盖已存在的技能目录（先备份）
EOF
}

cleanup() {
  if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT

while [ $# -gt 0 ]; do
  case "$1" in
    --check)
      MODE="check"
      ;;
    --install-skill)
      if [ $# -lt 2 ]; then
        echo "--install-skill 需要一个技能名" >&2
        exit 2
      fi
      MODE="install-skill"
      INSTALL_SKILL="$2"
      shift
      ;;
    --skills-dir)
      if [ $# -lt 2 ]; then
        echo "--skills-dir 需要一个目录" >&2
        exit 2
      fi
      SKILLS_DIR="$2"
      shift
      ;;
    --force)
      FORCE=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "未知参数：$1（用 --help 查看用法）" >&2
      exit 2
      ;;
  esac
  shift
done

if [ -n "$SKILLS_DIR" ]; then
  CANDIDATE_DIRS=("$SKILLS_DIR")
else
  CANDIDATE_DIRS=(
    "$HOME/.claude/skills"
    "$HOME/.agents/skills"
    "$HOME/.codex/skills"
    "$HOME/.dsh/skills"
    "$HOME/.raven/skills"
    "$HOME/.config/codemaker/skills"
  )
fi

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

github_repo() {
  case "$1" in
    brainstorming) echo "obra/superpowers" ;;
    grill-me|grilling) echo "mattpocock/skills" ;;
    *) echo "" ;;
  esac
}

github_ref() {
  case "$1" in
    brainstorming) echo "v7.1.0" ;;
    grill-me|grilling) echo "v1.3.2" ;;
    *) echo "" ;;
  esac
}

github_path() {
  case "$1" in
    brainstorming) echo "skills/brainstorming" ;;
    grill-me) echo "skills/productivity/grill-me" ;;
    grilling) echo "skills/productivity/grilling" ;;
    *) echo "" ;;
  esac
}

trusted_source() {
  case "$1" in
    brainstorming|grill-me|grilling)
      echo "GitHub https://github.com/$(github_repo "$1")/tree/$(github_ref "$1")/$(github_path "$1")"
      ;;
    git-merge-worktree)
      echo "GitHub https://github.com/mysoloai/new-project-starter/tree/main/vendor/git-merge-worktree"
      ;;
    *)
      echo ""
      ;;
  esac
}

find_skill() {
  local name="$1" d
  for d in "${CANDIDATE_DIRS[@]}"; do
    if [ -e "$d/$name" ]; then
      printf '%s\n' "$d/$name"
      return 0
    fi
  done
  return 1
}

default_target_dir() {
  local d
  for d in "${CANDIDATE_DIRS[@]}"; do
    if [ -d "$d" ]; then
      printf '%s\n' "$d"
      return 0
    fi
  done
  printf '%s\n' "${CANDIDATE_DIRS[0]}"
}

copy_skill() {
  local src="$1" name="$2" target_root="$3" target backup
  mkdir -p "$target_root"
  target="$target_root/$name"
  if [ -e "$target" ]; then
    if [ "$FORCE" -eq 0 ]; then
      say "    已存在，跳过：$target（如需覆盖加 --force）"
      return 0
    fi
    backup="$target.bak-$(date +%Y%m%d%H%M%S)"
    mv "$target" "$backup"
    say "    已备份旧版本：$backup"
  fi
  cp -R "$src" "$target"
  say "    [OK] 已安装 $name -> $target"
}

install_from_github() {
  local name="$1" target_root="$2" repo ref path url src found
  repo="$(github_repo "$name")"
  ref="$(github_ref "$name")"
  path="$(github_path "$name")"
  url="https://codeload.github.com/$repo/tar.gz/refs/tags/$ref"
  if ! have curl; then
    say "    [FAIL] 缺少 curl；请手工从 GitHub 原始项目安装："
    say "      https://github.com/$repo/tree/$ref/$path"
    return 1
  fi
  if ! have tar; then
    say "    [FAIL] 缺少 tar；请手工从 GitHub 原始项目安装："
    say "      https://github.com/$repo/tree/$ref/$path"
    return 1
  fi
  TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nps-skill.XXXXXX")"
  say "    下载：$url"
  if ! curl -fsSL --max-time 120 -o "$TMP_DIR/src.tar.gz" "$url"; then
    say "    [FAIL] 下载失败；请检查网络/代理，或手工从 GitHub 原始项目安装："
    say "      https://github.com/$repo/tree/$ref/$path"
    return 1
  fi
  mkdir -p "$TMP_DIR/extract"
  if ! tar -xzf "$TMP_DIR/src.tar.gz" -C "$TMP_DIR/extract"; then
    say "    [FAIL] 解压失败；请手工从 GitHub 原始项目安装："
    say "      https://github.com/$repo/tree/$ref/$path"
    return 1
  fi
  found="$(find "$TMP_DIR/extract" -path "*/$path/SKILL.md" -print | head -1)"
  if [ -z "$found" ]; then
    say "    [FAIL] 压缩包里没有 $path/SKILL.md；请检查上游版本"
    return 1
  fi
  src="$(dirname "$found")"
  if ! grep -q "^name: $name$" "$src/SKILL.md"; then
    say "    [FAIL] 上游技能名与 $name 不符，拒绝安装"
    return 1
  fi
  copy_skill "$src" "$name" "$target_root"
}

install_vendor_skill() {
  local name="$1" target_root="$2" src
  src="$SCRIPT_DIR/../vendor/$name"
  if [ ! -d "$src" ]; then
    say "    [FAIL] 本仓库缺少 vendor/$name/；请重新获取完整仓库"
    return 1
  fi
  copy_skill "$src" "$name" "$target_root"
}

install_one() {
  local name="$1" target_root="$2"
  case "$name" in
    brainstorming|grill-me|grilling)
      install_from_github "$name" "$target_root"
      ;;
    git-merge-worktree)
      install_vendor_skill "$name" "$target_root"
      ;;
    *)
      say "不支持的技能：$name"
      say "可选：brainstorming / grill-me / grilling / git-merge-worktree"
      return 2
      ;;
  esac
}

if [ "$MODE" = "install-skill" ]; then
  target_root="$(default_target_dir)"
  say "==> 从默认可信源安装可选技能：$INSTALL_SKILL"
  say "    目标目录：$target_root"
  say "    可信源：$(trusted_source "$INSTALL_SKILL")"
  install_one "$INSTALL_SKILL" "$target_root" || exit 1
  if [ "$INSTALL_SKILL" = "grill-me" ]; then
    say "    grill-me 依赖 grilling，一并安装"
    install_one "grilling" "$target_root" || exit 1
  fi
  say ""
  say "==> 安装完成；重跑检查：bash scripts/install_deps.sh --check"
  exit 0
fi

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
OPTIONAL_SKILLS=(brainstorming grill-me grilling git-merge-worktree)
for skill in "${OPTIONAL_SKILLS[@]}"; do
  found_path="$(find_skill "$skill" || true)"
  if [ -n "$found_path" ]; then
    say "    OK: $skill -> $found_path"
  else
    say "    未找到: $skill"
    say "      默认可信源: $(trusted_source "$skill")"
    if [ -n "$SKILLS_DIR" ]; then
      say "      安装: bash scripts/install_deps.sh --install-skill $skill --skills-dir \"$SKILLS_DIR\""
    else
      say "      安装: bash scripts/install_deps.sh --install-skill $skill"
    fi
  fi
done

# 自动安装：只处理能安全自动安装的必需依赖；Python 与登录不代做。
if [ "$MODE" = "install" ] && [ "${#MISSING[@]}" -gt 0 ]; then
  for dep in "${MISSING[@]}"; do
    if [ "$dep" = "git" ]; then
      install_git || true
    fi
  done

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
say "    缺失的可选技能按上面的 GitHub 原始来源与安装命令补齐。"
say "    生成项目命令：python3 scripts/generate_project.py --name <项目名> --stack <python|node|web|script|generic> --description \"<一句话定位>\""
exit 0
