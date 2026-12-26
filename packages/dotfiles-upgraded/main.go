// Command dotfiles-upgraded keeps one host converged on the upstream dotfiles
// repository: it learns of commits that passed CI, from CI's announcements or
// by polling GitHub, and runs the platform's rebuild command.
//
// `dotfiles-upgraded announce` is the CI side: it signs and publishes the
// announcement of a passing commit. `dotfiles-upgraded keygen` makes CI's
// ML-DSA key.
package main

import (
	"context"
	"crypto/mldsa"
	"flag"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"slices"
	"strings"
	"syscall"
	"time"

	"dotfiles-upgraded/internal/announce"
	"dotfiles-upgraded/internal/engine"
	"dotfiles-upgraded/internal/github"
	"dotfiles-upgraded/internal/report"
	"dotfiles-upgraded/internal/state"
	"dotfiles-upgraded/internal/switcher"
)

// What CI announces, and what a daemon follows unless told otherwise.
const (
	defaultRepo = "whexy/dotfiles"
	defaultRef  = "master"
)

func main() {
	command := run
	if len(os.Args) > 1 {
		switch os.Args[1] {
		case "announce":
			command = runAnnounce
		case "keygen":
			command = runKeygen
		}
	}
	if err := command(); err != nil {
		fmt.Fprintln(os.Stderr, "dotfiles-upgraded: "+err.Error())
		os.Exit(1)
	}
}

type options struct {
	exitAfterSwitch bool
	mode            string
	configuration   string
	flakeRef        string
	ref             string
	stateDir        string
	pollInterval    time.Duration
	maxAttempts     int
	requireCIPass   bool
	switchTimeout   time.Duration
	pendingTimeout  time.Duration
	failureWebhook  string
	webhookToken    string
	notifyURL       string
	notifyMLDSAKeys string
	notifiedPoll    time.Duration
}

