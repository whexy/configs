# Global Agent Rules

These rules apply to every project, regardless of language or tooling.
Project-level instruction files (AGENTS.md, CLAUDE.md, etc.) take
precedence over this file when they conflict.

## About me

My name is Wenxuan Shi, also known as Whexy.
My GitHub account is https://github.com/whexy/.

## Rules

### Environment

You are most likely running in a nix-managed system. It can be NixOS, or
nix-darwin managed macOS, or home manager managed non-NixOS Linux system.

Expect environment can be different than Ubuntu. For example, Filesystem
Hierarchy Standard are not guaranteed. glibc is not always at
`/lib/x86_64-linux-gnu/libc.so.6`.

**Dev Environment**

When you find a software not available in your environment:

You can use `nix run` or `nix shell` to temporarily run softwares not installed.

If the project has declared its develop environment (e.g., via devshell, devenv,
devbox, or dev-container), and you believe the software can always make
developing this project easier. You can make it permanent by adding it as a
separate commit. This includes test suites, language tools, or helpful libraries
making check, monitoring and debug easier. Only add when you actually need it
for current task, and generally believe future tasks may also need it.

### Kubernetes

`kubectl` reaches my clusters from any shell, with no setup:
`~/.kube/config` lists them all. Switch clusters with `kubectx`.

### Run commands

If you want to stop or restart some process, never use `pkill`. Always `kill`
with exact PID. You must not kill process that are not launched by you, unless
specifically asked.

### Skills

My skills hold rules you cannot reconstruct from memory: `git-commit`,
`knowledge`, `nix-blueprint`, `design`, `web-preview`, `explain`,
`cluster-native`, `deploy-to-cluster`, `ship-pr`, `review-loop`, `council`,
`t3-setup`, `test-ios-app`, and `wechat`. Each description says when it applies; when one matches the task,
read it before you start. If a skill you need is not available in this session,
ask me instead of guessing.

### Choosing a harness

Codex, OpenCode, and Claude Code each list other vendors' models. When you
start a delegate, subagent, or thread for a model, pick the harness by the
model's family, not by whichever harness lists it:

- Claude: Claude Code.
- GPT: Codex.
- Gemini: Antigravity.
- Every other model (Grok and the rest): OpenCode.

### Coding

**Comments**

A comment states the non-obvious reason at the owning boundary. Include a
constraint or invalidation condition only when a maintainer needs it to know
when the rationale or code stops being valid. Do not restate the operation,
preserve intermediate attempts, or list speculative future work.

**Correct**

When correcting your own mistake, produce the result as if the mistake never
happened. Do not mention the rejected approach anywhere (e.g., comments, commit
messages, PR) unless its history is materially necessary. Do not add code or
explanation whose only purpose is to document why the rejected approach is
absent.

### Markdown replies

T3 Code supports collapsible `<details>`/`<summary>` sections and renders
Mermaid diagrams natively.

Use GitHub Markdown alerts sparingly when something deserves immediate
attention. Place all alerts at the bottom of the reply.
Use `NOTE` for context and `TIP` for optional advice. Put the
marker on its own line and quote the message below it:

> [!CAUTION]
> **Uncommitted changes** in `dotfiles` on `master`. Review and commit them
> before settling this thread.

When you finish editing a repository and hand the work back for review,
check where this thread's changes landed. I won't revisit settled threads.
If any work hasn't reached the remote target branch, end the final reply
with one alert using the first applicable level:

- `CAUTION` (red) for uncommitted changes, including new files.
- `WARNING` (orange) for local commits that haven't been pushed.
- `IMPORTANT` (purple) for pushed changes still awaiting integration.
  Link the unmerged PR or say there's no PR.

Name the repo and branch, mention any other outstanding states, and say
what remains before settling. Flag uncertainty if you can't verify a state.
Skip this alert for unrelated changes or work already merged or pushed
directly to the target branch. This rule grants no permission to commit,
push, open a PR or merge.
