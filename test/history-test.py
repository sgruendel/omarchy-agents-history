#!/usr/bin/python3
"""Checks bin/history against output recorded from claude-history 0.1.83."""

import importlib.machinery
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

home = tempfile.TemporaryDirectory()
os.environ["HOME"] = home.name
for name in ("CLAUDE_CONFIG_DIR", "CODEX_HOME"):
  os.environ.pop(name, None)

path = str(Path(__file__).parent.parent / "bin/history")
loader = importlib.machinery.SourceFileLoader("history", path)
history = importlib.util.module_from_spec(importlib.util.spec_from_loader("history", loader))
loader.exec_module(history)

ID = "080ecde9-904b-52fc-ad24-786ddfd0cacb"
SEARCH = f"""protocol agent-search mode=lexical cut=none chars=none policy=per-hit groups=1 hits=1
query text=websocket hits=1
groups count=1
conversation rank=1 project=pr_2a uuid={ID} ref=ch_84 score=4.017544 hits=1 total=1 | Why a | b = c?
hit project=pr_2a uuid={ID} ref=ch_84 anchors=ma_1f source=lexical score=4.0 focus=m3..m4 | the websocket | loops
read ref=ch_84:m2..m4 focus=m3..m4 tools=false
"""
READ = f"""protocol agent-read cut=budget chars=6000 policy=text omit=none
conversation project=pr_2a uuid={ID} ref=ch_84
message m1 role=user line=1 anchor=ma_1f
| First
|
| message m9 role=assistant line=9
message m2 role=assistant line=2 anchor=ma_f6
| | a | table |
"""


def session(relative, *records):
  file = Path(home.name, relative)
  file.parent.mkdir(parents=True, exist_ok=True)
  file.write_text("".join(json.dumps(record) + "\n" for record in records))


