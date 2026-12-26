package engine

import (
	"context"
	"io"
	"log/slog"
	"sync/atomic"
	"testing"
	"time"

	"dotfiles-upgraded/internal/announce"
	"dotfiles-upgraded/internal/state"
)

type fakeNotifier struct {
	pending []announce.Announcement
	healthy bool
	wake    chan struct{}
}

func (n *fakeNotifier) Wake() <-chan struct{} { return n.wake }
func (n *fakeNotifier) Healthy() bool         { return n.healthy }
func (n *fakeNotifier) Status() announce.Status {
	return announce.Status{Connected: n.healthy}
}
func (n *fakeNotifier) Take() (announce.Announcement, bool) {
	if len(n.pending) == 0 {
		return announce.Announcement{}, false
	}
	a := n.pending[0]
	n.pending = n.pending[1:]
	return a, true
}

// announcedEngine counts every GitHub request, whose tip is githubSha with a
// successful push status.
func announcedEngine(t *testing.T, githubSha string, st state.State) (*Engine, *rolloutSwitch, *rolloutStore, *fakeNotifier, *atomic.Int32) {
	t.Helper()
	statuses := `{"statuses":[{"context":"ci/woodpecker/push/woodpecker","state":"success"}]}`
	refs, calls := fakeGitHub(t, githubSha, &statuses)
	sw := &rolloutSwitch{}
	store := &rolloutStore{st: st}
	notifier := &fakeNotifier{healthy: true, wake: make(chan struct{}, 1)}
	e := New(Config{Ref: "master", RequireCIPass: true, PollInterval: 10 * time.Minute, NotifiedPollInterval: 6 * time.Hour, MaxAttempts: 1},
		refs, sw, store, rolloutClock{}, slog.New(slog.NewTextHandler(io.Discard, nil)))
	e.Notifier = notifier
	return e, sw, store, notifier, calls
}

const (
	shaA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	shaB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
)

func TestAnnouncementSwitchesWithoutGitHub(t *testing.T) {
	e, sw, store, notifier, calls := announcedEngine(t, shaA, state.State{LastSuccessSha: shaA, LastSeenSha: shaA, ETag: `"a"`})
	const narHash = "sha256-Z/4DBd2hWZu4djjcUPH58qeMXGErCKcKJhR5DFQR040="
	notifier.pending = []announce.Announcement{{Repo: "whexy/dotfiles", Ref: "master", Sha: shaB, NarHash: narHash, Seq: 12,
		Derivations: map[string]string{"mac": "/nix/store/x.drv"}}}

	wait := e.RunOnce(context.Background())

	if calls.Load() != 0 {
		t.Fatalf("GitHub requests = %d, want none", calls.Load())
	}
	if len(sw.shas) != 1 || sw.shas[0] != shaB || sw.narHashes[0] != narHash {
		t.Fatalf("switches = %v %v, want [%s] from [%s]", sw.shas, sw.narHashes, shaB, narHash)
	}
	if sw.derivations[0]["mac"] != "/nix/store/x.drv" {
		t.Fatalf("derivations = %v, want the announced one", sw.derivations[0])
	}
	if store.st.LastSuccessSha != shaB || store.st.AnnouncedSeq != 12 || store.st.ETag != "" {
		t.Fatalf("state = %+v", store.st)
	}
	if wait < 4*time.Hour {
		t.Fatalf("wait = %s, want the notified interval while healthy", wait)
	}
}

func TestReplayedAnnouncementIsIgnored(t *testing.T) {
	e, sw, _, notifier, calls := announcedEngine(t, shaA, state.State{LastSuccessSha: shaA, LastSeenSha: shaA, AnnouncedSeq: 12})
	notifier.pending = []announce.Announcement{
		{Repo: "whexy/dotfiles", Ref: "master", Sha: shaB, Seq: 12},
		{Repo: "whexy/dotfiles", Ref: "master", Sha: shaB, Seq: 11},
	}

	e.RunOnce(context.Background())
	e.RunOnce(context.Background())

	if len(sw.shas) != 0 {
		t.Fatalf("switched to a replayed announcement: %v", sw.shas)
	}
	if calls.Load() != 0 {
		t.Fatalf("GitHub requests = %d, want none", calls.Load())
	}
}

