"""Offline regression tests for routing and empty-poll decisions."""
import json
import runpy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

BIN = Path(__file__).resolve().parents[1] / "payload/fleet/bin"
choose = runpy.run_path(str(BIN / "fleet-model"))["choose"]
poll = runpy.run_path(str(BIN / "fleet-poll.py"))
install = runpy.run_path(str(Path(__file__).with_name("install-codex.py")))["install"]

class RoutingTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.state = self.root / "state.json"
        self.state.write_text(json.dumps({"tickets": {"DEMO-1": {"approved_claude_opus_coding": "yes"}}}))

    def test_scoped_approval(self):
        self.assertEqual(choose("claude","coding","strong","DEMO-1",self.state), "opus")
        for runtime,stage,key in [("claude","review","DEMO-1"),("codex","coding","DEMO-1"),("claude","coding","DEMO-2")]:
            with self.assertRaises(PermissionError):
                choose(runtime,stage,"strong",key,self.state)

    def test_defaults(self):
        for runtime,light,routine in [("claude","haiku","sonnet"),("codex","gpt-6-luna","gpt-6.2-sol")]:
            for stage in ("dry","listen","inbox","scout"):
                self.assertEqual(choose(runtime,stage,"default","",self.state), light)
            for stage in ("coding","review","orchestrate"):
                self.assertEqual(choose(runtime,stage,"default","",self.state), routine)

    def test_old_thread_reply(self):
        self.state.write_text(json.dumps({"tickets": {"_listen":{"last_ts":"200"}, "_msg_15":{}}}))
        f=poll["listener_empty"]
        for reply,empty in [("201",False),("15",True)]:
            slack=Mock(side_effect=[{"user_id":"U1"},{"messages":[]},{"messages":[{"ts":reply}]}])
            with patch.dict(f.__globals__, slack=slack), patch.dict("os.environ",SLACK_USER_ID="U1",SLACK_SELF_DM_CHANNEL="D1"):
                self.assertEqual(f(self.root),empty)
                self.assertEqual(slack.call_args.args[0],"conversations.replies")

    def test_pending_digest(self):
        (self.root/"inbox-state.json").write_text('{"pending":["held"]}')
        self.assertFalse(poll["inbox_empty"](self.root))

    def test_generated_roles(self):
        import shutil,tomllib
        shutil.copytree(BIN.parents[1]/"agents",self.root/".claude/agents")
        install(self.root,False)
        for role,model in [("engineer","gpt-6.2-sol"),("reviewer","gpt-6.2-sol"),("scout","gpt-6-luna"),("inbox","gpt-6-luna"),("engineer-strong","gpt-6.2-astra"),("reviewer-strong","gpt-6.2-astra")]:
            data=tomllib.loads((self.root/".codex/agents"/f"fleet-{role}.toml").read_text())
            self.assertEqual(data["model"],model)
            self.assertTrue(data["developer_instructions"])

if __name__ == "__main__":
    unittest.main()
