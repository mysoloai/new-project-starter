# new-project-starter

一个 Agent Skill：把空目录变成「带 AGENTS.md 研发红线 + 五类文档体系 + 可运行回归」的新项目骨架，并自动完成 `git init`、首次提交与 GitHub 私有仓库创建。

面向 Claude Code / Codex / 豆包等支持 Skill 的 Agent 运行端；生成器本身是纯 Python 标准库脚本，不依赖任何第三方包。

## 为什么需要它

Agent 写代码很快，但每个新项目的规则、目录、文档、合并门禁都要重新交代一遍，结果往往是：

- 每开一个项目，就要重新复制 AGENTS.md / CLAUDE.md；
- 缺回归脚本，合并前没有可执行门禁；
- 任务状态散落在对话里，换会话就断片；
- 目录结构「凭感觉」，几个月后回头找不到东西。

这个技能把上述约定固化成一份可生成、可复用、可演进的工程骨架。**先对齐立项需求，再生成骨架**，避免方向错了整套重建。

## 核心能力

| 能力 | 说明 |
|---|---|
| 立项对齐门禁 | 标准项目先走 brainstorming（≥2 套方案）与 grill-me（钉边界/验收），结论落盘 `docs/design/0001-requirements/requirements.md` |
| AGENTS.md 基线 | ≤150 行，8 节骨架 + 15 条带 Why 的研发红线（worktree 开发、写操作双检、合并抢锁排队、密钥不进仓、自动提交合并推送等） |
| 五类文档体系 | `docs/architecture` / `design` / `ui` / `lessons` / `constraints`，lessons 采用渐进式披露（根 README + 主题子文档 + 季度归档） |
| 轻量任务卡 | 每任务一张 `docs/tasks/<分支名>.md`（目标 / 下一步 / 验证 / 证据），分支名即任务 ID，无编号、无共享账本 |
| 接续视图 | `bash scripts/status.sh` 只读打印当前分支、未提交改动、最近提交、任务卡列表 |
| 真实回归骨架 | `bash scripts/regression.sh` 按技术栈生成，python 栈自带 smoke test 与 venv 保护 |
| 五种技术栈 | `python` / `node` / `web` / `script` / `generic` |
| 自动建仓 | `git init -b main` + 首次提交 + `gh repo create --private --source . --push`（gh 缺失/未登录时自动跳过） |

## 环境要求

- Python 3.11+
- git
- gh CLI（可选，用于自动创建 GitHub 仓库；未安装/未登录时生成器会打印手工命令）
- 一个支持 Skill 的 Agent 运行端（Claude Code / Codex / 豆包等）

**加载技能后先跑这一条**，退出码 `0` 才能继续；未通过前不要运行生成脚本，也不要声称技能可用：

```bash
bash scripts/install_deps.sh --check
```

退出码：`0` 就绪；`1` 必需依赖缺失/版本不足；`2` 还差必须人工完成的步骤。去掉 `--check` 会尝试自动安装能装的依赖（不代登录、不装系统 Python）。脚本会同时探测 `brainstorming`、`grill-me`、`grilling`、`git-merge-worktree`，缺失时打印默认可信源与安装命令，只提示、不阻断。

## 快速上手

### 1. 安装为 Agent 技能

```bash
git clone https://github.com/mysoloai/new-project-starter.git
mkdir -p ~/.claude/skills
ln -s "$PWD/new-project-starter" ~/.claude/skills/new-project-starter
```

Codex 用户链接到 `~/.agents/skills/new-project-starter`；其他运行端使用各自的技能目录。

可选依赖技能与默认可信源：

| 技能 | 用途 | 默认可信源（GitHub 原始项目） | 安装命令 |
|---|---|---|---|
| `brainstorming` | 立项出方案 | [obra/superpowers v7.1.0](https://github.com/obra/superpowers/tree/v7.1.0/skills/brainstorming) | `bash scripts/install_deps.sh --install-skill brainstorming` |
| `grill-me` + `grilling` | 钉细节与验收 | [mattpocock/skills v1.3.2](https://github.com/mattpocock/skills/tree/v1.3.2/skills/productivity/grilling) | `bash scripts/install_deps.sh --install-skill grill-me`（自动带 `grilling`） |
| `git-merge-worktree` | 生成项目的合并门禁 | [本仓库 vendor](https://github.com/mysoloai/new-project-starter/tree/main/vendor/git-merge-worktree) | `bash scripts/install_deps.sh --install-skill git-merge-worktree` |

向用户确认后再安装；安装到其他 Agent 目录加 `--skills-dir <dir>`，覆盖已有版本加 `--force`（先备份）。只从上述默认可信源安装，不要从陌生链接下载技能。所有可选依赖都来自公开 GitHub 原始项目或随仓库分发，不依赖公司内部平台。默认可信源是 GitHub 原始项目（固定 tag），不使用任何公司内部平台；GitHub 不可达时，让用户提供可信来源或跳过该可选技能，按 SKILL.md 的降级方式手工提问。前两个技能缺失时可按 SKILL.md 的降级方式手工提问；`git-merge-worktree` 缺失不阻塞生成，但生成的 AGENTS.md 默认引用它。

### 2. 让 Agent 初始化项目

在 Agent 中直接说：

> 创建一个新项目：本地运行的 A 股市场洞察看板，Python 后端

Agent 会先对齐需求（标准路径），再确认「项目名 / 技术栈 / 一句话定位」，最后运行生成器。

### 3. 或直接命令行生成

```bash
python3 scripts/generate_project.py \
  --name market-board \
  --stack python \
  --description "本地运行的 A 股市场洞察看板"
```

默认生成到 `~/projects/<项目名>`；用 `--base` 换根，`--no-git` 跳过 Git，`--no-github` 跳过远程建仓。

生成后验证：

```bash
cd ~/projects/market-board
bash scripts/status.sh
bash scripts/regression.sh
wc -l AGENTS.md          # ≤150
git remote -v            # 默认指向 gh 当前登录账号下的同名私有仓
```

## 目录结构

```text
new-project-starter/
├── SKILL.md                     # Agent 技能说明与执行步骤
├── scripts/
│   ├── generate_project.py      # 生成器（纯标准库）
│   └── install_deps.sh          # 依赖检查/安装
├── templates/
│   └── requirements.md          # 立项需求基线模板
└── tests/
    └── test_scaffold.py         # 五种技术栈真实生成测试
```

## 验证

```bash
python3 -m unittest discover -s tests -v
```

测试覆盖五种技术栈生成、目录已存在时拒绝覆盖、无 Git 场景、`status.sh` 与 `regression.sh` 可运行。

## 设计取舍

- **不维护任务编号 / 共享账本 / 进度门禁**：编号在多 worktree 间会重号，共享账本进 git 后每个分支都改同一批文件必然冲突。
- **只建必要目录**：不预生成空业务目录，避免「为了结构而结构」。
- **worktree 目录统一 `.worktrees/`（复数）**，并在 `.gitignore` 中忽略。
- **默认建私有仓**：新项目先私有，需要公开时再显式改可见性。

## 协议

[MIT](LICENSE) · Copyright (c) 2026 new-project-starter contributors
