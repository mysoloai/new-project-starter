---
name: new-project-starter
display_name: 新项目初始化
version: "2.3.4"
description: 创建新项目的标准化骨架。加载技能后先执行 `bash scripts/install_deps.sh --check`，退出码 0 再继续。首次立项先做需求对齐（brainstorming 出 ≥2 套方案并给推荐 → grill-me 逐条钉细节与验收标准 → 结论落盘 docs/design/0001-requirements/requirements.md），再问答式确认「项目名 / 技术栈 / 一句话定位」，在 ~/projects/<项目名>/（或指定 base）生成目录结构、AGENTS.md（融合版 ≤150 行，规范 8 节骨架 + 15 条带 Why 的研发红线，含 worktree 开发、写操作双检、开发完成先审查、合并前抢锁排队、密钥不进仓、自动提交合并推送、时间门控、架构级流程）、docs/ 规范五类主题（architecture/design/ui/lessons/constraints，lessons 采用渐进式披露：轻量根 README+主题子文档+季度归档）、scripts/regression.sh 骨架、轻量任务卡约定（docs/tasks/ 每任务一张 Markdown，文件名=分支名）与 scripts/status.sh 只读接续视图、CLAUDE.md 软链、.env.example、.gitignore，并自动 git init -b main + 首次提交、自动在 GitHub 创建同名私有远程仓库并推送（依赖 gh CLI 已登录）。不维护任务编号/共享账本/进度门禁，多分支并行不产生账本合并冲突。触发词：创建新项目、新建项目、初始化项目、项目骨架、启动新项目、create new project、start a new project、init project。不用于：已有项目内的功能开发（用 brainstorming / SDD 流程）、更新已有技能（直接改对应技能目录）、为已有项目补文档（直接编辑该项目）。
allowed-tools:
  - Bash
  - Read
  - Write
---

# Skill: new-project-starter

一键把「新项目」从空目录变成「带 AGENTS.md 全量红线 + 规范五类文档体系的合规工程骨架」，让后续每次开发自动遵守流程，无需手工复制规则。基线对齐《新项目初始化通用规范》v1.0（红线带 Why、密钥不进仓、自动提交合并推送、不为凑结构建空目录）。

v2.2.0 起加一道立项门禁：**先对齐需求，再落骨架**。骨架一生成就绑定全套红线与五类文档体系，方向错了整套要重建；所以标准项目必须先用 brainstorming 出多套方案、用 grill-me 钉死边界与验收，再进生成脚本。v2.3.0 开源版：默认项目根改为 `~/projects`，合并脚本改为通用技能引用；v2.3.1 起把依赖检查前置为 BLOCKING 门禁——加载技能后先跑 `scripts/install_deps.sh --check`，通过才进入需求对齐；v2.3.2 起可选技能缺失会给出默认可信源与安装命令；v2.3.3 起默认可信源改为 GitHub 原始项目（固定 tag）；v2.3.4 起清理内部平台引用，开源仓只依赖公开 GitHub 原始项目与随仓库副本。

## 前置依赖（⛔ 加载技能后第一步）

**BLOCKING**：在 `python3 scripts/generate_project.py`、`ls ~/projects/<项目名>` 等任何业务命令之前，先在技能目录执行依赖检查。退出码 `0` 才继续；`1` → 执行安装并复核；`2` → 完成脚本打印的人工步骤后重跑。**依赖检查未通过前，禁止生成项目、禁止创建项目目录、禁止声称技能可用。**

```bash
bash scripts/install_deps.sh --check   # 0=就绪；1=必需依赖缺失；2=还差人工步骤
bash scripts/install_deps.sh           # 自动安装能装的依赖（不代登录、不装系统 Python）
```

| 依赖 | 必需性 | 缺失时行为 |
|---|---|---|
| Python 3.11+ | 必需 | 生成器无法运行；按脚本提示安装后重跑 |
| git | 必需（默认流程） | 无法 init / 首次提交；可 `--no-git`，但交付时必须说明 |
| gh CLI + 登录 | 可选 | 跳过 GitHub 建仓并打印手工命令；需要自动建仓时执行 `gh auth login` |
| `brainstorming` 技能 | 可选（标准立项路径） | 按 Step 0 的降级方式手工问完，不跳过 |
| `grill-me` 技能（依赖 `grilling`） | 可选（标准立项路径） | 同上，手工逐条拷问 |
| `grilling` 技能 | 可选（`grill-me` 依赖） | 安装 `grill-me` 时脚本会一并安装 |
| `git-merge-worktree` 技能 | 可选（生成项目的合并门禁） | 生成不阻塞；但生成的 AGENTS.md 默认引用它，缺失时需安装，或把合并入口改成项目自己的合并脚本 |

