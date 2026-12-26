"""Copy a live SQLite database into a folder of dated, compressed backups."""

import argparse
import fcntl
import os
import shutil
import sqlite3
import sys
import time
from datetime import UTC, datetime
from pathlib import Path

from compression import zstd

CHUNK = 4 * 2**20
SYNC_EVERY = 64 * 2**20


class Throttle:
    """Keeps this process's disk reads and writes together under `rate` bytes a second."""

    def __init__(self, rate: float) -> None:
        self.rate = rate
        self.start = time.monotonic()
        self.before = self.done()

    @staticmethod
    def done() -> int:
        fields = dict(line.split(": ") for line in Path("/proc/self/io").read_text().splitlines())
        return int(fields["read_bytes"]) + int(fields["write_bytes"])

    def wait(self) -> None:
        ahead = (self.done() - self.before) / self.rate - (time.monotonic() - self.start)
        if ahead > 0:
            time.sleep(ahead)


class Syncer:
    """Flushes a file as it grows, so that it never reaches the disk in one burst."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.written = 0

    def add(self, size: int) -> None:
        self.written += size
        if self.written >= SYNC_EVERY:
            self.flush()

    def flush(self) -> None:
        self.written = 0
        fd = os.open(self.path, os.O_RDONLY)
        try:
            os.fdatasync(fd)
        finally:
            os.close(fd)


def copy(database: Path, target: Path, throttle: Throttle) -> None:
    source = sqlite3.connect(f"{database.as_uri()}?mode=ro", uri=True, isolation_level=None)
    copied = sqlite3.connect(target, isolation_level=None)
    try:
        page_size = source.execute("PRAGMA page_size").fetchone()[0]
        copied.execute("PRAGMA synchronous = OFF")
        syncer = Syncer(target)

        def progress(_status: int, _remaining: int, _total: int) -> None:
            syncer.add(CHUNK)
            throttle.wait()

        # A backup starts over whenever another process writes to its source,
        # unless the source is held in a read transaction.
        source.execute("BEGIN")
        source.execute("SELECT count(*) FROM sqlite_schema").fetchone()
        source.backup(copied, pages=CHUNK // page_size, progress=progress)
        source.execute("COMMIT")
        syncer.flush()
    finally:
        copied.close()
        source.close()


def check(database: Path, throttle: Throttle) -> None:
    copied = sqlite3.connect(f"{database.as_uri()}?mode=ro&immutable=1", uri=True)
    try:
        copied.set_progress_handler(throttle.wait, 100_000)
        result = copied.execute("PRAGMA quick_check(1)").fetchone()[0]
    finally:
        copied.close()
    if result != "ok":
        raise SystemExit(f"the copy is damaged, so the database may be too: {result}")


def compress(source: Path, target: Path, throttle: Throttle) -> None:
    syncer = Syncer(target)
    with source.open("rb") as plain, zstd.open(target, "wb", level=3) as packed:
        while chunk := plain.read(CHUNK):
            packed.write(chunk)
            syncer.add(len(chunk))
            throttle.wait()
    syncer.flush()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("database", type=Path)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--keep", type=int, default=3, help="backups to keep")
    parser.add_argument("--rate", type=float, default=40, help="MiB a second, read and written")
    parser.add_argument("--reserve", type=float, default=10, help="GiB of disk to leave free")
    args = parser.parse_args()
    if args.keep < 1 or args.rate <= 0:
        parser.error("--keep and --rate must be positive")

    database: Path = args.database.resolve(strict=True)
    folder: Path = args.folder.absolute()
    os.umask(0o077)
    folder.mkdir(parents=True, exist_ok=True)

    lock = os.open(folder, os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise SystemExit("another backup into this folder is running") from None

    # What a run that was killed left behind.
    for leftover in folder.glob(f".{database.stem}.partial*"):
        leftover.unlink()

    wal = database.with_name(f"{database.name}-wal")
    size = database.stat().st_size + (wal.stat().st_size if wal.exists() else 0)
    # The plain copy and the compressed one exist together for a while.
    needed = 2 * size + args.reserve * 2**30
    free = shutil.disk_usage(folder).free
    if free < needed:
        raise SystemExit(
            f"not enough disk space for a backup: {free / 2**30:.1f} GiB free, "
            f"{needed / 2**30:.1f} GiB needed; older backups are kept"
        )

    started = time.monotonic()
    throttle = Throttle(args.rate * 2**20)
    plain = folder / f".{database.stem}.partial"
    packed = folder / f".{database.stem}.partial.zst"
    try:
        copy(database, plain, throttle)
        check(plain, throttle)
        compress(plain, packed, throttle)
        stamp = datetime.now(UTC).strftime("%Y%m%dT%H%M%SZ")
        backup = folder / f"{database.stem}-{stamp}{database.suffix}.zst"
        packed.rename(backup)
        os.fsync(lock)
    finally:
        for partial in folder.glob(f".{database.stem}.partial*"):
            partial.unlink()

    backups = sorted(folder.glob(f"{database.stem}-*{database.suffix}.zst"))
    for old in backups[: -args.keep]:
        old.unlink()
    print(
        f"{backup}: {backup.stat().st_size / 2**20:.0f} MiB from {size / 2**20:.0f} MiB "
        f"in {time.monotonic() - started:.0f} s",
        file=sys.stderr,
    )


if __name__ == "__main__":
    main()
