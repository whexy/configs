import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path

from compression import zstd

SCRIPT = Path(__file__).with_name("backup.py")


class Backup(unittest.TestCase):
    def setUp(self) -> None:
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.database = self.root / "state.sqlite"
        self.folder = self.root / "backups"
        self.live = sqlite3.connect(self.database, check_same_thread=False, isolation_level=None)
        self.addCleanup(self.live.close)
        self.live.execute("PRAGMA journal_mode = WAL")
        self.live.execute("CREATE TABLE a (n INTEGER, body BLOB)")
        self.live.execute("CREATE TABLE b (n INTEGER)")
        self.write(20_000)

    def write(self, rows: int) -> None:
        self.live.execute("BEGIN")
        self.live.executemany(
            "INSERT INTO a VALUES (?, randomblob(900))", ((n,) for n in range(rows))
        )
        self.live.executemany("INSERT INTO b VALUES (?)", ((n,) for n in range(rows)))
        self.live.execute("COMMIT")

    def run_backup(self, *args: str) -> subprocess.CompletedProcess[str]:
        command = [sys.executable, "-I", SCRIPT, self.database, self.folder, "--reserve=0", *args]
        return subprocess.run(command, capture_output=True, text=True, check=False)

    def counts(self, backup: Path) -> tuple[int, int]:
        restored = self.root / "restored.sqlite"
        restored.write_bytes(zstd.decompress(backup.read_bytes()))
        connection = sqlite3.connect(restored)
        try:
            self.assertEqual(connection.execute("PRAGMA integrity_check").fetchall(), [("ok",)])
            return connection.execute(
                "SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b)"
            ).fetchone()
        finally:
            connection.close()

    def test_consistent_while_written(self) -> None:
        stop = threading.Event()
        batches = 0

        def writer() -> None:
            nonlocal batches
            while not stop.is_set():
                self.write(10)
                batches += 1
                time.sleep(0.005)

        thread = threading.Thread(target=writer)
        thread.start()
        try:
            result = self.run_backup("--rate=20")
        finally:
            stop.set()
            thread.join()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertGreater(batches, 20)
        (backup,) = self.folder.iterdir()
        self.assertEqual(backup.stat().st_mode & 0o777, 0o600)
        a, b = self.counts(backup)
        self.assertEqual(a, b)
        self.assertGreaterEqual(a, 20_000)
        self.assertLess(a, 20_000 + batches * 10)
        self.assertEqual(self.live.execute("PRAGMA integrity_check").fetchone(), ("ok",))

    def test_server_stopped(self) -> None:
        self.live.close()
        self.assertFalse(self.database.with_name("state.sqlite-wal").exists())
        result = self.run_backup()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.counts(next(self.folder.iterdir())), (20_000, 20_000))

    def test_keeps_newest(self) -> None:
        self.folder.mkdir()
        for day in (1, 2, 3):
            (self.folder / f"state-2020010{day}T000000Z.sqlite.zst").touch()
        (self.folder / ".state.partial").touch()
        (self.folder / "note").touch()
        result = self.run_backup("--keep=2")
        self.assertEqual(result.returncode, 0, result.stderr)
        names = sorted(p.name for p in self.folder.iterdir())
        self.assertEqual(names[0:2], ["note", "state-20200103T000000Z.sqlite.zst"])
        self.assertEqual(len(names), 3)

    def test_short_disk_keeps_old(self) -> None:
        self.folder.mkdir()
        old = self.folder / "state-20200101T000000Z.sqlite.zst"
        old.touch()
        result = self.run_backup("--reserve=10000000", "--keep=1")
        self.assertEqual(result.returncode, 1)
        self.assertIn("not enough disk space", result.stderr)
        self.assertEqual(list(self.folder.iterdir()), [old])

    def test_damaged_database(self) -> None:
        self.live.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        self.live.close()
        with self.database.open("r+b") as raw:
            raw.seek(4096 * 50)
            raw.write(b"\xff" * 4096)
        self.assertNotEqual(self.run_backup().returncode, 0)
        self.assertEqual(list(self.folder.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
