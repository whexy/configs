package report

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"dotfiles-upgraded/internal/state"
)

func TestReportSendsTokenAndPayload(t *testing.T) {
	var auth string
	var body map[string]any
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		auth = r.Header.Get("Authorization")
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Error(err)
		}
	}))
	defer server.Close()

	tokenFile := filepath.Join(t.TempDir(), "token")
	if err := os.WriteFile(tokenFile, []byte("s3cret\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	w := &Webhook{URL: server.URL, TokenFile: tokenFile, Host: "mac", Configuration: "sheridan", Mode: "darwin"}
	err := w.Report(context.Background(), state.Failure{Sha: "abc", Attempts: 3, Error: "boom", Output: []string{"line"}})
	if err != nil {
		t.Fatal(err)
	}
	if auth != "Bearer s3cret" {
		t.Fatalf("Authorization = %q", auth)
	}
	// The names n8n/failure-report.json reads.
	want := map[string]any{
		"host": "mac", "configuration": "sheridan", "mode": "darwin", "sha": "abc",
		"attempts": 3.0, "error": "boom", "output": []any{"line"}, "failedAt": "0001-01-01T00:00:00Z",
	}
	if !reflect.DeepEqual(body, want) {
		t.Fatalf("payload = %v, want %v", body, want)
	}
}

func TestReportStatusHandling(t *testing.T) {
	for status, wantPermanent := range map[int]bool{
		http.StatusBadRequest:          true,
		http.StatusUnprocessableEntity: true,
		http.StatusUnauthorized:        false,
		http.StatusNotFound:            false,
		http.StatusInternalServerError: false,
	} {
		server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(status)
		}))
		err := (&Webhook{URL: server.URL}).Report(context.Background(), state.Failure{})
		server.Close()
		if err == nil {
			t.Fatalf("HTTP %d: no error", status)
		}
		var rejected *RejectedError
		if errors.As(err, &rejected) != wantPermanent {
			t.Fatalf("HTTP %d: permanent = %v, want %v", status, !wantPermanent, wantPermanent)
		}
	}
}

func TestMissingTokenIsRetried(t *testing.T) {
	w := &Webhook{URL: "http://127.0.0.1:1", TokenFile: filepath.Join(t.TempDir(), "absent")}
	err := w.Report(context.Background(), state.Failure{})
	var rejected *RejectedError
	if !errors.Is(err, os.ErrNotExist) || errors.As(err, &rejected) {
		t.Fatalf("err = %v, want a retryable missing file", err)
	}
}