`install_deps.sh --check` 会同时探测常见 Agent 技能目录里的上述可选技能，缺失只提示、不阻断。运行端不限定：豆包 / Claude Code / Codex 等均可；豆包侧有 `interaction_ask` 弹选项，其他运行端直接在对话里提问。

### 可选技能缺失时怎么补（⛔ 不要静默跳过）

| 技能 | 默认可信源（GitHub 原始项目） | 固定版本 | 安装命令 |
|---|---|---|---|
| `brainstorming` | https://github.com/obra/superpowers/tree/v7.1.0/skills/brainstorming | v7.1.0 | `bash scripts/install_deps.sh --install-skill brainstorming` |
| `grill-me` | https://github.com/mattpocock/skills/tree/v1.3.2/skills/productivity/grill-me | v1.3.2 | `bash scripts/install_deps.sh --install-skill grill-me`（自动带 `grilling`） |
| `grilling` | https://github.com/mattpocock/skills/tree/v1.3.2/skills/productivity/grilling | v1.3.2 | `bash scripts/install_deps.sh --install-skill grilling` |
| `git-merge-worktree` | https://github.com/mysoloai/new-project-starter/tree/main/vendor/git-merge-worktree | 随本仓库 | `bash scripts/install_deps.sh --install-skill git-merge-worktree` |

向用户列出缺失项与默认可信源，**得到确认后再执行安装命令**；安装到其他 Agent 目录加 `--skills-dir <dir>`，覆盖已有版本加 `--force`（会先备份）。**只允许从上述默认可信源安装，不要从陌生链接下载技能。** 安装完重跑 `bash scripts/install_deps.sh --check`。默认可信源是 GitHub 原始项目（固定 tag，便于复现），不使用任何公司内部平台；GitHub 不可达时，让用户提供可信来源或跳过该可选技能并按 Step 0 的降级方式手工提问，不要改从陌生链接安装。

## 触发场景

- 「创建新项目」「新建项目」「初始化项目骨架」「我要开一个新项目」
- 用户给出项目名 / 技术栈 / 定位中的任意部分，需要补齐并落地骨架
- 用户只有模糊想法（「我想做个 X」「帮我搞个能 Y 的工具」），定位说不准 → 先走 Step 0 对齐，再初始化
- 项目根目录约定：默认 `~/projects/<项目名>`（可用 `--base` 指定其他根）

## 不触发场景

- 已有项目内的功能开发、重构、加模块 → 走项目内研发流程（brainstorm → spec → SDD），不重建骨架；本技能的 brainstorm/grill-me 只用于**首次立项**对齐，不接功能级设计
- 更新/创建其他技能 → 用 `create-skill` / 直接改对应技能目录
- 为已有项目补文档 → 直接编辑该项目 docs/，不动 AGENTS.md 骨架

## 执行步骤

> ⛔ 进入 Step 0 之前，先完成上文「前置依赖」的 BLOCKING 检查；未通过不得开始需求对齐或生成。

### Step 0：需求对齐（先对齐，再落骨架）

**前置**：依赖检查已通过（见上文），未通过不得开始本节问答。

骨架一生成就带全套红线与五类文档，返工等于重建，所以先对齐方向。分两条路：

**轻量路径**（纯脚本、一次性小工具、或用户已把「做什么 / 给谁用 / 验收」说清）：跳过本节，直接 Step 1，并在汇报里注明「未做立项对齐」。

**标准路径**（有持续使用场景的项目，默认走这条）：

1. **出方案（brainstorming）**：调 `brainstorming` 技能，至少 2 套方案（产品形态与技术路线各给备选），每套写清「解决谁的什么问题 / 核心闭环 / 明确不做 / 代价」，并给出一条推荐与理由。禁止只给一套就问「行不行」。
2. **钉细节（grill-me）**：选定方案后调 `grill-me` 技能逐条拷问：首个可用版本的最小闭环、边界与不做清单、验收标准、数据与外部依赖、失败与回滚。结论收成 3-6 条硬约束；问不清的项必须继续问，不许自行补默认。
3. **定三要素**：项目名 / 技术栈 / 一句话定位由对齐结论直接产出，作为 Step 1 的输入，不再重复询问。
4. **落盘**：Step 3 生成骨架后立即按 `templates/requirements.md` 写 `docs/design/0001-requirements/requirements.md`，把方案、硬约束、验收标准存进仓库，AGENTS.md 顶部定位句用同一个定位。

