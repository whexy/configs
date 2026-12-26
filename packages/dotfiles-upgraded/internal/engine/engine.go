// Package engine implements the poll → gate → switch → record loop.
//
// Every effect the loop depends on (time, CI's announcements, the rebuild
// itself) arrives through an interface, except GitHub, whose client can be
// pointed at another server.
package engine

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math/rand/v2"
	"time"

	"dotfiles-upgraded/internal/announce"
	"dotfiles-upgraded/internal/commit"
	"dotfiles-upgraded/internal/github"
	"dotfiles-upgraded/internal/state"
)

type Clock interface {
	Now() time.Time
	// Sleep returns false when ctx ended before d elapsed.
	Sleep(ctx context.Context, d time.Duration) bool
}

// Switcher applies a commit to this host.
type Switcher interface {
	Switch(ctx context.Context, target commit.Target) error
}

// Notifier delivers CI's signed announcements of commits that passed.
type Notifier interface {
	// Wake fires when an announcement arrives or the stream turns unhealthy.
	Wake() <-chan struct{}
	// Take returns the newest verified announcement not yet taken.
	Take() (announce.Announcement, bool)
	// Healthy reports whether announcements can be relied on to arrive, so
	// GitHub need only be asked at NotifiedPollInterval.
	Healthy() bool
	Status() announce.Status
}

// Reporter delivers a commit this host gave up on. An error whose Permanent
// method reports true drops the report; any other error retries it next cycle.
type Reporter interface {
	Report(ctx context.Context, f state.Failure) error
}

// Config holds the tuning the module surface exposes.
type Config struct {
	// ExitAfterSwitch lets a stable supervisor reload the newly activated binary.
	ExitAfterSwitch bool
	Ref             string
	PollInterval    time.Duration
	// NotifiedPollInterval replaces PollInterval while the Notifier is
	// healthy; GitHub is then only the fallback for a lost announcement.
	NotifiedPollInterval time.Duration
	MaxAttempts          int
	RequireCIPass        bool
	PendingTimeout       time.Duration
}

const (
	// jitterFraction spreads ticks over ±20% of the interval.
	jitterFraction = 0.2
	// backoffBase and backoffMax bound the retry schedule between switch
	// attempts: long enough for a transient outage to heal, short enough that
	// a fixed cache recovers within one poll cycle.
	backoffBase = 1 * time.Minute
	backoffMax  = 30 * time.Minute
	// rateLimitFallback applies when a 403/429 carries no usable wait hint.
	rateLimitFallback = 15 * time.Minute
	// statusRefresh is how often status.json is rewritten while the daemon
	// waits. Its updatedAt then shows the daemon alive between cycles that
	// are hours apart, and its stream fields stay current.
	statusRefresh = 2 * time.Minute
)

// Store is the subset of state persistence the engine needs.
type Store interface {
	Load() state.State
	Save(state.State) error
	WriteStatus(state.Status) error
}

// Engine runs the loop.
type Engine struct {
	Config   Config
	Refs     *github.Client
	Switcher Switcher
	Store    Store
	Clock    Clock
	Log      *slog.Logger
	// Reporter is optional; without one, failures stay in the log and
	// status.json.
	Reporter Reporter
	// Notifier is optional; without one, the engine only polls GitHub.
	Notifier Notifier

	st state.State
	// pendingSince is when the tip was first seen waiting for CI, or zero, so a
	// never-resolving status is eventually abandoned instead of polled forever.
	pendingSince    time.Time
	consecutiveFail int
	lastError       *string
	phase           state.Phase
	phaseSince      time.Time
	// checkedAt and nextCheck are the last cycle's lastCheck and nextCheck,
	// which a status refresh between cycles keeps.
	checkedAt time.Time
	nextCheck time.Time
}

// New prepares an engine with state loaded from the store.
func New(cfg Config, refs *github.Client, sw Switcher, store Store, clock Clock, log *slog.Logger) *Engine {
	e := &Engine{
		Config:   cfg,
		Refs:     refs,
		Switcher: sw,
		Store:    store,
		Clock:    clock,
		Log:      log,
	}
	e.st = store.Load()
	return e
}

// Run polls until ctx ends.
func (e *Engine) Run(ctx context.Context) {
	for {
		previous := e.st.LastSuccessSha
		wait := e.RunOnce(ctx)
		if e.Config.ExitAfterSwitch && e.st.LastSuccessSha != previous {
			return
		}
		if ctx.Err() != nil {
			return
		}
		if !e.wait(ctx, wait) {
			return
		}
	}
}

