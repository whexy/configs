package switcher

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"

	"dotfiles-upgraded/internal/commit"
)

func TestRebuildFixture(t *testing.T) {
	mode := os.Getenv("SWITCHER_FIXTURE")
	if mode == "" {
		return
	}
	if mode == "stopped" {
		signal.Ignore(syscall.SIGTERM)
		if err := os.WriteFile(os.Getenv("SWITCHER_PID"), []byte(strconv.Itoa(os.Getpid())), 0600); err != nil {
			os.Exit(2)
		}
		os.Stdout.Close()
		os.Stderr.Close()
		_ = syscall.Kill(os.Getpid(), syscall.SIGSTOP)
		for {
			time.Sleep(time.Hour)
		}
	}
	if os.Getenv("SWITCHER_CHILD") == "1" {
		if mode != "graceful" {
			signal.Ignore(syscall.SIGTERM)
		}
		if mode == "close-pipes" {
			go func() {
				time.Sleep(3 * time.Second)
				os.Stdout.Close()
				os.Stderr.Close()
			}()
		}
		if err := os.WriteFile(os.Getenv("SWITCHER_PID"), []byte(strconv.Itoa(os.Getpid())), 0600); err != nil {
			os.Exit(2)
		}
		for {
			time.Sleep(time.Hour)
		}
	}
	if mode == "normal" {
		for i := 0; i < 5000; i++ {
			fmt.Printf("out-%d\n", i)
			fmt.Fprintf(os.Stderr, "err-%d\n", i)
		}
		os.Exit(0)
	}
	if mode == "failing" {
		for i := 0; i < 100; i++ {
			fmt.Fprintf(os.Stderr, "build-%d\n", i)
		}
		fmt.Fprintln(os.Stderr, strings.Repeat("x", maxLogLine+1))
		fmt.Fprintln(os.Stderr, "error: builder failed")
		os.Exit(1)
	}
	if mode != "graceful" {
		signal.Ignore(syscall.SIGTERM)
	}
	child := exec.Command(os.Args[0], "-test.run=^TestRebuildFixture$")
	child.Env = append(os.Environ(), "SWITCHER_CHILD=1")
	if mode == "escaped" {
		child.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	}
	child.Stdout, child.Stderr = os.Stdout, os.Stderr
	if err := child.Start(); err != nil {
		os.Exit(2)
	}
	for {
		if _, err := os.Stat(os.Getenv("SWITCHER_PID")); err == nil {
			break
		}
		time.Sleep(time.Millisecond)
	}
	if mode == "orphan" || mode == "close-pipes" || mode == "escaped" {
		os.Exit(0)
	}
	_ = child.Wait()
	os.Exit(0)
}

// testGrace outlasts the close-pipes fixture, which closes its pipes 3 s in,
// after the 2 s timeout.
const testGrace = 2 * time.Second

// TestMain puts one fake nixos-rebuild on PATH, which runs only this test
// binary; no live host command is used. It is written before any test forks,
// since a fork that holds it open for writing makes running it fail.
func TestMain(m *testing.M) {
	if os.Getenv("SWITCHER_FIXTURE") != "" {
		os.Exit(m.Run())
	}
	os.Exit(runWithFakeRebuild(m))
}

func runWithFakeRebuild(m *testing.M) int {
	dir, err := os.MkdirTemp("", "switcher")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(dir)
	binary, err := os.Executable()
	if err != nil {
		panic(err)
	}
	shell, err := exec.LookPath("sh")
	if err != nil {
		panic(err)
	}
	script := "#!" + shell + "\nexec '" + strings.ReplaceAll(binary, "'", "'\\''") + "' -test.run=^TestRebuildFixture$\n"
	if err := os.WriteFile(filepath.Join(dir, "nixos-rebuild"), []byte(script), 0700); err != nil {
		panic(err)
	}
	if err := os.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH")); err != nil {
		panic(err)
	}
	return m.Run()
}

// fixtureExec returns the Exec and the file its fixture writes a PID to.
func fixtureExec(t *testing.T, mode string, output *bytes.Buffer) (*Exec, string) {
	t.Helper()
	dir := t.TempDir()
	pidFile := filepath.Join(dir, "child.pid")
	return &Exec{
		Mode:          ModeNixOS,
		FlakeRef:      "fixture",
		Configuration: "fixture",
		LockPath:      filepath.Join(dir, "lock"),
		Log:           slog.New(slog.NewTextHandler(output, nil)),
		grace:         testGrace,
		env:           []string{"SWITCHER_FIXTURE=" + mode, "SWITCHER_PID=" + pidFile},
	}, pidFile
}