**门禁**：方案未选定、验收标准为空 → 不许进 Step 1。用户明确说「先搭个空壳」时放行，但交付时必须写明「需求未对齐，后续返工风险」。

降级：`brainstorming` / `grill-me` 技能不可用时，手工按同样顺序问完（≥2 方案 → 边界/验收/依赖/回滚），问全才放行；不许因为「听起来很简单」跳过。

### Step 1：确认三要素（问答式，一次问完）

Step 0 已对齐的直接取结论，不再重复问；缺哪个就补齐（豆包侧用 `interaction_ask` 弹选项，Claude Code / Codex 直接在对话里问；一次最多问 3 个，按序）：

1. **项目名** — 建议英文小写连字符（如 `my-project`）；中文项目名会被脚本拒绝
2. **技术栈** — 五选一：`python`（Python 后端）/ `node`（Node.js/TS）/ `web`（纯前端静态站）/ `script`（纯脚本工具）/ `generic`（通用，后续补充）
3. **一句话定位** — 写入 AGENTS.md 顶部，如「本地运行的 A 股市场洞察看板」

### Step 2：冲突检查

```bash
ls -d ~/projects/<项目名> 2>/dev/null
```

存在即停下，向用户说明「目标目录已存在，拒绝覆盖」，请换项目名或改 --base（如 `~/projects/tools/`），确认后再继续。

### Step 3：运行生成脚本

```bash
python3 scripts/generate_project.py \
  --name <项目名> \
  --stack <python|node|web|script|generic> \
  --description "<一句话定位>"
```

- 默认根 `~/projects`；需要换根加 `--base <绝对路径>`
- 不想自动 git init 加 `--no-git`
- 用户明确要求本地项目时才加 `--no-github`；隔离测试可用。不能因“还只是骨架”自行跳过默认建仓。
- 默认行为：`git init -b main` + 首次提交 + `gh repo create <项目名> --private --source . --push`（同名私有仓 + 关联 origin + 推送）
- 脚本幂等安全：目标目录已存在即报错退出，绝不覆盖已有项目
- 生成成功后立即按 `templates/requirements.md` 写 `docs/design/0001-requirements/requirements.md`（Step 0 结论；轻量路径可只填定位与「不做」两节），并核对 AGENTS.md 顶部定位句与之一致

### Step 4：验证产物（交付前必做）

生成器只产出工程骨架，**不预置任务账本、编号或进度校验**。交付前逐项核验，缺什么补什么，不假报。

```bash
ls <项目根>/<项目名>
ls <项目根>/<项目名>/docs/tasks/README.md      # 任务卡约定（每任务一张，文件名=分支名）
bash <项目根>/<项目名>/scripts/status.sh       # 接续视图可运行（分支/未提交/最近提交/任务卡）
wc -l <项目根>/<项目名>/AGENTS.md              # 确认 ≤150 行
ls <项目根>/<项目名>/CLAUDE.md                  # 软链存在
cd <项目根>/<项目名> && git check-ignore -q .worktrees/ && echo "worktrees 已忽略"   # worktree 目录必须被忽略
ls <项目根>/<项目名>/docs/lessons/              # README（渐进式披露根）+ git-worktree.md 示例子文档
ls <项目根>/<项目名>/docs/design/0001-requirements/requirements.md   # 需求基线已落盘，无残留 TODO
bash <项目根>/<项目名>/scripts/regression.sh    # 骨架期必须真实跑通（内置 smoke test + venv 保护）
cd <项目根>/<项目名> && git log --oneline -1 && git branch --show-current   # 首次提交存在、主干为 main
cd <项目根>/<项目名> && git remote -v           # origin 指向 GitHub 同名私有仓
```

初始化验证后如实报告：本地成功、远端未完成要分开说，不假报同步。告诉用户第一个功能开工时按 `docs/tasks/README.md` 建第一张任务卡（文件名=分支名），并用 `bash scripts/status.sh` 看接续状态。

