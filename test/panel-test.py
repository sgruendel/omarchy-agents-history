#!/usr/bin/python3
"""Checks the panel's QML with stand-ins for Quickshell and Omarchy, the command
Backend.qml runs, and the text catalogs."""

import json
import os
import re
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
RUNNER = next((path for path in ("/usr/lib/qt6/bin/qmltestrunner", "/usr/lib/x86_64-linux-gnu/qt6/bin/qmltestrunner")
               if os.path.exists(path)), None)


# CI must run these; a checkout without Qt's test runner may do without.
@unittest.skipIf(RUNNER is None and not os.environ.get("CI"), "qmltestrunner (Qt 6) is not installed")
class QmlTest(unittest.TestCase):
  def setUp(self):
    self.assertIsNotNone(RUNNER, "qmltestrunner (Qt 6) is not installed")
    folder = tempfile.TemporaryDirectory()
    self.addCleanup(folder.cleanup)
    self.folder = Path(folder.name)
    shutil.copytree(ROOT / "test/qml", self.folder, dirs_exist_ok=True)
    plugin = self.folder / "plugin #1 50%"
    plugin.mkdir()
    for name in ("Backend.qml", "BarWidget.qml", "test/qml/HistoryView.qml"):
      shutil.copy(ROOT / name, plugin)

  def run_qml(self, name):
    result = subprocess.run([RUNNER, "-import", self.folder / "imports", "-input", self.folder / name],
                            env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software"),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    self.assertEqual(result.returncode, 0, result.stdout)
    return result.stdout

  def test_widget(self):
    self.run_qml("tst_widget.qml")

  def test_backend_and_its_command(self):
    asked = json.loads(re.search(r"COMMAND (.*)", self.run_qml("tst_backend.qml"))[1])
    command, seconds = asked["command"], str(asked["seconds"])
    self.assertEqual(command.count(seconds), 1)

    def start(name, code):
      """Runs the command on a program of our own, with a deadline of a second."""
      program = self.folder / f"{name} program"
      program.write_text(code)
      own = {seconds: "1", "/some/history": str(program)}
      return subprocess.Popen([own.get(part, part) for part in command], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    mark = self.folder / "mark"
    # Together, as most of them wait for the deadline.
    runs = {
      "answer": start("answer", "import json, sys; json.dump(sys.argv[1:], sys.stdout)"),
      "flood": start("flood", f"import sys; sys.stdout.write('x' * {4 * asked['bytes']})"),
      "stall": start("stall", f"import subprocess; subprocess.run(['sh', '-c', 'sleep 2; touch \"$0\"', {str(mark)!r}])"),
      "stubborn": start("stubborn", "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(30)"),
    }
    started = time.monotonic()
    output = {name: run.communicate(timeout=20)[0] for name, run in runs.items()}
    self.assertLess(time.monotonic() - started, 10)
    self.assertEqual(json.loads(output["answer"]), ["search", "all", "it's \"$(quoted)\" *"])
    self.assertEqual(len(output["flood"]), asked["bytes"] + 1)
    self.assertEqual({name: run.returncode for name, run in runs.items() if name != "flood"},
                     {"answer": 0, "stall": 124, "stubborn": 137})
    # The stubborn program took three seconds, longer than the stalled one's child needed.
    self.assertFalse(mark.exists(), "left by a program that took too long")


class CatalogTest(unittest.TestCase):
  def setUp(self):
    self.catalogs = {path.name: json.loads(path.read_text()) for path in (ROOT / "i18n").glob("*.json")}

  def test_every_text_is_used_and_defined(self):
    calls = [call for path in ROOT.glob("*.qml") for call in re.findall(r"\.t\(([^()]*)\)", path.read_text())]
    used = {key for call in calls for key in re.findall(r'"([^"]+)"', call)}
    self.assertEqual(used, set(self.catalogs["en.json"]))

  def test_translations_match_the_english(self):
    english = self.catalogs["en.json"]
    for name, catalog in self.catalogs.items():
      self.assertLessEqual(set(catalog), set(english), name)
      for key, text in catalog.items():
        self.assertEqual(sorted(re.findall(r"%\d", text)), sorted(re.findall(r"%\d", english[key])), f"{name}: {key}")


unittest.main()
