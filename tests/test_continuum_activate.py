from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest import mock

SCRIPT = Path(__file__).resolve().parent.parent / "ops" / "continuum-activate"
OLD, NEW = "20261124000000", "20270101000000"


def load():
    loader = SourceFileLoader("continuum_activate", str(SCRIPT))
    module = module_from_spec(spec_from_loader(loader.name, loader))
    with mock.patch("sys.dont_write_bytecode", True):
        loader.exec_module(module)
    return module


class ActivationSwitchTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.activate = load()
        self.activate.ROOT = self.root
        self.activate.run = self.run_command
        self.activate.verify_running = self.verify
        self.old = self.release("old", "3.4.12", OLD)
        self.new = self.release("new", "3.4.13", OLD, NEW)
        self.schema, self.running = OLD, self.old
        self.events, self.failures = [], set()
        (self.root / "current").symlink_to(self.old)

    def release(self, name, ruby, *versions):
        path = self.root / "releases" / name
        (path / "db/migrate").mkdir(parents=True)
        (path / ".ruby-version").write_text(f"{ruby}\n")
        for version in versions:
            (path / "db/migrate" / f"{version}_example.rb").touch()
        return path

    def current(self):
        return (self.root / "current").resolve()

    def fail(self, event):
        if event in self.failures:
            raise subprocess.CalledProcessError(1, event)

    def run_command(self, *command):
        if command[0] == "systemctl":
            self.events.append(command[1])
            self.running = self.current() if command[1] == "restart" else None
            return ""
        self.assertEqual("systemd-run", command[0])
        self.assertIsNone(self.running, "migrated while a release was running")
        self.assertIn("--uid=continuum", command)
        version = next(part for part in command if part.startswith("--setenv=VERSION=")).rpartition("=")[2]
        release = Path(next(part for part in command if "WorkingDirectory=" in part).rpartition("=")[2])
        ruby = (release / ".ruby-version").read_text().strip()
        self.assertIn(f"/opt/continuum/ruby-{ruby}/bin/bundle", command)
        self.events.append(f"migrate {version} with {release.name}")
        self.fail(f"migrate {version}")
        self.schema = version
        return ""

    def verify(self, release):
        self.assertEqual(release, self.running)
        self.fail(f"verify {release.name}")
        self.assertEqual(self.activate.schema_version(release), self.schema)

    def test_activation_migrates_while_stopped(self):
        self.activate.switch(self.new, self.old)
        self.assertEqual(["stop", f"migrate {NEW} with new", "restart"], self.events)
        self.assertEqual((self.new, NEW), (self.current(), self.schema))

    def test_failed_start_restores_schema_and_pointer(self):
        self.failures.add("verify new")
        with self.assertRaises(subprocess.CalledProcessError):
            self.activate.switch(self.new, self.old)
        self.assertEqual(["stop", f"migrate {NEW} with new", "restart",
                          "stop", f"migrate {OLD} with new", "restart"], self.events)
        self.assertEqual((self.old, self.old, OLD), (self.current(), self.running, self.schema))

    def test_failed_migration_restarts_the_previous_release(self):
        self.failures.add(f"migrate {NEW}")
        with self.assertRaises(subprocess.CalledProcessError):
            self.activate.switch(self.new, self.old)
        self.assertEqual((self.old, self.old, OLD), (self.current(), self.running, self.schema))

    def test_failed_reversal_leaves_the_service_stopped(self):
        self.failures.update({"verify new", f"migrate {OLD}"})
        with self.assertRaises(subprocess.CalledProcessError):
            self.activate.switch(self.new, self.old)
        self.assertIsNone(self.running)
        self.assertEqual(NEW, self.schema)

    def test_later_rollback_uses_the_newer_release_to_reverse(self):
        self.activate.switch(self.new, self.old)
        self.events.clear()
        self.activate.switch(self.old, self.new)
        self.assertEqual(["stop", f"migrate {OLD} with new", "restart"], self.events)
        self.assertEqual((self.old, OLD), (self.current(), self.schema))

    def test_matching_schema_only_restarts(self):
        other = self.release("other", "3.4.12", OLD)
        self.activate.switch(other, self.old)
        self.assertEqual(["restart"], self.events)
        self.events.clear()
        self.failures.add("verify old")
        with self.assertRaises(subprocess.CalledProcessError):
            self.activate.switch(self.old, other)
        self.assertEqual(["restart", "restart"], self.events)
        self.assertEqual(other, self.current())


if __name__ == "__main__":
    unittest.main()