Read 一遍生成的 AGENTS.md，确认红线带 Why 且齐全（worktree 铁律 / 写操作双检 / 开发完成先审查 / 合并门禁含抢锁排队 / 删除二次确认 / 密钥保护 / 时间门控 / 架构级流程 / 提交前验证 / 自动提交合并推送 / 文档同步收尾 / 新功能独立成文件）。

### Step 5：汇报

告诉用户：项目路径、生成的目录结构、技术栈模板、AGENTS.md 行数、GitHub 仓库地址、需求基线路径（`docs/design/0001-requirements/requirements.md`，或注明「本次走轻量路径未做立项对齐」），以及「下一步建议」（python 栈已自动初始化 venv，`bash scripts/regression.sh` 可直接跑通；第一个功能开工时在 `docs/tasks/<分支名>.md` 建任务卡，`bash scripts/status.sh` 看接续状态；建第一个开发分支用 `git worktree add .worktrees/<wt> -b feat/... main`，worktree 内先 `ln -sfn ../../venv venv` 软链 venv；node 栈补齐 package.json 后安装依赖并扩展业务回归；补 `.env` 等）。后续开发完成先审查「分支起点..HEAD」的真实 diff（Critical 修完并复核，Important 修完才能合并，Minor 只记录），再走 `merge_worktree.sh`（AGENTS.md 已配 `--main-branch main`）。脚本先抢 `.git/skill-sync.lock` 并排队，拿到锁再回归、`--no-ff` 合并并推送 origin。

## 异常处理

- **目录已存在**：拒绝覆盖，请用户换名或换 --base，不强行写入
- **项目名含中文/空格/路径符**：报错退出，提示英文小写连字符
- **git 不可用**：脚本自动跳过 git 步骤（CLAUDE.md 软链仍生成）并提示，交付时说明需手工处理
- **gh 不可用/未登录**：自动跳过 GitHub 步骤并打印手工命令（`gh auth login` → `cd <项目> && gh repo create <name> --private --source . --push --remote origin`），本地骨架不受影响
- **gh repo create 失败**：保留本地仓库，打印手工命令；常见原因：仓库已存在（换名）、网络/权限
- **--base 目录不存在**：报错退出，先创建根目录或换路径
- **技术栈不在五类内**：改用 `generic` 或向用户确认
- **需求未对齐就催着建骨架**：先说明返工风险；用户坚持则放行，交付汇报里明确标注「需求未对齐」，并在 requirements.md 保留 TODO 项

## 任务卡与接续设计

- **分支名即任务 ID**：`docs/tasks/<分支名>.md`（如 `feat/UX-011` → `UX-011.md`），自由格式四段：目标 / 下一步 / 验证 / 证据。新分支建卡、完成时更新，历史卡保留供回溯。
- **接续视图只读**：`scripts/status.sh` 打印当前分支、未提交改动、最近提交、任务卡列表；不写文件、不进合并门禁。
- **不要重新引入编号 / 共享账本 / 进度门禁**（v2.0.0 移除的原因）：编号在多个 worktree 间会重号（各自独立算下一个号），共享账本进 git 后每个分支都改同一批文件必然冲突，把 progress check 放进 regression 会让记账问题阻塞代码合并。
- 通用模板验证：`python3 -m unittest discover -s new-project-starter/tests -v`，覆盖五种技术栈真实生成、并发占用、无 git 场景与 status/regression 可运行；临时测试不用 GitHub。

## Gotchas

