# Repository

If the project is not on GitHub yet, create it private and push the current
default branch. The ruleset comes later, because it blocks direct pushes.

```sh
gh repo create whexy/<name> --private --source . --push
gh repo edit whexy/<name> \
  --enable-rebase-merge --enable-squash-merge=false --enable-merge-commit=false \
  --delete-branch-on-merge --enable-auto-merge --enable-wiki=false
```

PRs merge by rebase only. Every commit on a PR branch lands on the default
branch, and release-please reads each one, so every commit title must follow
`type(scope): description`.

Once Woodpecker has activated the repo ([ci.md](ci.md)), add the ruleset:

```sh
gh api repos/whexy/<name>/rulesets --method POST --input <this skill's directory>/templates/github/ruleset.json
```

The ruleset makes PRs the only way in. It allows rebase merges only and
requires `ci/woodpecker/pr/woodpecker` on a branch that is up to date with
the base. Woodpecker names that check after the event and the workflow file,
so keep the pipeline in one `.woodpecker.yaml`.

Never relax the strict up-to-date check; the comment above `when:` in
`.woodpecker.yaml` says why.