func TestReplayedCurrentAnnouncementClearsCheckFailure(t *testing.T) {
	e, sw, _, notifier, calls := announcedEngine(t, shaA, state.State{LastSuccessSha: shaA, LastSeenSha: shaA, AnnouncedSeq: 12})
	e.setPhase(state.PhaseCheckFailed)
	e.recordFailure("ref lookup failed: timeout")
	notifier.pending = []announce.Announcement{{Repo: "whexy/dotfiles", Ref: "master", Sha: shaA, Seq: 12}}

	e.RunOnce(context.Background())

	if e.phase != state.PhaseUpToDate || e.consecutiveFail != 0 || e.lastError != nil {
		t.Fatalf("phase = %s, failures = %d, lastError = %v; want up to date", e.phase, e.consecutiveFail, e.lastError)
	}
	if len(sw.shas) != 0 || calls.Load() != 0 {
		t.Fatalf("switches = %v, GitHub requests = %d; want neither", sw.shas, calls.Load())
	}
}

func TestReplayedAnnouncementKeepsLaterTipsPhase(t *testing.T) {
	st := state.State{LastSuccessSha: shaA, LastSeenSha: shaB, AnnouncedSeq: 12}
	st.Ignore(shaB, state.PhaseCIFailed)
	e, _, _, notifier, _ := announcedEngine(t, shaB, st)
	e.setPhase(state.PhaseCIFailed)
	notifier.pending = []announce.Announcement{{Repo: "whexy/dotfiles", Ref: "master", Sha: shaA, Seq: 12}}

	e.RunOnce(context.Background())

	if e.phase != state.PhaseCIFailed {
		t.Fatalf("phase = %s, want %s", e.phase, state.PhaseCIFailed)
	}
}

func TestAnnouncedIgnoredShaStaysIgnored(t *testing.T) {
	st := state.State{LastSuccessSha: shaA, LastSeenSha: shaB}
	st.Ignore(shaB, state.PhaseSwitchFailed)
	e, sw, _, notifier, _ := announcedEngine(t, shaA, st)
	notifier.pending = []announce.Announcement{{Repo: "whexy/dotfiles", Ref: "master", Sha: shaB, Seq: 3}}

	e.RunOnce(context.Background())

	if len(sw.shas) != 0 || e.phase != state.PhaseSwitchFailed {
		t.Fatalf("switches = %v, phase = %s", sw.shas, e.phase)
	}
}

// CI announces a commit only once its push pipeline passed, so a rerun that is
// announced overrules the failure or timeout GitHub showed before.
func TestAnnouncementOverrulesCIVerdict(t *testing.T) {
	for _, reason := range []state.Phase{state.PhaseCIFailed, state.PhaseCITimedOut} {
		st := state.State{LastSuccessSha: shaA, LastSeenSha: shaB, AnnouncedSeq: 12}
		st.Ignore(shaB, reason)
		e, sw, store, notifier, _ := announcedEngine(t, shaB, st)
		notifier.pending = []announce.Announcement{{Repo: "whexy/dotfiles", Ref: "master", Sha: shaB, Seq: 13}}

		e.RunOnce(context.Background())

		if len(sw.shas) != 1 || store.st.LastSuccessSha != shaB || e.phase != state.PhaseUpToDate {
			t.Errorf("%s: switches = %v, phase = %s; want a switch to the announced commit", reason, sw.shas, e.phase)
		}
	}
}

func TestPendingCITimesOut(t *testing.T) {
	statuses := `{"statuses":[]}`
	refs, _ := fakeGitHub(t, shaB, &statuses)
	clock := &steppingClock{now: time.Unix(1000, 0)}
	e := New(Config{Ref: "master", RequireCIPass: true, PollInterval: time.Minute, MaxAttempts: 1, PendingTimeout: time.Hour},
		refs, &rolloutSwitch{}, &rolloutStore{}, clock, slog.New(slog.NewTextHandler(io.Discard, nil)))

	for _, step := range []struct {
		after time.Duration
		want  state.Phase
	}{{0, state.PhaseAwaitingCI}, {59 * time.Minute, state.PhaseAwaitingCI}, {time.Minute, state.PhaseCITimedOut}} {
		clock.now = clock.now.Add(step.after)
		if e.RunOnce(context.Background()); e.phase != step.want {
			t.Fatalf("at %s: phase = %s, want %s", clock.now, e.phase, step.want)
		}
	}
}

