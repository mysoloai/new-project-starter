"""Exercise actual generated outputs; no GitHub access in fixture runs."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SKILL = Path(__file__).resolve().parents[1]
GENERATOR = SKILL / 'scripts/generate_project.py'


class ScaffoldTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)

    def command(self, name, stack='generic'):
        return [sys.executable, str(GENERATOR), '--name', name, '--stack', stack,
                '--description', 'A real project goal', '--base', str(self.base), '--no-git', '--no-github']

    def run_cmd(self, args, cwd=None):
        return subprocess.run(args, cwd=cwd, text=True, capture_output=True)

    def test_all_stacks_generate_valid_skeleton(self):
        for stack in ('python', 'node', 'web', 'script', 'generic'):
            with self.subTest(stack=stack):
                out=self.run_cmd(self.command(stack,stack))
                self.assertEqual(out.returncode,0,out.stdout+out.stderr)
                root=self.base/stack
                # 轻量任务卡：不生成编号账本，也没有进度校验脚本
                self.assertFalse((root/'project').exists())
                self.assertFalse((root/'scripts/progress.py').exists())
                self.assertTrue((root/'docs/tasks/README.md').is_file())
                self.assertTrue((root/'scripts/status.sh').is_file())
                self.assertLessEqual(len((root/'AGENTS.md').read_text().splitlines()),150)
                self.assertEqual(os.readlink(root/'CLAUDE.md'),'AGENTS.md')
                agents=(root/'AGENTS.md').read_text()
                self.assertIn('scripts/status.sh',agents)
                self.assertIn('docs/tasks/',agents)
                self.assertIn('开发完成先审查',agents)
                self.assertIn('skill-sync.lock',agents)
                self.assertIn('排队',agents)
                self.assertNotIn('先把分支 rebase',agents)
                self.assertNotIn('progress.py',(root/'scripts/regression.sh').read_text())
                # status.sh 只读接续视图，无 git 时也要能正常出结果
                out=self.run_cmd(['bash','scripts/status.sh'],root)
                self.assertEqual(out.returncode,0,out.stdout+out.stderr)
                # Git is local only; smoke the exact generated regression for every stack.
                self.assertEqual(self.run_cmd(['git','init','-b','main'],root).returncode,0)
                # .worktrees/ 必须被忽略，否则 worktree 内容会污染 git status
                self.assertEqual(self.run_cmd(['git','check-ignore','-q','.worktrees/'],root).returncode,0)
                out=self.run_cmd(['bash','scripts/regression.sh'],root)
                self.assertEqual(out.returncode,0,out.stdout+out.stderr)

    def test_existing_directory_is_preserved(self):
        root=self.base/'keep';root.mkdir();(root/'precious').write_text('keep')
        out=self.run_cmd(self.command('keep'))
        self.assertNotEqual(out.returncode,0)
        self.assertEqual(list(p.name for p in root.iterdir()),['precious'])

    def test_broken_target_symlink_is_rejected(self):
        root=self.base/'linked';root.symlink_to(self.base/'absent')
        out=self.run_cmd(self.command('linked'))
        self.assertNotEqual(out.returncode,0)
        self.assertTrue(root.is_symlink())
        self.assertFalse((self.base/'absent').exists())

    def test_concurrent_initialization_has_one_winner(self):
        children=[subprocess.Popen(self.command('contended'),stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True) for _ in range(4)]
        outputs=[child.communicate(timeout=60) for child in children]
        self.assertEqual(sum(child.returncode==0 for child in children),1,outputs)
        root=self.base/'contended'
        self.assertFalse((root/'project').exists())
        out=self.run_cmd(['bash','scripts/status.sh'],root)
        self.assertEqual(out.returncode,0,out.stdout+out.stderr)

    def test_generation_without_git_and_local_only_regression(self):
        env=dict(os.environ, PATH=str(self.base / 'no-programs'))
        out=subprocess.run(self.command('nogit'),env=env,text=True,capture_output=True)
        self.assertEqual(out.returncode,0,out.stdout+out.stderr)
        root=self.base/'nogit'
        self.assertFalse((root/'.git').exists())
        out=self.run_cmd(['bash','scripts/regression.sh'],root)
        self.assertEqual(out.returncode,0,out.stdout+out.stderr)
        self.assertIn('未初始化 Git',out.stdout)

    def test_default_remote_creation_requires_successful_local_commit(self):
        # Function call verifies the default path without contacting GitHub.
        sys.path.insert(0,str(SKILL/'scripts'))
        import generate_project as generator
        from unittest.mock import patch
        with patch.object(generator,'run_git',return_value=True), patch.object(generator,'setup_github') as remote:
            generator.generate('success','generic','goal',self.base,True,True)
            remote.assert_called_once_with(self.base/'success','success')
        with patch.object(generator,'run_git',return_value=False), patch.object(generator,'setup_github') as remote:
            generator.generate('failure','generic','goal',self.base,True,True)
            remote.assert_not_called()

    def test_skill_documents_requirement_alignment(self):
        # v2.2.0 立项门禁：SKILL 必须有 Step 0，且需求基线模板字段齐全
        skill=(SKILL/'SKILL.md').read_text()
        self.assertIn('Step 0：需求对齐',skill)
        self.assertIn('brainstorming',skill)
        self.assertIn('grill-me',skill)
        self.assertIn('docs/design/0001-requirements/requirements.md',skill)
        # 加载技能后的依赖门禁：必须先跑 install_deps.sh --check，再进 Step 0
        self.assertIn('前置依赖（⛔ 加载技能后第一步）',skill)
        self.assertIn('bash scripts/install_deps.sh --check',skill)
        self.assertIn('依赖检查未通过前，禁止生成项目',skill)
        self.assertIn('git-merge-worktree',skill)
        self.assertLess(skill.index('install_deps.sh --check'),skill.index('### Step 0：需求对齐'))
        self.assertTrue((SKILL/'scripts/install_deps.sh').is_file())
        self.assertTrue(os.access(SKILL/'scripts/install_deps.sh',os.X_OK))
        # 可选技能缺失时给默认可信源与安装命令；git-merge-worktree 随仓库分发
        self.assertIn('--install-skill',skill)
        self.assertIn('github.com/obra/superpowers',skill)
        self.assertIn('github.com/mattpocock/skills',skill)
        self.assertIn('vendor/git-merge-worktree',skill)
        self.assertTrue((SKILL/'vendor/git-merge-worktree/scripts/merge_worktree.sh').is_file())
        help_out=subprocess.run(['bash',str(SKILL/'scripts/install_deps.sh'),'--help'],
                                text=True,capture_output=True)
        self.assertEqual(help_out.returncode,0,help_out.stdout+help_out.stderr)
        self.assertIn('--install-skill',help_out.stdout)
        tpl=(SKILL/'templates/requirements.md').read_text()
        for field in ('一句话定位','最小闭环','明确不做','硬约束','验收标准','失败与回滚'):
            self.assertIn(field,tpl)

    def test_skill_is_portable_across_agents(self):
        # 运行端可移植：frontmatter 不得声明特定运行端专有工具
        front=(SKILL/'SKILL.md').read_text().split('---')[1]
        self.assertNotIn('interaction_ask',front)
        self.assertIn('Claude Code',(SKILL/'SKILL.md').read_text())


if __name__=='__main__':
    unittest.main()
