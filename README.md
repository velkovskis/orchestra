# Orchestra

A Claude Code plugin that takes a feature from idea to merged PRs, one ticket at a time.

```
/orchestra add password reset
  interview → spec (GitHub issue) → tickets (GitHub issues, you approve the split)
  for each ticket, in fresh agents:
    Developer (test-first) → Tester (clicks the app with Playwright) → Reviewer
    → Publisher opens a PR with a call-flow diagram
  watcher: merged → next ticket · review → fix · CI failed → fix
           conflict with main → merge main in and resolve · closed → ask
```

`/orchestra 42` skips planning and starts the ticket loop at issue #42.

Issues you prepare with `/orchestra:triage` (labelled `ready-for-agent`, with an agent brief) are picked up by the loop too.

## Install

```
/plugin marketplace add ~/Desktop/folder/orchestra
/plugin install orchestra@orchestra
```

Needs `gh` (authenticated), `jq` and Node (for the bundled Playwright MCP server).

## Set up a repo

Run `/setup-orchestra` once per repo. It records the issue tracker, triage labels and domain-doc layout under `docs/agents/`, and writes `workflow.config.yaml`:

```yaml
models:            # opus | sonnet | haiku | fable
  developer: opus
  tester: sonnet
  reviewer: opus
  publisher: sonnet
app:               # remove if there's no UI to click
  start: "npm run dev"
  url: "http://localhost:3000"
base_branch: main
watcher: true
max_fix_rounds: 2
save_playwright_specs: false
```

Change an agent's model by editing `models`.

## Pull requests

- Title: `feat(auth): add password reset (#42)`
- Body: Summary · Closes #n · Changes · Diagram · How it was tested · Notes (or the repo's own PR template)
- Diagram: a mermaid flowchart of the functions the change touches, from the entry point down, grouped by file and coloured new / changed / removed.

## The watcher

`skills/orchestra/watch-pr.sh` polls the PR with `gh` every 60 seconds in the background, so it uses no tokens while waiting. It runs only while the Claude Code session is open. Reviews are acted on automatically only from people with write access to the repo. Test it with `bash skills/orchestra/watch-pr.test.sh`.

## Licences

Several skills in `skills/` are third-party, used under the MIT licence in `THIRD_PARTY_LICENSES/`.
