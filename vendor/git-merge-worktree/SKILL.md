---
name: git-merge-worktree
description: "把独立 worktree 的 feat 分支安全合并回主干(默认 master，主干是 main 时需传 --main-branch main)：获取仓库锁 → 跑回归(项目根 scripts/regression.sh) → 通过才 merge --no-ff + push → 释放锁 → 自动删除 worktree 与本地分支（默认，`--keep-branch` 保留）；任何一步失败都保留现场、支持幂等重跑。触发词：「合并到master」「合并回主干」「合并 worktree」「收尾合并」「开发完成合并」「merge worktree」。不用于：批量切分支拉代码(git-reset-master)；「同步代码」(把 origin/master 合进当前 feature 分支，直接 git fetch && git merge origin/master)；主工作区内的普通合并(手工 git merge)。"
version: 1.0.3
allowed-tools: ["Bash(git:*)", "Bash(bash:*)"]
---

# git-merge-worktree

独立 worktree 开发完成后的**收尾合并**入口：一条命令完成「锁 → 回归 → 合并 → 推送 → 释放锁 → 删 worktree」。任何一步失败都**不合并、保留 worktree**（绝不破坏现场）。

## 前置依赖

- `git`（需 worktree 子命令与 `--absolute-git-dir`，git ≥ 2.13）
- **项目根存在回归脚本 `scripts/regression.sh`**（约定；bash 编写，退出码非 0 视为失败）。不存在则脚本**拒绝合并**，需先补回归脚本或显式 `--skip-regression`。

```bash
git --version
```

**通用约定**：
- 没有统一回归测试的技能仓库，合并时显式 `--skip-regression`；
- 主干分支不是 master 时，显式传 `--main-branch <name>`（脚本默认 master）；
- 锁名 `.git/skill-sync.lock`，与同仓库其他写操作共用。

## 触发场景

- 「合并到 master」「合并回主干」「合并 worktree」「收尾合并」「开发完成，合并吧」「merge worktree」
- 标准开发流程条款（见项目 AGENTS.md）：所有需求走独立 worktree 开发，完成后走合并脚本

## 不触发场景

- 批量把多个仓库切回 master 并 pull → `git-reset-master`
- 「同步代码」（把 origin/master 合并进**当前 feature 分支**）→ 直接 `git fetch && git merge origin/master`，不用本脚本
- 主工作区内的普通分支合并 → 手工 `git merge`

## 执行步骤

**推荐显式传 `--worktree`**（脚本成功后会把该目录删掉——若你的 shell 正 cd 在里面，之后命令会因 cwd 失效报错）：

```bash
bash <skill-dir>/scripts/merge_worktree.sh --worktree <worktree路径>
# 或在子 shell 里执行: ( cd <worktree路径> && bash <skill-dir>/scripts/merge_worktree.sh )
```

执行完毕后：把脚本输出（各阶段结果）原样汇报给用户；失败时重点转述 **失败阶段 + 处置建议 + worktree/锁的当前状态**（失败一律保留现场、支持幂等重跑）。

## 脚本行为

固定顺序（对应标准开发流程条款 2）：

1. **前置校验**（只读）：在独立 worktree、非 detached、非主干分支；worktree 有**未提交改动** → 拒绝；有**未跟踪文件** → 告警（合并不受影响，但删除 worktree 时会被拒）；主工作区脏 → 警告（依赖 git 自身冲突保护）
2. **获取仓库锁** `<主仓库>/.git/skill-sync.lock`（**与 skill-sync-to-tapir 共用同一把仓库工作区锁**）：并发合并排队（默认等 60s），陈旧锁自愈（同主机以持有进程存活为准，活进程绝不夺取），trap 兜底释放
3. **跑回归** `scripts/regression.sh` 并钉住被验证的提交：不通过、或分支中途出现新提交 → 不合并、保留 worktree、重跑
4. **合并**：要求主工作区**已在** `master`（绝不替用户切分支；有未完成合并也拒绝）→ `fetch` + 快进基线 → `merge --no-ff <feat>` → 推送；冲突自动 abort 回滚；推送失败/中断后**重跑即幂等补推**
5. **释放锁**
6. **删除 worktree 与本地分支**：守卫 = 分支已并入主干 + 无未提交/未跟踪文件（`--force-remove` 可覆盖）；ignored 文件列清单后随删（如有价值先拷走，或 `--no-remove` 整体保留）；本地 feat 分支**默认一并删除**（`--keep-branch` 保留；worktree 仍在检出时 git 拒绝删除、脚本如实降级报告）