// wait sleeps for d, ending early when the Notifier wakes, and refreshes
// status.json meanwhile. It returns false once ctx has ended.
func (e *Engine) wait(ctx context.Context, d time.Duration) bool {
	if e.Notifier == nil {
		return e.sleep(ctx, d)
	}
	sleepCtx, cancel := context.WithCancel(ctx)
	exited := make(chan struct{})
	go func() {
		defer close(exited)
		select {
		case <-e.Notifier.Wake():
			cancel()
		case <-sleepCtx.Done():
		}
	}()
	e.sleep(sleepCtx, d)
	cancel()
	<-exited
	return ctx.Err() == nil
}

// sleep waits for d in steps of statusRefresh, refreshing status.json after
// each. It returns false once ctx has ended.
func (e *Engine) sleep(ctx context.Context, d time.Duration) bool {
	// The steps still ahead when the host is suspended must not all be waited
	// out after it wakes, so what is left is also measured by the wall clock.
	// Round strips the monotonic reading, which stops during a suspend.
	deadline := e.Clock.Now().Round(0).Add(d)
	for d > 0 {
		chunk := min(d, statusRefresh)
		if !e.Clock.Sleep(ctx, chunk) {
			return false
		}
		d = min(d-chunk, deadline.Sub(e.Clock.Now().Round(0)))
		if d > 0 {
			e.refreshStatus()
		}
	}
	return true
}

// refreshStatus rewrites status.json with the times of the last decision.
// Between decisions only updatedAt and the stream fields change.
func (e *Engine) refreshStatus() {
	next := e.nextCheck
	e.writeStatusAt(e.checkedAt, &next)
}

// RunOnce performs one cycle and returns how long to wait before the next.
func (e *Engine) RunOnce(ctx context.Context) time.Duration {
	wait := e.cycle(ctx)
	e.checkedAt = e.Clock.Now()
	e.nextCheck = e.checkedAt.Add(wait)
	e.refreshStatus()
	return wait
}

// cycle is one pass of the state machine; the returned duration is the delay
// before the next poll.
func (e *Engine) cycle(ctx context.Context) time.Duration {
	e.deliverFailure(ctx)

	if e.Notifier != nil {
		if a, ok := e.Notifier.Take(); ok {
			return e.applyAnnouncement(ctx, a)
		}
	}

	head, err := e.Refs.Head(ctx, e.Config.Ref, e.st.ETag)
	if err != nil {
		return e.checkFailed("ref lookup", err)
	}

	// A 304 only says the tip is still LastSeenSha; that commit may still be
	// waiting on CI or a retried switch, so the cycle continues with it.
	sha := e.st.LastSeenSha
	if head.NotModified {
		e.Log.Debug("ref unchanged", "sha", sha)
	} else {
		sha = head.SHA
		if sha != e.st.LastSeenSha || head.ETag != e.st.ETag {
			if sha != e.st.LastSeenSha {
				e.Log.Info("ref head", "sha", sha)
				// Only the tip is ever a candidate, so a superseded commit's
				// pending clock has nothing left to measure.
				e.pendingSince = time.Time{}
			}
			e.st.LastSeenSha = sha
			e.st.ETag = head.ETag
			e.persist()
		}
	}

	if sha == e.st.LastSuccessSha {
		e.clearFailures()
		e.setPhase(state.PhaseUpToDate)
		return e.nextInterval()
	}
	// From here the host is short of the tip, so the failure state stands
	// until a switch lands: clearing it on a quiet check would let a host stuck
	// behind an ignored commit look healthy.
	if e.st.Ignored(sha) {
		e.Log.Debug("sha ignored", "sha", sha)
		e.setPhase(e.st.IgnoreReasons[sha])
		return e.nextInterval()
	}

	if e.Config.RequireCIPass {
		ciState, err := e.Refs.CombinedStatus(ctx, sha)
		if err != nil {
			return e.checkFailed("ci status", err)
		}

		switch ciState {
		case github.StateSuccess:
			e.pendingSince = time.Time{}
		case github.StateFailure:
			e.Log.Info("ci failed, ignoring sha", "sha", sha)
			e.ignore(sha, state.PhaseCIFailed)
			return e.nextInterval()
		default:
			if e.pendingTooLong() {
				e.Log.Warn("ci stayed pending, ignoring sha", "sha", sha)
				e.ignore(sha, state.PhaseCITimedOut)
			} else {
				e.Log.Info("ci pending", "sha", sha)
				e.setPhase(state.PhaseAwaitingCI)
			}
			return e.nextInterval()
		}
	}

	e.attemptSwitch(ctx, commit.Target{Sha: sha})
	return e.nextInterval()
}