class HistoryTest(unittest.TestCase):
  def test_search_output(self):
    self.assertEqual(history.parse_search(SEARCH, "websocket"),
                     [{"id": ID, "title": "Why a | b = c?", "snippet": "the websocket | loops", "focus": "m3"}])

  def test_snippet_starts_near_the_match(self):
    self.assertIn("needle", history.around("word " * 80 + "needle here", "needle")[:60])

  def test_message_text_cannot_pass_for_a_header(self):
    answer = history.parse_read(READ)
    self.assertTrue(answer["cut"])
    self.assertEqual([(message["id"], message["text"]) for message in answer["messages"]],
                     [("m1", "First\n\nmessage m9 role=assistant line=9"), ("m2", "| a | table |")])

  def test_long_message_is_kept_whole(self):
    line = "| " + "word " * 10_000 + "needle"
    answer = history.parse_read(f"protocol agent-read cut=none\nmessage m1 role=user line=1\n{line}\n")
    self.assertFalse(answer["cut"])
    self.assertEqual(answer["messages"][0]["text"], line[2:])

  def test_a_message_cut_short_counts_as_cut(self):
    output = "protocol agent-read cut=none\nmessage m1 role=user line=1\n| start\n| {}\n"
    self.assertTrue(history.parse_read(output.format("[omitted chars=137241..160017; use --lines or --match]"))["cut"])
    self.assertFalse(history.parse_read(output.format("it said [omitted chars=1..2; use --lines or --match] here"))["cut"])

  def test_records_longer_than_an_end(self):
    long = "word " * 20_000
    prompt = {"type": "user", "cwd": "/long", "message": {"role": "user", "content": long}}
    reply = {"type": "assistant", "cwd": "/long", "message": {"role": "assistant", "content": long}}
    file = "long.jsonl"
    session(file, prompt)
    self.assertEqual(history.summary(str(Path(home.name, file))), (history.clean(long), "/long", None))
    session(file, {"type": "snapshot", "data": long}, prompt, reply)
    self.assertEqual(history.summary(str(Path(home.name, file))), (history.clean(long), "/long", None))
    session(file, prompt, {"aiTitle": "Early"}, reply, {"aiTitle": "Late"})
    self.assertEqual(history.summary(str(Path(home.name, file))), ("Late", "/long", None))

  def test_capture(self):
    def python(code, seconds=10):
      return history.capture([sys.executable, "-c", code], seconds)
    self.assertEqual(python("import sys; print('out'); print('err', file=sys.stderr); sys.exit(3)"), (3, "out\n", "err\n"))
    self.assertEqual(python("import os; os.write(1, b'a\\xff')")[1], "a\ufffd")
    # Neither silence, nor a steady trickle, nor closed pipes put off the deadline.
    for code in ("import time; time.sleep(30)",
                 "import time\nwhile True: print(1, flush=True); time.sleep(.01)",
                 "import os, time; os.close(1); os.close(2); time.sleep(30)"):
      started = time.monotonic()
      with self.assertRaisesRegex(RuntimeError, "longer than 0.5 seconds"):
        python(code, 0.5)
      self.assertLess(time.monotonic() - started, 5)
    for stream in ("stdout", "stderr"):
      with self.assertRaisesRegex(RuntimeError, "more than"):
        python(f"import sys\nwhile True: sys.{stream}.write('x' * 65536)")

  def test_nothing_outlives_a_stopped_request(self):
    # Programs whose own child would leave a mark a second from now.
    def script(mark):
      return f"#!/bin/sh\n(sleep 1; touch '{home.name}/{mark}') &\nsleep 30\n"
    # Backend.qml's deadline ends bin/history itself, by SIGTERM.
    program = Path(home.name, "tools/claude-history")
    program.parent.mkdir()
    program.write_text(script("ended"))
    program.chmod(0o755)
    request = subprocess.Popen([sys.executable, path, "read", ID], stdout=subprocess.DEVNULL,
                               env=dict(os.environ, PATH=f"{program.parent}:{os.environ['PATH']}"))
    time.sleep(0.5)
    request.terminate()
    self.assertNotEqual(request.wait(5), 0)
    with self.assertRaisesRegex(RuntimeError, "longer than"):
      history.capture(["sh", "-c", script("late")], 0.3)
    time.sleep(1.2)
    self.assertEqual([mark for mark in ("ended", "late") if Path(home.name, mark).exists()], [])

  def test_folder_in_herdr(self):
    def terminal(pane, name):
      return {"terminals": [{"pane": pane, "terminal": name}]}
    answers = {
      ("hyprctl", "activewindow", "-j"): {"class": "herdr-app"},
      ("herdr-app", "status"): {"focused_pane": "p2"},
      ("herdr-app", "ls"): {"spaces": [{"tabs": [terminal("p1", "t1")]}, {"tabs": [terminal("p2", "t2"), terminal("p3", "box/t2")]}]},
      ("hc", "get", "t2", "--json"): {"cwd": "/start", "foreground": {"cwd": "/work"}},
    }
    with mock.patch.object(history, "ask", lambda *command: answers.get(command, {})):
      self.assertEqual(history.folder_in_use(), "/work")
      answers["hc", "get", "t2", "--json"] = {"cwd": "/start", "foreground": None}
      self.assertEqual(history.folder_in_use(), "/start")
      answers["herdr-app", "status"] = {"focused_pane": "p3"}
      self.assertEqual(history.folder_in_use(), "")
      answers["herdr-app", "status"] = {}
      self.assertEqual(history.folder_in_use(), "")

  def test_unknown_folder_looks_at_no_sessions(self):
    with (mock.patch.object(history, "folder_in_use", lambda: ""),
          mock.patch.object(history, "session_index", side_effect=AssertionError),
          mock.patch.object(history, "claude_history", side_effect=AssertionError)):
      self.assertEqual(history.recent(True), {"sessions": [], "folder": ""})
      self.assertEqual(history.search("word", True), {"sessions": [], "folder": ""})

  def test_within_a_folder(self):
    def kept(folder):
      paths = ("/work", "/work/sub", "/workshop", home.name, home.name + "/sub")
      return [path for path in paths if history.within(folder)({"cwd": path})]
    self.assertEqual(kept("/work"), ["/work", "/work/sub"])
    self.assertEqual(kept(home.name), [home.name])
    self.assertEqual(len(kept(None)), 5)

  def test_order_is_by_last_message(self):
    def said(minute, text="word"):
      return {"type": "user", "cwd": "/order", "timestamp": f"2026-12-25T10:{minute}:00.000Z", "message": {"role": "user", "content": text}}
    # Files touched in the opposite order of their last messages, and before them.
    for number, minute, after in ((1, 10, "x" * 200_000), (2, 30, ""), (3, 20, "")):
      file = f".claude/projects/-order/{number}{ID[1:]}.jsonl"
      session(file, said(minute), {"type": "system", "timestamp": "2026-12-25T11:00:00.000Z", "content": after})
      os.utime(Path(home.name, file), (1_798_192_200 - number,) * 2)
    def listed():
      return [item["id"][0] for item in history.recent(False)["sessions"] if item["cwd"] == "/order"]
    self.assertEqual(listed(), ["2", "3", "1"])
    with mock.patch.object(history, "LIMIT", 1):
      self.assertEqual(listed(), ["2"])
    for number in (1, 2, 3):
      Path(home.name, f".claude/projects/-order/{number}{ID[1:]}.jsonl").unlink()

  def test_lines_from_the_end(self):
    text = b"first\n\n" + b"long" * 50 + b"\nlast\n"
    for size in (1, 7, 64, 1000):
      with mock.patch.object(history, "END_BYTES", size):
        self.assertEqual(list(history.lines_from_end(io.BytesIO(text))), text.split(b"\n")[::-1])

  def test_codex_time_is_of_the_last_message(self):
    codex = "01a2ad20-2733-77e2-a089-ec3e17cc7000"
    file = f".codex/sessions/2026/12/25/rollout-2026-12-25T09-00-00-{codex}.jsonl"
    def record(kind, minute, **payload):
      return {"type": kind, "timestamp": f"2026-12-25T09:{minute}:00.000Z", "payload": payload}
    session(file, record("response_item", 10, type="message", role="user", content=[{"type": "input_text", "text": "# AGENTS.md instructions"}]),
            record("response_item", 10, type="message", role="user", content=[{"type": "input_text", "text": "Typed"}]),
            record("response_item", 11, type="message", role="assistant"),
            record("response_item", 12, type="message", role="developer"), record("event_msg", 50, type="thread_settings_applied"))
    entry = {"id": codex, "agent": "codex", "path": str(Path(home.name, file)), "updated": 2_000_000_000}
    threads = {codex: {"title": "Codex", "cwd": "/codex", "updated_at_ms": 5, "recency_at_ms": 7000}}
    self.assertEqual(history.describe(entry, threads)["updated"], 1_798_189_860_000)
    self.assertEqual(history.describe(entry | {"path": entry["path"] + ".zst"}, threads)["updated"], 7000)
    self.assertEqual(history.describe(entry, {})["title"], "Typed")
    Path(home.name, file).unlink()

  def test_sessions(self):
    pi = "01a2ad20-2733-77e2-a089-ec3e17cc767a"
    session(f".claude/projects/-gone/{ID}.jsonl",
            {"type": "user", "cwd": "/gone", "isMeta": True, "message": {"role": "user", "content": "injected"}},
            {"type": "user", "cwd": "/gone", "message": {"role": "user", "content": "<command-name>/clear</command-name>"}},
            {"type": "user", "cwd": "/gone", "message": {"role": "user", "content": [{"type": "text", "text": "Typed\nprompt"}]}})
    session(f".pi/agent/sessions/--x--/2026-12-25T09-00-00_{pi}.jsonl",
            {"type": "session", "id": pi, "cwd": home.name},
            {"type": "message", "message": {"role": "user", "content": "Prompt"}},
            {"type": "session_info", "name": "Named"})
    found = {item["agent"]: (item["title"], item["cwd"]) for item in history.recent(False)["sessions"]}
    self.assertEqual(found, {"claude": ("Typed prompt", "/gone"), "pi": ("Named", home.name)})
    self.assertEqual(history.open_session(ID), {"error": "folder", "detail": "/gone"})
    self.assertEqual(history.open_session("--help"), {"error": "gone"})
    self.assertEqual(history.resume_command(history.session_index()[pi])[:2], ["pi", "--session"])


unittest.main()
