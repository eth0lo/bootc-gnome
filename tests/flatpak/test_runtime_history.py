"""Offline responses at the Flatpak command boundary."""

import contextlib
import io
import subprocess
import unittest
from unittest.mock import patch

from openqa.bootc.data import runtime_history

APP = "app/org.gnome.gitlab.somas.Apostrophe/aarch64/stable"
PLATFORM = "org.gnome.Platform/aarch64/"
HEAD, FIRST, SECOND, THIRD = (char * 64 for char in "abcd")


def response(output="", error=""):
    return subprocess.CompletedProcess([], int(bool(error)), output, error)


def metadata(commit, branch):
    return response(f"{APP} {commit} {PLATFORM}{branch}")


def available(branch):
    return response(f"runtime/{PLATFORM}{branch}")


class RuntimeHistoryTests(unittest.TestCase):
    def setUp(self):
        self.run_cli = self.enterContext(patch.object(runtime_history.subprocess, "run"))
        self.log = self.enterContext(contextlib.redirect_stderr(io.StringIO()))

    def select(self, *answers, history=(HEAD, FIRST, SECOND, THIRD)):
        self.run_cli.side_effect = [response("\n".join(history)), *answers]
        return runtime_history.downgrade(APP, HEAD, PLATFORM + "100")

    def test_newest_eligible_wins(self):
        selected = self.select(metadata(FIRST, 99), available(99), response(),
                               metadata(SECOND, 98), available(98), response())
        self.assertEqual(selected, (FIRST, PLATFORM + "99"))
        calls = [call.args[0] for call in self.run_cli.call_args_list]
        self.assertEqual(len(calls), 4)
        self.assertIn(f"--commit={FIRST}", calls[1])
        self.assertIn("flathub-runtimes", calls[2])
        self.assertEqual(calls[3][1], "update")
        self.assertIn(f"--commit={FIRST}", calls[3])

    def test_multiple_same_runtime_predecessors(self):
        selected = self.select(metadata(FIRST, 100), metadata(SECOND, 100),
                               metadata(THIRD, 9), available(9), response())
        self.assertEqual(selected, (THIRD, PLATFORM + "9"))

    def test_pruned_commit_and_runtime(self):
        missing = f"error: No such ref 'runtime/{PLATFORM}99' in remote flathub-runtimes"
        selected = self.select(response(error="error: Server returned status 404"),
                               metadata(SECOND, 99), response(error=missing),
                               metadata(THIRD, 97), available(97), response())
        self.assertEqual(selected, (THIRD, PLATFORM + "97"))
        self.assertEqual(self.log.getvalue().count("Skipping pruned"), 2)

    def test_incompatible_refs(self):
        for record in [f"{APP} {FIRST} org.gnome.Platform/x86_64/99",
                       f"{APP} {FIRST} org.freedesktop.Platform/aarch64/23.08",
                       f"{APP} {FIRST} {PLATFORM}beta",
                       f"app/other/aarch64/stable {FIRST} {PLATFORM}99"]:
            with self.subTest(record=record):
                selected = self.select(response(record), metadata(SECOND, 98),
                                       available(98), response())
                self.assertEqual(selected, (SECOND, PLATFORM + "98"))

    def test_exhaustion(self):
        with self.assertRaisesRegex(RuntimeError, "History exhausted"):
            self.select(metadata(FIRST, 100), metadata(SECOND, 101), metadata(THIRD, 1000))

    def test_stable_changed(self):
        with self.assertRaisesRegex(RuntimeError, "Stable changed.*Rerun"):
            self.select(history=(SECOND, HEAD, FIRST))

    def test_history_failure_rejects_partial_output(self):
        self.run_cli.return_value = response(f"{HEAD}\n{FIRST}", "invalid signature")
        with self.assertRaisesRegex(RuntimeError, "invalid signature"):
            runtime_history.downgrade(APP, HEAD, PLATFORM + "100")
        self.run_cli.assert_called_once()

    def test_unreadable_history(self):
        for history in [(), (HEAD, "malformed")]:
            with self.subTest(history=history):
                with self.assertRaisesRegex(RuntimeError, "Unreadable"):
                    self.select(history=history)

    def test_corrupt_metadata(self):
        with self.assertRaisesRegex(RuntimeError, "metadata"):
            self.select(response(f"{APP} {FIRST}"))

    def test_lookup_and_verification_failures_are_fatal(self):
        for error in ["network unreachable", "timeout", "invalid signature"]:
            failure = response(error=error)
            for before in [[], [metadata(FIRST, 99)], [metadata(FIRST, 99), available(99)]]:
                with self.subTest(error=error, before=before):
                    with self.assertRaisesRegex(RuntimeError, error):
                        self.select(*before, failure, metadata(SECOND, 98), available(98), response())