func TestNormalOutputCollection(t *testing.T) {
	t.Parallel()
	var output bytes.Buffer
	e, _ := fixtureExec(t, "normal", &output)
	e.Timeout = 10 * time.Second
	if err := e.Switch(context.Background(), commit.Target{Sha: "sha"}); err != nil {
		t.Fatal(err)
	}
	logged := map[string]bool{}
	for _, line := range strings.Split(output.String(), "\n") {
		_, text, _ := strings.Cut(line, " line=")
		logged[text] = true
	}
	for _, stream := range []string{"out", "err"} {
		for i := 0; i < 5000; i++ {
			if !logged[fmt.Sprintf("%s-%d", stream, i)] {
				t.Fatalf("missing %s-%d", stream, i)
			}
		}
	}
}

func TestFailureCarriesOutputTail(t *testing.T) {
	t.Parallel()
	var output bytes.Buffer
	e, _ := fixtureExec(t, "failing", &output)
	e.Timeout = 10 * time.Second
	err := e.Switch(context.Background(), commit.Target{Sha: "sha"})
	var failed *OutputError
	if !errors.As(err, &failed) {
		t.Fatalf("err = %v, want OutputError", err)
	}
	lines := failed.RebuildOutput()
	if len(lines) != tailLines || lines[len(lines)-1] != "error: builder failed" || lines[0] != fmt.Sprintf("build-%d", 102-tailLines) {
		t.Fatalf("tail = %q", lines)
	}
}

func TestTimeoutKillsProcessGroupAndReleasesLock(t *testing.T) {
	t.Parallel()
	for _, mode := range []string{"stubborn", "orphan", "close-pipes", "escaped", "graceful", "stopped"} {
		t.Run(mode, func(t *testing.T) {
			t.Parallel()
			var output bytes.Buffer
			e, pidFile := fixtureExec(t, mode, &output)
			e.Timeout = 2 * time.Second
			// This process is outside the rebuild's group and must survive cancellation.
			unrelated := exec.Command("sleep", "60")
			if err := unrelated.Start(); err != nil {
				t.Fatal(err)
			}
			defer func() { _ = unrelated.Process.Kill(); _ = unrelated.Wait() }()
			started := time.Now()
			switchErr := e.Switch(context.Background(), commit.Target{Sha: "sha"})
			pid := fixturePID(t, pidFile)
			if !errors.Is(switchErr, context.DeadlineExceeded) {
				t.Fatalf("got %v, want deadline error", switchErr)
			}
			if elapsed := time.Since(started); elapsed > e.Timeout+e.grace+3*time.Second {
				t.Fatalf("timeout took %s", elapsed)
			}
			if mode == "graceful" && time.Since(started) < e.Timeout+e.grace {
				t.Fatal("cancellation skipped the fixed grace")
			}
			if mode == "escaped" {
				if !processRunning(pid) {
					t.Fatal("escaped process was signaled outside the rebuild group")
				}
			} else {
				waitGone(t, pid)
			}
			if err := unrelated.Process.Signal(syscall.Signal(0)); err != nil {
				t.Fatalf("unrelated process was killed: %v", err)
			}
			assertLockFree(t, e.LockPath)
		})
	}
}

func processRunning(pid int) bool {
	if err := syscall.Kill(pid, 0); errors.Is(err, syscall.ESRCH) {
		return false
	}
	// A killed orphan can remain a zombie until the container's PID 1 reaps it.
	if stat, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid)); err == nil {
		if end := strings.LastIndex(string(stat), ") "); end >= 0 && strings.HasPrefix(string(stat)[end+2:], "Z ") {
			return false
		}
	}
	return true
}

// waitGone allows for SIGKILL's asynchronous delivery: the group signal
// returns before the kernel tears the descendant down.
func waitGone(t *testing.T, pid int) {
	t.Helper()
	deadline := time.Now().Add(2 * time.Second)
	for processRunning(pid) {
		if time.Now().After(deadline) {
			t.Fatalf("descendant %d survived", pid)
		}
		time.Sleep(10 * time.Millisecond)
	}
}