// checkFailed records that GitHub could not answer what was asked and returns
// how long to wait before asking again.
func (e *Engine) checkFailed(what string, err error) time.Duration {
	e.setPhase(state.PhaseCheckFailed)
	var rl *github.RateLimitError
	if errors.As(err, &rl) {
		e.recordFailure(fmt.Sprintf("rate limited: %v", err))
		wait := rl.RetryAfter
		if wait <= 0 {
			wait = rateLimitFallback
		}
		e.Log.Warn("backing off after rate limit", "status", rl.StatusCode, "wait", wait.String())
		return wait
	}
	e.recordFailure(fmt.Sprintf("%s failed: %v", what, err))
	e.Log.Warn(what+" failed", "error", err)
	return e.nextInterval()
}

// applyAnnouncement switches to an announced commit. The signature already
// stands for the push pipeline's success, so GitHub is not asked. Announcing is
// a step of that pipeline, so GitHub never reports success on a commit whose
// announcement was not published, and a later announcement than the last one
// taken is never older than a commit the GitHub path switched to.
func (e *Engine) applyAnnouncement(ctx context.Context, a announce.Announcement) time.Duration {
	if a.Seq <= e.st.AnnouncedSeq {
		// A reconnect replays the newest announcement, so seeing the one
		// already taken again confirms the tip it names. That settles a check
		// that failed while the stream was down, but only when the host runs
		// that tip: a later commit GitHub showed failing or pending CI keeps
		// its phase.
		if a.Seq == e.st.AnnouncedSeq && a.Sha == e.st.LastSuccessSha && a.Sha == e.st.LastSeenSha {
			e.clearFailures()
			e.setPhase(state.PhaseUpToDate)
		}
		e.Log.Debug("announcement already taken", "seq", a.Seq, "sha", a.Sha)
		return e.nextInterval()
	}
	e.Log.Info("announced", "sha", a.Sha, "seq", a.Seq)
	e.st.AnnouncedSeq = a.Seq
	if a.Sha != e.st.LastSeenSha {
		e.pendingSince = time.Time{}
		e.st.LastSeenSha = a.Sha
		// The stored ETag names an older tip; a 304 against it would now be
		// read as this commit.
		e.st.ETag = ""
	}
	// CI announces only what passed, so a rerun's announcement overrules a
	// failure or timeout GitHub showed earlier. A failed switch still stands.
	switch e.st.IgnoreReasons[a.Sha] {
	case state.PhaseCIFailed, state.PhaseCITimedOut:
		e.st.Unignore(a.Sha)
	}
	e.persist()

	if a.Sha == e.st.LastSuccessSha {
		e.clearFailures()
		e.setPhase(state.PhaseUpToDate)
		return e.nextInterval()
	}
	if e.st.Ignored(a.Sha) {
		e.setPhase(e.st.IgnoreReasons[a.Sha])
		return e.nextInterval()
	}
	e.attemptSwitch(ctx, commit.Target{Sha: a.Sha, NarHash: a.NarHash, Derivations: a.Derivations})
	return e.nextInterval()
}

// attemptSwitch retries a failing switch with bounded backoff, then gives up on
// the SHA. A transient fault and a genuinely broken commit are indistinguishable
// by exit code, so retrying first lets transients heal while the ignore keeps a
// bad commit from blocking the next one.
func (e *Engine) attemptSwitch(ctx context.Context, target commit.Target) {
	sha := target.Sha
	attempts := e.Config.MaxAttempts
	var err error
	for attempt := 1; attempt <= attempts; attempt++ {
		e.setPhase(state.PhaseSwitching)
		e.writeStatusAt(e.Clock.Now(), nil)
		err = e.Switcher.Switch(ctx, target)
		if err == nil {
			now := e.Clock.Now()
			e.st.LastSuccessSha = sha
			e.st.LastSuccessAt = &now
			e.st.ClearIgnored()
			e.persist()
			e.clearFailures()
			e.setPhase(state.PhaseUpToDate)
			e.Log.Info("switched", "sha", sha)
			return
		}
		if ctx.Err() != nil {
			e.recordFailure(fmt.Sprintf("switch interrupted: %v", err))
			return
		}

		e.recordFailure(fmt.Sprintf("switch attempt %d/%d failed: %v", attempt, attempts, err))
		e.Log.Warn("switch failed", "sha", sha, "attempt", attempt, "attempts", attempts, "error", err)

		if attempt == attempts {
			break
		}
		wait := Backoff(attempt)
		e.checkedAt = e.Clock.Now()
		e.nextCheck = e.checkedAt.Add(wait)
		e.setPhase(state.PhaseRetrying)
		e.refreshStatus()
		if !e.sleep(ctx, wait) {
			return
		}
	}

	e.Log.Warn("giving up on sha", "sha", sha, "attempts", attempts)
	if e.Reporter != nil {
		failure := &state.Failure{
			Sha:      sha,
			Attempts: attempts,
			Error:    err.Error(),
			FailedAt: e.Clock.Now(),
		}
		var output interface{ RebuildOutput() []string }
		if errors.As(err, &output) {
			failure.Output = output.RebuildOutput()
		}
		e.st.PendingFailure = failure
	}
	e.ignore(sha, state.PhaseSwitchFailed)
	e.deliverFailure(ctx)
}

