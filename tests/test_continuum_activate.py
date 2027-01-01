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


class VerifyRunningTest(unittest.TestCase):
    def setUp(self):
        self.activate = load()
        self.release = Path("/releases/expected")
        self.other = Path("/releases/other")
        self.elapsed = 0.0
        self.addCleanup(mock.patch.stopall)
        mock.patch("time.monotonic", side_effect=lambda: self.elapsed).start()
        mock.patch("time.sleep", side_effect=self.advance).start()
        self.main_pid = mock.patch.object(subprocess, "check_output").start()
        self.proc_path = mock.patch.object(self.activate, "Path").start()
        self.resolve = self.proc_path.return_value.resolve
        self.probe = mock.patch.object(self.activate, "run").start()

    def advance(self, seconds):
        self.assertGreater(seconds, 0)
        self.assertLessEqual(seconds, 0.1)
        self.elapsed += seconds

    def assert_probed(self):
        self.assertEqual([
            mock.call("curl", "-fsS", "--max-time", "5", "--retry", "5", "--retry-all-errors",
                      "-H", "Host: network.harvj.com", f"http://127.0.0.1:4310/{endpoint}")
            for endpoint in ("up", "ready")
        ], self.probe.call_args_list)

    def test_waits_for_expected_directory(self):
        self.main_pid.return_value = "123\n"
        self.resolve.side_effect = [self.other, self.release]
        self.activate.verify_running(self.release)
        self.assertEqual(2, self.main_pid.call_count)
        self.assertEqual(0.1, self.elapsed)
        self.assert_probed()

    def test_waits_for_missing_main_pid(self):
        self.main_pid.side_effect = ["0\n", "\n", "456\n"]
        self.resolve.return_value = self.release
        self.activate.verify_running(self.release)
        self.assertEqual(3, self.main_pid.call_count)
        self.proc_path.assert_called_once_with("/proc/456/cwd")
        self.resolve.assert_called_once_with(strict=True)
        self.assert_probed()

    def test_rereads_main_pid_if_process_exits(self):
        self.main_pid.side_effect = ["123\n", "456\n", "789\n"]
        self.resolve.side_effect = [FileNotFoundError(), ProcessLookupError(), self.release]
        self.activate.verify_running(self.release)
        self.assertEqual([
            mock.call("/proc/123/cwd"), mock.call("/proc/456/cwd"), mock.call("/proc/789/cwd"),
        ], self.proc_path.call_args_list)
        self.assert_probed()

    def test_wrong_directory_fails_at_deadline(self):
        self.main_pid.return_value = "123\n"
        self.resolve.return_value = self.other
        with self.assertRaisesRegex(
            ValueError, r"MainPID=123, observed=/releases/other, expected=/releases/expected",
        ):
            self.activate.verify_running(self.release)
        self.assertAlmostEqual(15, self.elapsed)
        self.assertGreaterEqual(self.main_pid.call_count, 150)
        self.probe.assert_not_called()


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
