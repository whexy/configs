package engine

import (
	"bytes"
	"context"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"dotfiles-upgraded/internal/commit"
	"dotfiles-upgraded/internal/github"
	"dotfiles-upgraded/internal/state"
)

type rolloutStore struct{ st state.State }

func (s *rolloutStore) Load() state.State            { return s.st }
func (s *rolloutStore) Save(st state.State) error    { s.st = st; return nil }
func (*rolloutStore) WriteStatus(state.Status) error { return nil }

type rolloutClock struct{}

func (rolloutClock) Now() time.Time                            { return time.Unix(100, 0) }
func (rolloutClock) Sleep(context.Context, time.Duration) bool { return false }

type rolloutSwitch struct {
	shas, narHashes []string
	derivations     []map[string]string
}

func (s *rolloutSwitch) Switch(_ context.Context, target commit.Target) error {
	s.shas = append(s.shas, target.Sha)
	s.narHashes = append(s.narHashes, target.NarHash)
	s.derivations = append(s.derivations, target.Derivations)
	return nil
}

// fakeGitHub serves sha as the tip, with the commit statuses statuses points
// to, and counts the requests.
func fakeGitHub(t *testing.T, sha string, statuses *string) (*github.Client, *atomic.Int32) {
	t.Helper()
	var calls atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		if r.URL.Path == "/repos/whexy/dotfiles/commits/"+sha+"/status" {
			fmt.Fprint(w, *statuses)
			return
		}
		fmt.Fprint(w, sha)
	}))
	t.Cleanup(server.Close)
	refs := github.New("whexy/dotfiles", "")
	refs.BaseURL = server.URL
	return refs, &calls
}

func TestBotRolloutRequiresSuccessfulPush(t *testing.T) {
	const sha = "1234567890123456789012345678901234567890"
	for verdict, phase := range map[string]state.Phase{
		"success": state.PhaseUpToDate,
		"failure": state.PhaseCIFailed,
		"error":   state.PhaseCIFailed,
		"pending": state.PhaseAwaitingCI,
	} {
		t.Run(verdict, func(t *testing.T) {
			statuses := `{"statuses":[{"context":"ci/woodpecker/cron/woodpecker","state":"success"}]}`
			refs, _ := fakeGitHub(t, sha, &statuses)
			sw := &rolloutSwitch{}
			store := &rolloutStore{}
			e := New(Config{Ref: "master", RequireCIPass: true, PollInterval: time.Minute, MaxAttempts: 1}, refs, sw, store, rolloutClock{}, slog.New(slog.NewTextHandler(io.Discard, nil)))
			e.RunOnce(context.Background())
			if len(sw.shas) != 0 {
				t.Fatal("cron status allowed rollout without push status")
			}
			statuses = fmt.Sprintf(`{"statuses":[{"context":"ci/woodpecker/push/woodpecker","state":%q}]}`, verdict)
			e.RunOnce(context.Background())
			if got, want := len(sw.shas), map[bool]int{true: 1, false: 0}[verdict == "success"]; got != want {
				t.Fatalf("switches = %d, want %d", got, want)
			}
			if e.phase != phase {
				t.Fatalf("phase = %s, want %s", e.phase, phase)
			}
			if verdict == "success" && store.st.LastSuccessSha != sha {
				t.Fatal("same bot commit was not adopted")
			}
		})
	}
}

// A backoff the journal does not mention reads as a daemon that stopped.
func TestRateLimitIsLogged(t *testing.T) {
	for _, limited := range []string{"/repos/whexy/dotfiles/commits/master", "/repos/whexy/dotfiles/commits/" + shaA + "/status"} {
		server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path == limited {
				w.Header().Set("Retry-After", "600")
				w.WriteHeader(http.StatusTooManyRequests)
				return
			}
			fmt.Fprint(w, shaA)
		}))
		refs := github.New("whexy/dotfiles", "")
		refs.BaseURL = server.URL
		var log bytes.Buffer
		e := New(Config{Ref: "master", RequireCIPass: true, PollInterval: time.Minute, MaxAttempts: 1}, refs, &rolloutSwitch{}, &rolloutStore{}, rolloutClock{}, slog.New(slog.NewTextHandler(&log, nil)))
		wait := e.RunOnce(context.Background())
		server.Close()
		if wait != 10*time.Minute || !strings.Contains(log.String(), "backing off after rate limit") {
			t.Errorf("%s: wait = %s, log = %q; want a logged 10m backoff", limited, wait, log.String())
		}
	}
}