// deliverFailure sends the pending failure report, keeping it for the next
// cycle when the webhook cannot be reached. Only the latest failure is kept: an
// older one was about a commit this host has since moved past or given up on.
func (e *Engine) deliverFailure(ctx context.Context) {
	failure := e.st.PendingFailure
	if failure == nil || e.Reporter == nil {
		return
	}
	err := e.Reporter.Report(ctx, *failure)
	var permanent interface{ Permanent() bool }
	switch {
	case err == nil:
		e.Log.Info("reported switch failure", "sha", failure.Sha)
	case errors.As(err, &permanent) && permanent.Permanent():
		e.Log.Warn("dropping switch failure report", "sha", failure.Sha, "error", err)
	default:
		e.Log.Warn("could not report switch failure, retrying next cycle", "sha", failure.Sha, "error", err)
		return
	}
	e.st.PendingFailure = nil
	e.persist()
}

// Backoff returns the delay after a given attempt number (1-based), doubling
// from backoffBase and clamped at backoffMax.
func Backoff(attempt int) time.Duration {
	d := backoffBase
	for i := 1; i < attempt; i++ {
		d *= 2
		if d >= backoffMax {
			return backoffMax
		}
	}
	return d
}

func (e *Engine) pendingTooLong() bool {
	now := e.Clock.Now()
	if e.pendingSince.IsZero() {
		e.pendingSince = now
		return false
	}
	return e.Config.PendingTimeout > 0 && now.Sub(e.pendingSince) >= e.Config.PendingTimeout
}

func (e *Engine) ignore(sha string, reason state.Phase) {
	e.st.Ignore(sha, reason)
	e.setPhase(reason)
	e.pendingSince = time.Time{}
	e.persist()
}

// setPhase restarts phaseSince only on a change, so it measures how long the
// host has been in the phase rather than since the last poll.
func (e *Engine) setPhase(phase state.Phase) {
	if phase != e.phase {
		e.phase = phase
		e.phaseSince = e.Clock.Now()
	}
}

func (e *Engine) persist() {
	if err := e.Store.Save(e.st); err != nil {
		e.Log.Warn("could not save state", "error", err)
	}
}

func (e *Engine) clearFailures() {
	e.consecutiveFail = 0
	e.lastError = nil
}

func (e *Engine) recordFailure(msg string) {
	e.consecutiveFail++
	e.lastError = &msg
}

func (e *Engine) writeStatusAt(lastCheck time.Time, nextCheck *time.Time) {
	st := state.Status{
		UpdatedAt:           e.Clock.Now(),
		LastCheck:           lastCheck,
		Phase:               e.phase,
		PhaseSince:          e.phaseSince,
		TipSha:              e.st.LastSeenSha,
		NextCheck:           nextCheck,
		LastSuccessSha:      e.st.LastSuccessSha,
		LastSuccessAt:       e.st.LastSuccessAt,
		LastError:           e.lastError,
		ConsecutiveFailures: e.consecutiveFail,
		IgnoredShas:         e.st.IgnoredShas,
	}
	if e.Notifier != nil {
		ns := e.Notifier.Status()
		st.Notify = &state.NotifyStatus{
			Connected:    ns.Connected,
			LastEventAt:  ns.LastEventAt,
			AnnouncedSeq: e.st.AnnouncedSeq,
		}
	}
	if err := e.Store.WriteStatus(st); err != nil {
		e.Log.Warn("could not write status", "error", err)
	}
}

// nextInterval offsets the interval by up to ±jitterFraction, so the fleet does
// not poll in lockstep.
func (e *Engine) nextInterval() time.Duration {
	base := e.Config.PollInterval
	if e.Notifier != nil && e.Config.NotifiedPollInterval > base && e.Notifier.Healthy() {
		base = e.Config.NotifiedPollInterval
	}
	return base + time.Duration((2*rand.Float64()-1)*jitterFraction*float64(base))
}