## 参数

| 参数 | 说明 |
|---|---|
| `--worktree <path>` | 目标 worktree 路径（默认：当前目录；**建议显式传**——成功后该目录会被删除） |
| `--main-branch <name>` | 主干分支（默认 `master`） |
| `--regression <path>` | 回归脚本路径（默认 `<worktree>/scripts/regression.sh`） |
| `--skip-regression` | 显式跳过回归（危险，会打印警告） |
| `--no-push` | 不推送远端（fetch/基线同步仍执行；无 origin 时自动跳过推送） |
| `--no-remove` | 不删 worktree |
| `--force-remove` | 允许带未提交/未跟踪文件强删 worktree |
| `--keep-branch` | 合并后**保留**本地分支（**默认删除**；worktree 仍检出时 git 会拒绝删除，脚本如实降级报告；`--delete-branch` 为兼容别名） |
| `--lock-wait <sec>` | 锁等待秒数（默认 60；0=立即失败） |
| `--dry-run` | 只做只读校验并打印计划，不做写操作 |

## 异常处理

| 现象 | 处置 |
|---|---|
| 回归失败 / 回归期间有新提交 | 未合并；worktree 保留，修复后重跑 |
| 合并冲突 | 已自动 abort 回合并前状态；worktree 保留，手工解决后重跑 |
| push 失败/中断 | 本地已合并、现场保留；修好远端问题后**重跑即幂等补推**并继续清理 |
| 锁等待超时 | 等对方结束；确认是崩溃残留才 `MERGE_WORKTREE_UNLOCK=1`（或 `SKILL_SYNC_UNLOCK=1`）重跑强制清理；持有进程仍存活时脚本会先警告 |
| 缺回归脚本 | 拒绝合并；先补 `scripts/regression.sh`，或显式 `--skip-regression` |
| 删除被拒（有未提交/未跟踪文件） | 处理后重跑；确认可丢弃用 `--force-remove` |
| 主工作区不在主干 / 有未完成合并 | 拒绝；先切回主干、处理完合并现场再重跑 |

## Gotchas

- **未跟踪文件：合并可过、删除必拒**——worktree 删除会丢未跟踪文件，脚本宁拒勿删（先处理，或 `--force-remove`）
- **锁在 `.git/skill-sync.lock`（共享名）**：与 skill-sync-to-tapir 共用同一把仓库锁，避免"各跑各的"；放工作区会被 `git stash -u` 连锅端走
- **ignored 文件会随 worktree 一并删除**：构建产物/缓存先拷走（脚本列清单提示；要整体保留用 `--no-remove`）
- **无 origin 的仓库**（如容器仓）：自动退化为仅本地合并
- **绝不替用户切分支**：主工作区不在主干 → 直接拒绝（多会话共享工作区，2026-09-18 事故教训）
- **回归脚本取被测分支自己那份拷贝**：门禁防"无意回归"，不防分支自证（行内透明）

## 测试

```bash
bash <skill-dir>/tests/run_tests.sh
```

沙箱端到端 11 组用例（happy path / 回归失败 / 缺回归 / 脏 worktree / 无 origin / **双 worktree 并发争锁序列化（临界区不交叠断言）** / push 失败恢复 / MERGE_HEAD 拒止 / 未跟踪守卫 / 锁陈旧判定）+ `--dry-run`、`--no-remove`、默认删分支/`--keep-branch` 开关覆盖。