func TestUnhealthyStreamPollsGitHub(t *testing.T) {
	e, sw, _, notifier, calls := announcedEngine(t, shaB, state.State{LastSuccessSha: shaA, LastSeenSha: shaA})
	notifier.healthy = false

	wait := e.RunOnce(context.Background())

	if calls.Load() == 0 || len(sw.shas) != 1 || sw.shas[0] != shaB {
		t.Fatalf("GitHub requests = %d, switches = %v; want the GitHub path", calls.Load(), sw.shas)
	}
	if wait > 15*time.Minute {
		t.Fatalf("wait = %s, want the plain poll interval while unhealthy", wait)
	}
}

// blockingClock sleeps until its context ends.
type blockingClock struct{}

func (blockingClock) Now() time.Time { return time.Unix(100, 0) }
func (blockingClock) Sleep(ctx context.Context, _ time.Duration) bool {
	<-ctx.Done()
	return false
}

func TestWakeEndsTheWait(t *testing.T) {
	e, _, _, notifier, _ := announcedEngine(t, shaA, state.State{})
	e.Clock = blockingClock{}
	notifier.wake <- struct{}{}

	done := make(chan bool)
	go func() { done <- e.wait(context.Background(), time.Hour) }()
	select {
	case ok := <-done:
		if !ok {
			t.Fatal("a wake read as the context ending")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("the wake did not end the wait")
	}

	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if e.wait(ctx, time.Hour) {
		t.Fatal("an ended context read as a wake")
	}
}

// steppingClock advances by each Sleep.
type steppingClock struct{ now time.Time }

func (c *steppingClock) Now() time.Time { return c.now }
func (c *steppingClock) Sleep(ctx context.Context, d time.Duration) bool {
	c.now = c.now.Add(d)
	return ctx.Err() == nil
}

// suspendingClock is a host that is suspended for 8 hours during its first
// Sleep, which ends soon after it wakes.
type suspendingClock struct {
	now   time.Time
	awake time.Duration
}

func (c *suspendingClock) Now() time.Time { return c.now }
func (c *suspendingClock) Sleep(_ context.Context, d time.Duration) bool {
	if c.awake == 0 {
		c.now = c.now.Add(8 * time.Hour)
	}
	c.now = c.now.Add(d)
	c.awake += d
	return true
}

func TestWaitEndsAfterSuspend(t *testing.T) {
	e, _, _, _, _ := announcedEngine(t, shaA, state.State{})
	clock := &suspendingClock{now: time.Unix(1000, 0)}
	e.Clock = clock

	if !e.sleep(context.Background(), 6*time.Hour) {
		t.Fatal("sleep reported the context ending")
	}
	if clock.awake > statusRefresh {
		t.Fatalf("the wait went on for %s awake after its deadline passed", clock.awake)
	}
}

type statusStore struct {
	rolloutStore
	written []state.Status
}

func (s *statusStore) WriteStatus(st state.Status) error {
	s.written = append(s.written, st)
	return nil
}

func TestWaitRefreshesStatus(t *testing.T) {
	e, _, _, _, _ := announcedEngine(t, shaA, state.State{LastSuccessSha: shaA, LastSeenSha: shaA})
	clock := &steppingClock{now: time.Unix(1000, 0)}
	store := &statusStore{}
	e.Clock, e.Store = clock, store

	wait := e.RunOnce(context.Background())
	if wait < 4*time.Hour {
		t.Fatalf("wait = %s, want the notified interval", wait)
	}
	cycle := store.written[len(store.written)-1]
	store.written = nil

	if !e.wait(context.Background(), 10*time.Minute) {
		t.Fatal("wait reported the context ending")
	}
	// 10 minutes in 2-minute steps: a refresh after each of the first four.
	if len(store.written) != 4 {
		t.Fatalf("refreshes = %d, want 4", len(store.written))
	}
	for _, st := range store.written {
		if !st.LastCheck.Equal(cycle.LastCheck) || st.NextCheck == nil || !st.NextCheck.Equal(*cycle.NextCheck) {
			t.Fatalf("refresh moved lastCheck/nextCheck: %+v, cycle %+v", st, cycle)
		}
		if st.Notify == nil || !st.Notify.Connected {
			t.Fatalf("refresh without the stream state: %+v", st.Notify)
		}
		if !st.UpdatedAt.After(cycle.UpdatedAt) {
			t.Fatalf("refresh kept updatedAt %s", st.UpdatedAt)
		}
	}

	// Without a Notifier, waits refresh the file too.
	e.Notifier = nil
	store.written = nil
	if !e.wait(context.Background(), 5*time.Minute) || len(store.written) != 2 {
		t.Fatalf("refreshes without a notifier = %d, want 2", len(store.written))
	}
}