// fixturePID reads the PID a fixture wrote and kills it when the test ends.
func fixturePID(t *testing.T, pidFile string) int {
	t.Helper()
	raw, err := os.ReadFile(pidFile)
	if err != nil {
		t.Fatal(err)
	}
	pid, err := strconv.Atoi(string(raw))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = syscall.Kill(pid, syscall.SIGKILL) })
	return pid
}

func assertLockFree(t *testing.T, path string) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	unlock, err := lock(ctx, path)
	if err != nil {
		t.Fatalf("lock retained: %v", err)
	}
	unlock()
}

func TestCanceledContextDoesNotStartRebuild(t *testing.T) {
	t.Parallel()
	var output bytes.Buffer
	e, pidFile := fixtureExec(t, "stubborn", &output)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if err := e.Switch(ctx, commit.Target{Sha: "sha"}); !errors.Is(err, context.Canceled) {
		t.Fatalf("got %v, want cancellation", err)
	}
	if _, err := os.Stat(pidFile); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("rebuild started with canceled context: %v", err)
	}
}

func TestCallerCancellationKillsGroup(t *testing.T) {
	t.Parallel()
	var output bytes.Buffer
	e, pidFile := fixtureExec(t, "stubborn", &output)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- e.Switch(ctx, commit.Target{Sha: "sha"}) }()
	readiness := time.NewTimer(10 * time.Second)
	defer readiness.Stop()
	var pid int
	for pid == 0 {
		if raw, err := os.ReadFile(pidFile); err == nil {
			pid, _ = strconv.Atoi(string(raw))
		}
		select {
		case err := <-done:
			t.Fatalf("switch ended before cancellation: %v", err)
		case <-readiness.C:
			t.Fatal("fixture did not become ready")
		default:
			time.Sleep(10 * time.Millisecond)
		}
	}
	t.Cleanup(func() { _ = syscall.Kill(pid, syscall.SIGKILL) })
	cancel()
	select {
	case err := <-done:
		if !errors.Is(err, context.Canceled) {
			t.Fatalf("got %v, want caller cancellation", err)
		}
	case <-time.After(e.grace + 3*time.Second):
		t.Fatal("caller cancellation did not return")
	}
	waitGone(t, pid)
	assertLockFree(t, e.LockPath)
}

func TestWaitForExitRejectsNonChild(t *testing.T) {
	if err := waitForExit(1 << 30); !errors.Is(err, syscall.ECHILD) {
		t.Fatalf("got %v, want ECHILD", err)
	}
}

func TestExitObservationLosesChildOwnership(t *testing.T) {
	t.Parallel()
	var output bytes.Buffer
	e, pidFile := fixtureExec(t, "orphan", &output)
	e.observeExit = func(pid int) error {
		var status syscall.WaitStatus
		if _, err := syscall.Wait4(pid, &status, 0, nil); err != nil {
			return err
		}
		return waitForExit(pid)
	}
	started := time.Now()
	switchErr := e.Switch(context.Background(), commit.Target{Sha: "sha"})
	pid := fixturePID(t, pidFile)
	if !errors.Is(switchErr, syscall.ECHILD) {
		t.Fatalf("got %v, want lost child ownership", switchErr)
	}
	if time.Since(started) > 3*time.Second {
		t.Fatal("lost ownership did not stop escalation promptly")
	}
	if !processRunning(pid) {
		t.Fatal("group was signaled after losing leader ownership")
	}
	assertLockFree(t, e.LockPath)
}

func TestCommandUsesOnlyItsOwnDerivation(t *testing.T) {
	const drv = "/nix/store/x-system.drv"
	target := commit.Target{Sha: "sha", Derivations: map[string]string{"mine": drv}}
	helper := "dotfiles-switch-derivation " + drv + " "
	for mode, want := range map[Mode][2]string{
		ModeNixOS:       {"", "nixos-rebuild switch --refresh --flake github:o/r/sha#%s"},
		ModeDarwin:      {"/usr/bin/caffeinate -i ", "darwin-rebuild switch --refresh --flake github:o/r/sha#%s"},
		ModeHomeManager: {"", "nh home switch github:o/r/sha --refresh --no-nom -c %s -b backup"},
	} {
		for configuration, helper := range map[string]string{"mine": helper, "other": ""} {
			want := want[0] + helper + fmt.Sprintf(want[1], configuration)
			if got := strings.Join(Command(mode, "github:o/r", configuration, target), " "); got != want {
				t.Errorf("%s: %s, want %s", configuration, got, want)
			}
		}
	}
}
