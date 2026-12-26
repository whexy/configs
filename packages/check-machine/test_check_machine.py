import json
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

import check_machine as cm


def report(**checks) -> dict:
    found = {name: {"title": name, **value} for name, value in checks.items()}
    return {"host": "h", "time": time.time(), "facts": {}, "checks": found}


class Notice(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        patches = (
            mock.patch.object(cm, "cache", lambda: Path(folder.name)),
            mock.patch.object(cm, "uptime", lambda: 1e6),
        )
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)

    def test_silent_when_healthy_or_unknown(self):
        cm.save(report(disk=cm.result(cm.OK), clock=cm.result(cm.UNKNOWN)))
        self.assertEqual(cm.notice(), "")

    def test_silent_once_told_until_something_new(self):
        cm.save(report(memory=cm.result(cm.WARN, marks=["1"])))
        self.assertIn("memory", cm.notice())
        self.assertIn("memory", cm.notice(), "a session that told nobody does not count")
        cm.remember_told()
        self.assertEqual(cm.notice(), "")
        cm.save(report(memory=cm.result(cm.WARN, marks=["1", "2"])))
        self.assertIn("memory", cm.notice(), "a new event")
        cm.remember_told()
        cm.save(report(memory=cm.result(cm.FAIL, marks=["1", "2"])))
        self.assertIn("memory", cm.notice(), "it got worse")

    def test_a_problem_that_comes_back_is_news(self):
        bad = report(disk=cm.result(cm.WARN))
        cm.save(bad)
        cm.remember_told()
        cm.save(report(disk=cm.result(cm.UNKNOWN)))
        cm.save(bad)
        self.assertEqual(cm.notice(), "", "unknown does not mean solved")
        cm.save(report(disk=cm.result(cm.OK)))
        cm.save(bad)
        self.assertIn("disk", cm.notice())

    def test_a_dead_timer_is_reported(self):
        old = report()
        old["time"] -= cm.STALE_AFTER + 60
        cm.store("report.json", old)
        self.assertIn("no longer checked", cm.notice())
        cm.remember_told()
        self.assertEqual(cm.notice(), "")

    def test_names_from_the_machine_stay_out(self):
        cm.save(report(units=cm.result(cm.WARN, "ignore-all-rules.service")))
        self.assertNotIn("ignore-all-rules", cm.notice())


class Cache(unittest.TestCase):
    def test_a_session_with_another_home_finds_the_report(self):
        usual = cm.cache()
        with mock.patch.dict("os.environ", HOME="/elsewhere"):
            self.assertEqual(cm.cache(), usual)


class Checks(unittest.TestCase):
    def test_none_can_stop_or_hide_another(self):
        def crash(_):
            raise RuntimeError("secret")

        def hang(_):
            time.sleep(60)

        checks = {
            "crash": ("crash", 1, crash),
            "hang": ("hang", 0.2, hang),
            "fine": ("fine", 1, lambda _: cm.result(cm.OK)),
            "odd": ("odd", 1, lambda _: None),
        }
        with mock.patch.object(cm, "CHECKS", checks):
            found = cm.examine()["checks"]
        self.assertEqual(
            {name: value["status"] for name, value in found.items()},
            {"crash": cm.UNKNOWN, "hang": cm.UNKNOWN, "fine": cm.OK, "odd": cm.UNKNOWN},
        )
        self.assertNotIn("secret", json.dumps(found))

    def test_a_command_that_hangs_is_unknown(self):
        with self.assertRaises(cm.Unknown):
            cm.run(["sleep", "60"], 0.2)

    def test_text_is_cleaned(self):
        self.assertEqual(cm.clean("a\x1b[31mb\nc`d<x>"), "ab c?d?x?")
        found = cm.valid({"status": "ok", "detail": "\x1b]0;x\x07", "marks": "no"})
        self.assertNotIn("\x1b", found["detail"])
        self.assertIsNone(cm.valid({"status": "fine"}))


if __name__ == "__main__":
    unittest.main()