- **AGENTS.md 是融合版基线**：规范 8 节骨架（定位/红线/架构速记/开发自测/构建约束/日常操作/已知陷阱/文档索引）+ 15 条带 Why 红线，≤150 行；不含某个具体项目的特有规则。审查裁决和抢锁排队对齐合并脚本的约定，锁是 `merge_worktree.sh` 的 `.git/skill-sync.lock`。技术栈特定规则由后续开发按需补充到 `docs/constraints/`，不要再往 AGENTS.md 塞。
- **Step 0 只产出文档结论，不写代码、不建仓库**：brainstorm/grill-me 阶段全部在对话与 `docs/design/0001-requirements/requirements.md` 里完成，落地骨架仍只走 Step 3 的生成脚本。Why: 对齐期随手建目录会绕过生成器的幂等与忽略规则，留下半成品目录。
- **需求基线必须落盘，不能只留在对话里**：换会话/换人后看不到聊天记录，`docs/design/0001-requirements/requirements.md` 是唯一可回溯的立项依据；方案、硬约束、验收标准缺一即视为未对齐，不许进 Step 1。
- **docs/ 用规范五类**：architecture/design/ui/lessons/constraints，取代按 product/api/data 拆分的老式体系；`docs/lessons/` 承接复盘沉淀，采用**渐进式披露**结构（借鉴已知的渐进式披露经验）：根 README 轻量（核心铁律+主题索引+归档索引+防膨胀红线 ≤300 行/50KB）；条目按主题聚合到 `docs/lessons/<topic>.md` 子文档（≤1000 行/150KB）；季度归档 `docs/lessons-archive-YYYY-Qn.md`；条目模板=坑/解法/位置+证据分级 A/B/C+owner/DDL/验证方式。骨架预生成 `git-worktree.md` 示例子文档（格式范例），其余主题按项目实际新增。
- **只建必要目录**：不生成 backend/routers、frontend/static/js 等空目录（git 不跟踪、无实际作用）；业务子目录等写代码时自然创建。
- **worktree 目录名统一 `.worktrees/`（复数）**：AGENTS.md 红线、.gitignore 均已按此生成。生成后脚本用 `git check-ignore -q .worktrees/` 自检（**目录后缀 `/` 不能省**：未创建的目录只有带斜杠才会匹配「仅目录」模式，否则恒返回 1 假阳性），失败会打印警告。
- **不要再引入进度账本**：任务编号/claim/共享 meta.json/STATUS 视图在 worktree 并行下会重号、冲突、卡合并门禁；接续只用 `docs/tasks/` 自由格式卡 + `scripts/status.sh`。
- **红线里的「合并走脚本」指向 git-merge-worktree 技能**（`git-merge-worktree` 技能的 `scripts/merge_worktree.sh`，主干是 main 时加 `--main-branch main`）。顺序固定：审查通过 → 脚本抢 `.git/skill-sync.lock`（被占用就排队，默认最多 60 秒）→ 拿到锁再跑 `scripts/regression.sh` → 通过才 `--no-ff` 合并并推送。新项目已生成回归骨架，可直接用（不再需要 --skip-regression，除非未补全回归内容）。持有进程还活着时不要 `MERGE_WORKTREE_UNLOCK=1`。
- **骨架 tests/ 已内置最小 smoke test（python 栈）**：回归门禁从第一天就真实，纯文档合并（spec/计划）也无需 `--skip-regression`；开发期勿删 `tests/test_smoke.py`（缺它 + 空 tests/ 会让 unittest 退出码 5 卡住所有合并）。
- **python 栈 venv 已随骨架自动初始化**：worktree 开发时在 `.worktrees/<wt>/` 内执行 `ln -sfn ../../venv venv` 软链主仓 venv（相对主仓**两级**；误写成 `../../../venv` 会成悬空链，用 `venv/bin/python --version` 验证）；AGENTS.md 已内置该约定。
- **data/ 目录只放 .gitkeep 占位**：它是用户真实数据保护目录，生成时不含任何业务数据，首次提交干净。
- **首次提交由脚本自动完成**（chore: init ...）：这是规范允许的初始化动作；后续代码：开发完成先审查，Critical 与 Important 修完且测试通过后**自动提交**、自动走合并脚本（含抢锁排队）合并主干、**自动推送 origin**（初始化首次提交除外）。不再询问要不要合并。
- **GitHub 远程由 `gh repo create --source . --push` 自动配置**：私有仓库 + origin + 首次推送一步完成；后续 `merge_worktree.sh` 合并会自动 push 到 origin，无需手工配置。注意 gh 建仓会把仓库建在 **gh 当前登录账号**下。
- **主干统一 `main`**：git init 用 `-b main`，AGENTS.md 红线与合并命令均按 main 生成；`merge_worktree.sh` 需显式 `--main-branch main`。
- **技能本体的版本管理**：改本技能后 bump SKILL.md frontmatter 的 version 并打 tag，禁止直接改 main。
- **安装与更新**：把本目录整体复制或软链到所用 Agent 的技能目录（如 `~/.claude/skills/new-project-starter`）；升级时替换目录即可，不要在多处并行改副本。