func run() error {
	var opt options
	flag.StringVar(&opt.mode, "mode", "", "rebuild mode: nixos, darwin or home-manager (required)")
	flag.StringVar(&opt.configuration, "configuration", "", "flake output name to switch to, e.g. mudd or wenxuan@mars (required)")
	flag.StringVar(&opt.flakeRef, "flake", "github:"+defaultRepo, "github:owner/name reference to switch to, whose tip and CI status are followed")
	flag.StringVar(&opt.ref, "ref", defaultRef, "tracked branch")
	flag.StringVar(&opt.stateDir, "state-dir", "", "directory holding state.json, status.json and the switch lock (required)")
	flag.DurationVar(&opt.pollInterval, "poll-interval", 10*time.Minute, "base interval between ref checks")
	flag.IntVar(&opt.maxAttempts, "max-attempts", 3, "switch attempts before a commit is ignored")
	flag.BoolVar(&opt.requireCIPass, "require-ci-pass", true, "only switch to commits whose GitHub commit status is success")
	flag.DurationVar(&opt.switchTimeout, "switch-timeout", 6*time.Hour, "hard limit on a single rebuild")
	flag.DurationVar(&opt.pendingTimeout, "pending-timeout", 2*time.Hour, "give up on a commit whose CI stays pending this long")
	flag.StringVar(&opt.failureWebhook, "failure-webhook", "", "URL to POST a commit this host gave up switching to")
	flag.StringVar(&opt.webhookToken, "failure-webhook-token-file", "", "file holding the failure webhook's bearer token")
	flag.StringVar(&opt.notifyURL, "notify-url", "", "ntfy topic URL carrying CI's announcements; empty polls GitHub only")
	flag.StringVar(&opt.notifyMLDSAKeys, "notify-mldsa-public-key", "", "comma-separated base64 ML-DSA-87 keys announcements may be signed with")
	flag.DurationVar(&opt.notifiedPoll, "notified-poll-interval", 6*time.Hour, "interval between ref checks while the announcement stream is healthy")
	flag.BoolVar(&opt.exitAfterSwitch, "exit-after-switch", false, "exit after a successful switch so a stable supervisor can reload the active binary")
	flag.Parse()

	mode, err := switcher.ParseMode(opt.mode)
	if err != nil {
		return err
	}
	repo, ok := strings.CutPrefix(opt.flakeRef, "github:")
	if !ok {
		return fmt.Errorf("--flake must be a github:owner/name reference, not %q", opt.flakeRef)
	}
	if opt.configuration == "" {
		return fmt.Errorf("--configuration is required")
	}
	if opt.stateDir == "" {
		return fmt.Errorf("--state-dir is required")
	}
	if opt.pollInterval <= 0 {
		return fmt.Errorf("--poll-interval must be positive")
	}
	if opt.maxAttempts < 1 {
		return fmt.Errorf("--max-attempts must be at least 1")
	}

	var verifier announce.Verifier
	if opt.notifyURL != "" {
		if opt.notifyMLDSAKeys == "" {
			return fmt.Errorf("--notify-url needs --notify-mldsa-public-key")
		}
		if verifier, err = announce.ParseMLDSAPublicKeys(opt.notifyMLDSAKeys); err != nil {
			return fmt.Errorf("--notify-mldsa-public-key: %w", err)
		}
	}

	log := slog.New(slog.NewTextHandler(os.Stderr, nil))

	store, err := state.NewStore(opt.stateDir, log)
	if err != nil {
		return err
	}

	hostname, err := os.Hostname()
	if err != nil {
		hostname = opt.configuration
	}

	client := github.New(repo, os.Getenv("GITHUB_TOKEN"))
	sw := &switcher.Exec{
		Mode:          mode,
		FlakeRef:      opt.flakeRef,
		Configuration: opt.configuration,
		LockPath:      store.LockPath(),
		Timeout:       opt.switchTimeout,
		Log:           log,
	}

	eng := engine.New(engine.Config{
		ExitAfterSwitch:      opt.exitAfterSwitch,
		Ref:                  opt.ref,
		PollInterval:         opt.pollInterval,
		NotifiedPollInterval: opt.notifiedPoll,
		MaxAttempts:          opt.maxAttempts,
		RequireCIPass:        opt.requireCIPass,
		PendingTimeout:       opt.pendingTimeout,
	}, client, sw, store, realClock{}, log)
	if opt.failureWebhook != "" {
		eng.Reporter = &report.Webhook{
			URL:           opt.failureWebhook,
			TokenFile:     opt.webhookToken,
			Host:          hostname,
			Configuration: opt.configuration,
			Mode:          string(mode),
		}
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	if opt.notifyURL != "" {
		sub := announce.NewSubscriber(opt.notifyURL, verifier, repo, opt.ref, log)
		eng.Notifier = sub
		go sub.Run(ctx)
	}

	log.Info("starting",
		"mode", string(mode),
		"configuration", opt.configuration,
		"repo", repo,
		"ref", opt.ref,
		"pollInterval", opt.pollInterval.String(),
		"authenticated", os.Getenv("GITHUB_TOKEN") != "",
		"failureWebhook", opt.failureWebhook,
		"notifyURL", opt.notifyURL,
		"statusFile", store.StatusPath(),
	)

	eng.Run(ctx)
	log.Info("stopped")
	return nil
}

// runAnnounce signs the announcement of a commit that passed CI and publishes
// it. The signing keys and the relay's token arrive in the environment, which
// is how Woodpecker hands a step its secrets.
func runAnnounce() error {
	fs := flag.NewFlagSet("announce", flag.ExitOnError)
	url := fs.String("url", "", "ntfy topic URL to publish to (required)")
	sha := fs.String("sha", "", "commit that passed CI (required)")
	narHash := fs.String("nar-hash", "", "NAR hash of the commit's source tree, which hosts pin their fetch to (required)")
	seq := fs.Int64("seq", 0, "CI pipeline number, which orders announcements (required)")
	keys := fs.String("mldsa-public-keys", "", "comma-separated base64 ML-DSA-87 keys hosts verify with; ROLLOUT_MLDSA_KEY must match one (required)")
	derivationsFile := fs.String("derivations-file", "", "file with a line per flake output: its name and the .drv CI uploaded for it; may be missing")
	fs.Parse(os.Args[2:])
	if *url == "" || *sha == "" || *narHash == "" || *seq <= 0 || *keys == "" {
		return fmt.Errorf("announce needs --url, --sha, --nar-hash, --mldsa-public-keys and a positive --seq")
	}

	key, err := announce.ParseMLDSAPrivateKey(os.Getenv("ROLLOUT_MLDSA_KEY"))
	if err != nil {
		return fmt.Errorf("ROLLOUT_MLDSA_KEY: %w", err)
	}
	wants, err := announce.ParseMLDSAPublicKeys(*keys)
	if err != nil {
		return fmt.Errorf("--mldsa-public-keys: %w", err)
	}
	if !slices.ContainsFunc(wants, func(want *mldsa.PublicKey) bool { return want.Equal(key.PublicKey()) }) {
		return fmt.Errorf("ROLLOUT_MLDSA_KEY matches none of --mldsa-public-keys; hosts would reject the announcement")
	}
	token := os.Getenv("NTFY_ROLLOUT_TOKEN")
	if token == "" {
		return fmt.Errorf("NTFY_ROLLOUT_TOKEN is empty")
	}

	derivations, err := readDerivations(*derivationsFile)
	if err != nil {
		return err
	}

	message, err := announce.Sign(key, announce.Announcement{
		Repo:        defaultRepo,
		Ref:         defaultRef,
		Sha:         *sha,
		NarHash:     *narHash,
		Seq:         *seq,
		Derivations: derivations,
	})
	if err != nil {
		return err
	}

	client := &http.Client{Timeout: 30 * time.Second}
	for attempt := 1; ; attempt++ {
		err = announce.Publish(context.Background(), client, *url, token, message)
		if err == nil {
			fmt.Printf("announced %s (seq %d) to %s\n", *sha, *seq, *url)
			return nil
		}
		if attempt == 3 {
			return fmt.Errorf("publish: %w", err)
		}
		fmt.Fprintf(os.Stderr, "publish attempt %d failed: %v\n", attempt, err)
		time.Sleep(time.Duration(attempt) * 10 * time.Second)
	}
}

// readDerivations reads the lines "name /nix/store/….drv" of path. A run that
// evaluated nothing leaves no file, and its hosts evaluate for themselves.
func readDerivations(path string) (map[string]string, error) {
	if path == "" {
		return nil, nil
	}
	raw, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	derivations := map[string]string{}
	for line := range strings.Lines(string(raw)) {
		fields := strings.Fields(line)
		if len(fields) != 2 {
			return nil, fmt.Errorf("%s: want a name and a derivation, got %q", path, line)
		}
		derivations[fields[0]] = fields[1]
	}
	return derivations, nil
}

// runKeygen makes an ML-DSA-87 signing key. The seed goes to stdout, which must
// not be a terminal, so it can be piped into the CI secret without being shown;
// the public key goes to --public-key-file.
func runKeygen() error {
	fs := flag.NewFlagSet("keygen", flag.ExitOnError)
	publicKeyFile := fs.String("public-key-file", "", "file to write the base64 public key to (required)")
	fs.Parse(os.Args[2:])
	if *publicKeyFile == "" {
		return fmt.Errorf("keygen needs --public-key-file")
	}
	if info, err := os.Stdout.Stat(); err != nil || info.Mode()&os.ModeCharDevice != 0 {
		return fmt.Errorf("refusing to write the seed to a terminal; pipe stdout into the secret store")
	}
	seed, public, err := announce.GenerateMLDSAKey()
	if err != nil {
		return err
	}
	if err := os.WriteFile(*publicKeyFile, []byte(public+"\n"), 0o644); err != nil {
		return err
	}
	_, err = fmt.Fprint(os.Stdout, seed)
	return err
}
