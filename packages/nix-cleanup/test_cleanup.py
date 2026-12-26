import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import cleanup
from cleanup import Generation, parse_generations, profiles_in, retained

EIGHT_GENERATIONS = "".join(
    f"{i} 2026-10-31 12:00:{i:02d}" + (" (current)" if i == 8 else "") + "\n" for i in range(1, 9)
)


class RetentionTest(unittest.TestCase):
    def test_sparse_history_after_rollback(self):
        generations = [
            Generation(12),
            Generation(2),
            Generation(9, True),
            Generation(5),
        ]
        self.assertEqual(retained(generations), {5, 9})
        self.assertEqual(retained(generations[:1] + generations[2:3]), {9, 12})

    def test_running_system_survives_pending_switches(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            profile = root / "system"
            active = root / "current-system"
            generations = [Generation(i, i == 3) for i in range(1, 4)]
            for i in range(1, 4):
                (root / f"system-{i}-link").symlink_to(root / f"store-{i}")
            profile.symlink_to("system-3-link")
            active.symlink_to(root / "store-1")
            running = cleanup.running_generation(profile, generations, active)
            self.assertEqual(retained(generations, running), {1, 3})

    def test_small_history(self):
        self.assertEqual(retained([]), set())
        self.assertEqual(retained([Generation(1, True)]), {1})

    def test_listing_fails_closed(self):
        self.assertEqual(
            parse_generations("  12   2026-10-31 12:34:56   (current)\n"),
            [Generation(12, True)],
        )
        for output in ["invalid", "12 2026-10-31 12:34:56"]:
            with self.assertRaises(ValueError):
                parse_generations(output)

    def test_discovery(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            (directory / "home-manager-1-link").symlink_to("/nix/store/missing")
            (directory / "home-manager").symlink_to("home-manager-1-link")
            (directory / "abandoned-1-link").symlink_to("/nix/store/missing")
            (directory / "unrelated").touch()
            self.assertEqual(profiles_in(directory), {directory / "home-manager"})

    def test_deletion_and_gc_and_dry_run(self):
        for dry_run in [False, True]:
            with (
                patch("sys.argv", ["nix-cleanup"] + (["--dry-run"] if dry_run else [])),
                patch.object(cleanup, "discover_profiles", return_value=[Path("/profile")]),
                patch.object(cleanup.subprocess, "check_output", return_value=EIGHT_GENERATIONS),
                patch.object(cleanup.subprocess, "run") as run,
            ):
                cleanup.main()
                if dry_run:
                    run.assert_not_called()
                else:
                    self.assertEqual(
                        run.call_args_list[0].args[0],
                        [
                            "nix-env",
                            "--profile",
                            "/profile",
                            "--delete-generations",
                            "1",
                            "2",
                            "3",
                            "4",
                            "5",
                            "6",
                        ],
                    )
                    self.assertEqual(run.call_args_list[1].args[0], ["nix-collect-garbage"])

    def test_profile_locations_and_user_scope(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            home.mkdir()
            profiles_root = root / "global"
            own_profiles = (
                profiles_root / "per-user" / cleanup.pwd.getpwuid(cleanup.os.geteuid()).pw_name
            )

            def profile(directory, name):
                directory.mkdir(parents=True, exist_ok=True)
                (directory / f"{name}-1-link").symlink_to("/nix/store/missing")
                result = directory / name
                result.symlink_to(f"{name}-1-link")
                return result

            xdg = root / "xdg"
            expected = {
                profile(xdg / "nix/profiles", "home-manager"),
                profile(home / ".local/state/nix/profiles", "profile"),
                profile(own_profiles, "channels"),
                profile(home, ".nix-profile"),
                profile(home / "legacy", "profile"),
            }
            (home / ".nix-profile").unlink()
            (home / ".nix-profile").symlink_to("legacy/profile")
            profile(home, "unrelated")
            profile(home / "legacy", "unrelated")
            global_profiles = {
                profile(profiles_root, "system"),
                profile(profiles_root / "per-user/another-user", "profile"),
            }
            with (
                patch.object(Path, "home", return_value=home),
                patch.dict(cleanup.os.environ, {"XDG_STATE_HOME": str(xdg)}),
            ):
                self.assertEqual(set(cleanup.discover_profiles(False, profiles_root)), expected)
                self.assertEqual(
                    set(cleanup.discover_profiles(True, profiles_root)), expected | global_profiles
                )

    def test_legacy_global_default_is_root_only(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            home.mkdir()
            profiles_root = root / "global"
            profiles_root.mkdir()
            for name in ["default", "system"]:
                (profiles_root / f"{name}-1-link").symlink_to("/nix/store/missing")
                (profiles_root / name).symlink_to(f"{name}-1-link")
            legacy = home / ".nix-profile"
            legacy.symlink_to(profiles_root / "default")
            with (
                patch.object(Path, "home", return_value=home),
                patch.dict(cleanup.os.environ, {"XDG_STATE_HOME": str(home / "state")}),
                patch.object(
                    cleanup.pwd, "getpwuid", return_value=SimpleNamespace(pw_name="tester")
                ),
            ):
                with patch.object(cleanup.os, "geteuid", return_value=12345):
                    self.assertEqual(cleanup.discover_profiles(False, profiles_root), [])
                with patch.object(cleanup.os, "geteuid", return_value=0):
                    self.assertEqual(
                        cleanup.discover_profiles(False, profiles_root), [profiles_root / "default"]
                    )
                legacy.unlink()
                legacy.symlink_to("/nix/store/missing")
                with patch.object(cleanup, "profiles_in", wraps=profiles_in) as scan:
                    self.assertEqual(cleanup.discover_profiles(False, profiles_root), [])
                    self.assertNotIn(
                        Path("/nix/store"), [call.args[0] for call in scan.call_args_list]
                    )

    def test_gc_and_other_profiles_after_current_generation_rejection(self):
        with (
            patch("sys.argv", ["nix-cleanup"]),
            patch.object(cleanup, "discover_profiles", return_value=[Path("/bad"), Path("/good")]),
            patch.object(
                cleanup.subprocess,
                "check_output",
                side_effect=[EIGHT_GENERATIONS, "1 2026-10-31 12:00:01 (current)"],
            ) as listing_call,
            patch.object(
                cleanup.subprocess,
                "run",
                side_effect=[
                    subprocess.CalledProcessError(
                        1, "nix-env", stderr="Cannot delete current generation"
                    ),
                    None,
                ],
            ) as run,
        ):
            self.assertEqual(cleanup.main(), 1)
            self.assertEqual(listing_call.call_count, 2)
            self.assertEqual(run.call_count, 2)
            self.assertIn("--delete-generations", run.call_args_list[0].args[0])
            self.assertEqual(run.call_args_list[1].args[0], ["nix-collect-garbage"])

    def test_gc_and_other_profiles_after_malformed_listing(self):
        with (
            patch("sys.argv", ["nix-cleanup"]),
            patch.object(cleanup, "discover_profiles", return_value=[Path("/bad"), Path("/good")]),
            patch.object(
                cleanup.subprocess,
                "check_output",
                side_effect=["unexpected output", "1 2026-10-31 12:00:01 (current)"],
            ) as listing_call,
            patch.object(cleanup.subprocess, "run") as run,
        ):
            self.assertEqual(cleanup.main(), 1)
            self.assertEqual(listing_call.call_count, 2)
            run.assert_called_once_with(["nix-collect-garbage"], check=True)

    def test_roots_only_present_flake_inputs(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            here, gone = root / "here-source", root / "gone-source"
            here.mkdir()
            lock = root / "flake.lock"
            nodes = {
                "root": {},
                "a": {"locked": {"narHash": "sha256-AAAA"}},
                "b": {"locked": {"narHash": "sha256-BBBB"}},
            }
            lock.write_text(json.dumps({"nodes": nodes}))
            roots = root / "roots"
            roots.mkdir()
            (roots / "old-source").symlink_to("/nix/store/missing")
            with (
                patch.object(
                    cleanup.subprocess, "check_output", side_effect=[f"{here}\n", f"{gone}\n"]
                ),
                patch.object(cleanup.subprocess, "run") as run,
            ):
                cleanup.root_sources(lock, roots)
            self.assertEqual(list(roots.iterdir()), [])
            run.assert_called_once()
            self.assertEqual(
                run.call_args.args[0],
                ["nix-store", "--realise", str(here), "--add-root", str(roots / here.name)],
            )

    def test_system_mode_requires_root(self):
        with (
            patch("sys.argv", ["nix-cleanup", "--system"]),
            patch.object(cleanup.os, "geteuid", return_value=12345),
            patch.object(cleanup, "discover_profiles") as discovery,
            patch.object(cleanup.subprocess, "run") as run,
        ):
            with self.assertRaises(SystemExit) as error:
                cleanup.main()
            self.assertEqual(error.exception.code, 2)
            discovery.assert_not_called()
            run.assert_not_called()

    def test_discovery_failure_does_not_block_other_profiles_or_gc(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            good = home / "state/nix/profiles/home-manager"
            good.parent.mkdir(parents=True)
            good.symlink_to("home-manager-1-link")
            (good.parent / "home-manager-1-link").symlink_to("/nix/store/missing")
            bad = home / ".local/state/nix/profiles"

            def scan(directory):
                if directory == bad:
                    raise PermissionError("unreadable directory")
                return profiles_in(directory)

            discover = cleanup.discover_profiles
            with (
                patch("sys.argv", ["nix-cleanup"]),
                patch.object(Path, "home", return_value=home),
                patch.dict(cleanup.os.environ, {"XDG_STATE_HOME": str(home / "state")}),
                patch.object(cleanup, "profiles_in", side_effect=scan),
                patch.object(
                    cleanup,
                    "discover_profiles",
                    side_effect=lambda system, on_error: discover(
                        system, home / "global", on_error
                    ),
                ),
                patch.object(
                    cleanup.subprocess,
                    "check_output",
                    return_value="1 2026-10-31 12:00:01 (current)",
                ) as listing,
                patch.object(cleanup.subprocess, "run") as run,
            ):
                self.assertEqual(cleanup.main(), 1)
                listing.assert_called_once()
                self.assertEqual(listing.call_args.args[0][2], str(good))
                run.assert_called_once_with(["nix-collect-garbage"], check=True)


if __name__ == "__main__":
    unittest.main()
