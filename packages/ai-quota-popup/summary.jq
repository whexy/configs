# Summarize one provider's quota into a status-bar pill record.
#
#   jq -c -f summary.jq --arg provider codex [--arg accent green] ai-quota.json
#
# `accent` names the provider's brand accent (shared.nix), which tags each
# window's `color`; renderers that ignore colors may leave it out.
#
# Emits {present: false} when the provider has no account with a quota or an
# error to show, else {present, state, remaining, columns, accounts}:
#   - `state` is ok, warning, critical, or error when no account has a usable
#     coding window; `remaining` is absent then;
#   - `columns` aligns up to three windows per account for compact renderers,
#     with null for missing slots;
#   - `accounts` lists every coding window and the account's metadata.
#
# Pill semantics ("can I keep working with confidence?"):
#   - an account's constraint is its most-exhausted CODING window (codex's
#     separate code-review pool never blocks normal work and is excluded);
#   - the pill shows the best account's constraint, because burning one
#     account to zero costs nothing while another still has headroom.

def window_span:
  (.duration_seconds // 0) as $duration
  | if $duration > 0 then $duration
  elif .label == "daily" then 86400
  elif (.label | test("^weekly($| )"; "i")) then 604800
  elif .label == "monthly" then 2592000
  elif (.label | test("^[0-9]+-minute$")) then
    (.label | capture("^(?<n>[0-9]+)-minute$").n | tonumber) * 60
  elif (.label | test("^[0-9]+-hour$")) then
    (.label | capture("^(?<n>[0-9]+)-hour$").n | tonumber) * 3600
  elif (.label | test("^[0-9]+-day$")) then
    (.label | capture("^(?<n>[0-9]+)-day$").n | tonumber) * 86400
  elif (.label | test("^[0-9]+-week$")) then
    (.label | capture("^(?<n>[0-9]+)-week$").n | tonumber) * 604800
  else 999999999
  end;

def remaining:
  (100 - (.percent // 0))
  | if . < 0 then 0 elif . > 100 then 100 else . end;

def state:
  if . <= 20 then "critical"
  elif . <= 50 then "warning"
  else "ok"
  end;

def window_color($accent):
  window_span as $span
  | $accent + (if $span >= 2592000 then "Faint" elif $span >= 604800 then "Dim" else "" end);

# Coding-quota meters only; the review pool is displayed but never binds.
def coding:
  [.meters[] | select((.label | ascii_downcase) | startswith("review") | not)];

# The API names Grok by its CLIProxyAPI provider ID.
def matches_provider($target):
  .provider == $target or ($target == "grok" and .provider == "xai");

([.providers[] | select(matches_provider($provider))] | .[0] // {accounts: []})
# An account without meters and without an error (OpenCode's free plan) has no
# quota to show; keeping it would cost the pill an empty column.
| .accounts |= map(select(.error != null or (.meters | length > 0)))
| if .accounts == [] then
    { present: false }
  else
    (.accounts | sort_by(.id // .name)) as $accounts
    | ($ARGS.named.accent // "gray") as $accent
    | ([$accounts[] | coding[]] | unique_by(.label) | sort_by(window_span, .label) | .[:3] | map(.label)) as $windows
    | [$accounts[] | . as $account | {
        meters: [$windows[] | . as $window
          | ([$account | coding[] | select(.label == $window)] | .[0])
          | if . == null or $account.error != null then null
            else {remaining: remaining, color: window_color($accent)} end]
      }] as $columns
    | [$accounts[] | {name, plan, subtitle, error, observed_at} + {
        meters: (if .error != null then [] else
          [coding | sort_by(window_span, .label)[]
            | {label, percent, reset_at, duration_seconds}]
        end)
      }] as $detail_accounts
    | ([$accounts[] | select(.error == null) | coding
        | select(length > 0) | map(remaining) | min] | max) as $remaining
    | {present: true, columns: $columns, accounts: $detail_accounts}
      + if $remaining == null then {state: "error"}
        else {state: ($remaining | state), remaining: $remaining} end
  end
