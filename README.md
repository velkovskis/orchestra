# Orchestra

A Claude Code plugin that takes a feature from idea to merged PRs, one ticket at a time.

```
/orchestra add password reset
  interview → spec → tickets (GitHub issues or local files; you approve the split)
  for each ticket, in fresh agents:
    Developer (test-first) → Tester (clicks the app with Playwright) → Reviewer
    → Publisher opens a PR with a call-flow diagram
  watcher: merged → next ticket · review → fix · CI failed → fix
           conflict with main → merge main in and resolve · closed → ask
```

`/orchestra 42` skips planning and starts the ticket loop at issue #42 (or pass a ticket file, e.g. `/orchestra .scratch/password-reset/issues/03-reset-email.md`).

Tickets can live in GitHub Issues or as local markdown files under `.scratch/`; you choose in setup. Either way the code must be on GitHub, because every ticket ends as a pull request.

Issues you prepare with `/orchestra:triage` (labelled `ready-for-agent`, with an agent brief) are picked up by the loop too.

## Install

```
/plugin marketplace add velkovskis/orchestra
/plugin install orchestra@orchestra
```

Needs `gh` (authenticated), `jq` and Node (for the bundled Playwright MCP server).

## Set up a repo

Run `/setup-orchestra` once per repo. It records the issue tracker, triage labels and domain-doc layout under `docs/agents/`, and writes `workflow.config.yaml` at the repo root: each agent's model, how to start the app for Playwright, the base branch, and the watcher and fix-round settings. Every key is commented in the file. Change an agent's model by editing `models`.

## Worktrees

Each `/orchestra` run works in its own git worktree under `.claude/worktrees/`, starting from `origin/<base_branch>`, so your own checkout is left alone and two runs (two features) can go side by side, each in its own Claude Code session. Config and local tickets that git doesn't track are symlinked in from your checkout, along with any files listed under `worktree_links` in `workflow.config.yaml` (such as `.env`), so the app starts there as it does for you. The worktree is removed when the run's last ticket is done. Two runs that both set `app` will fight over its port.

## Pull requests

- Title: `feat(auth): add password reset (#42)`
- Body: Summary · Closes #n · Changes · Diagram · How it was tested · Notes (or the repo's own PR template)
- Diagram: a mermaid flowchart of the functions the change touches, from the entry point down, grouped by file and coloured new / changed / removed.

## The watcher

`skills/orchestra/watch-pr.sh` polls the PR with `gh` every 60 seconds in the background, so it uses no tokens while waiting. It runs only while the Claude Code session is open. If the session stops (closed, or you hit the usage limit), run `/orchestra <ticket>` once you can: it goes back into the ticket's worktree, asks what to do with any half-finished edits, pushes a fix that was committed but not pushed, and watches the PR again. Reviews it has handled are recorded under `.git/orchestra/`, so a review left while the session was down is still picked up. The CI-fix count is kept there too, so a restart doesn't reset it. If `gh` keeps failing (expired auth, no network) it stops and says why instead of waiting forever. Reviews are acted on automatically only from people with write access to the repo. Test it with `bash skills/orchestra/watch-pr.test.sh`.

## Licences

Orchestra is MIT-licensed (see `LICENSE`). Several skills in `skills/` are third-party, used under the MIT licence in `THIRD_PARTY_LICENSES/`.
