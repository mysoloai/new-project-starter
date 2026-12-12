# git-merge-worktree（随附副本）

本目录是随 `new-project-starter` 一起分发的 `git-merge-worktree` 技能通用副本（v1.0.3），已去除本机绝对路径与作者私有仓库引用。

用途：生成项目的 `AGENTS.md` 默认把合并门禁指向该技能。缺失它不会阻塞项目生成，但生成项目的默认合并流程无法直接执行。

安装到 Agent 技能目录：

```bash
bash scripts/install_deps.sh --install-skill git-merge-worktree
# 指定目标目录
bash scripts/install_deps.sh --install-skill git-merge-worktree --skills-dir ~/.claude/skills
```

许可：MIT，与 `new-project-starter` 相同。
