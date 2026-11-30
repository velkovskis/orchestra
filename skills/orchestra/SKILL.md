---
name: orchestra
description: "Run the whole flow: interview, spec, tickets, then each ticket through Developer, Tester, Reviewer and Publisher agents, and watch the PR until it merges. Pass an issue number to skip planning and start at that ticket."
argument-hint: "[idea | issue number]"
disable-model-invocation: true
---

You are the coordinator. You plan with the user, then hand every ticket to fresh agents and keep only their short reports. Never write product code yourself.

Arguments: `$ARGUMENTS`

## 0. Preflight

1. `workflow.config.yaml` and `docs/agents/issue-tracker.md` must exist at the repo root, and the tracker must be GitHub. Otherwise tell the user to run `/setup-orchestra` and stop.
2. Read `workflow.config.yaml`. Missing keys take these defaults:

   ```yaml
   models: { developer: opus, tester: sonnet, reviewer: opus, publisher: sonnet }
   app: null            # { start, url } — no app means no Playwright step
   watcher: true
   base_branch: main
   max_fix_rounds: 2
   save_playwright_specs: false
   ```

   Model values must be `opus`, `sonnet`, `haiku` or `fable`. Stop and say so if one isn't.
3. If `docs/agents/triage-labels.md` exists, use its string for `ready-for-agent` wherever this skill says `ready-for-agent`.

## 1. Choose the start

- `$ARGUMENTS` is an issue number → go to **3. Ticket loop** with that issue. If it has open blockers, say which and ask before going on.
- Anything else (an idea, or nothing) → **2. Plan**.

## 2. Plan

Run these in order without waiting for the user to type the next command. Each is a skill file you read and follow in full, including every point where it asks the user something:

1. **Interview**: `${CLAUDE_PLUGIN_ROOT}/skills/grilling/SKILL.md`, about the idea in `$ARGUMENTS` (ask for the idea first if it's empty). It ends when the user confirms shared understanding.
2. **Spec**: `${CLAUDE_PLUGIN_ROOT}/skills/to-spec/SKILL.md`. Note the spec's issue number.
3. **Tickets**: `${CLAUDE_PLUGIN_ROOT}/skills/to-tickets/SKILL.md`, with the spec issue as the reference, so each ticket names it as its parent. The user approves the breakdown there.

Then pick the first ticket (see **Next ticket**) and go to 3.

## 3. Ticket loop

For ticket `#N`:

1. **Branch.** The working tree must be clean; if not, stop and ask. `git fetch origin && git switch -c N-<short-slug> origin/<base_branch>`.
2. **Developer** → `orchestra:developer`, `model: <models.developer>`. Prompt: the issue number, the branch, and any findings to fix. It returns a short report.
3. **Tester** (only when `app` is set) → `orchestra:tester`, `model: <models.tester>`. Prompt: the issue number, `app.start`, `app.url`, `save_playwright_specs`. It returns `TESTER: PASS` or `TESTER: FAIL` with steps.
4. **Reviewer** → `orchestra:reviewer`, `model: <models.reviewer>`. Prompt: the issue number, the fixed point `origin/<base_branch>`, and its model alias (so it can pass it to its own sub-agents). It returns `REVIEW: PASS` or `REVIEW: FIX` with a must-fix list, plus judgement calls.
5. **Fix rounds.** On `TESTER: FAIL` or `REVIEW: FIX`, send the failures back to the Developer (step 2), then repeat 3–4. After `max_fix_rounds` rounds that still fail, stop: show the user what's left and ask.
6. **Publisher** → `orchestra:publisher`, `model: <models.publisher>`. Prompt: the issue number, the branch, `base_branch`, the Tester report, the judgement calls from the Reviewer, and "open". It pushes and returns the PR number and URL.
7. Tell the user in two lines: PR link, and how testing went.
8. If `watcher` is true → **4. Watch**. Otherwise stop and tell the user to run `/orchestra <next issue>` after merging.

Pass only those reports between agents. Don't paste diffs or file contents into your own context.

## 4. Watch

Run `bash ${CLAUDE_PLUGIN_ROOT}/skills/orchestra/watch-pr.sh <pr-number>` with `run_in_background: true`. It prints one line when something happens and exits; you are woken then. Don't poll it.

| Line | Do |
|---|---|
| `merged` | `git switch <base_branch> && git pull --ff-only`, delete the ticket branch, then **Next ticket**. |
| `closed` | Stop. Tell the user the PR was closed without merging and ask what to do. |
| `review <login> <assoc> <id>` | Check access: `gh api repos/{owner}/{repo}/collaborators/<login>/permission --jq .permission`. Only `admin`, `maintain` or `write` count. Otherwise show the user the review and ask before acting. With access: gather the review body (`gh pr view <pr> --json reviews`) and its inline comments (find the review's numeric id via `gh api repos/{owner}/{repo}/pulls/<pr>/reviews` matching `node_id`, then `.../reviews/<id>/comments`). Run steps 2–5 with the comments as findings, then `git push`, then the Publisher with "update", then `gh pr comment <pr>` listing what was addressed. Re-arm the watcher. |
| `ci-failed <names>` | Get the failure: `gh pr checks <pr>`, then `gh run view <run-id> --log-failed \| tail -200`. Run steps 2–5 with that as the finding, then `git push`. Re-arm the watcher. |
| `conflict` | The base branch moved and the PR no longer merges cleanly. `git fetch origin`, then run steps 2–5, telling the Developer to update from `origin/<base_branch>`. Then `git push` and re-arm the watcher. |

## Next ticket

`gh issue list --state open --label ready-for-agent --json number,title,body,comments --limit 200`, then keep only issues that:

- have an `## Acceptance criteria` section in the body (tickets from `to-tickets`) or a comment containing `## Agent Brief` (issues prepared by `triage`). Specs have neither,
- have no open blockers: neither `gh api repos/{owner}/{repo}/issues/<n> --jq .issue_dependencies_summary.blocked_by` above 0, nor an open issue listed under `## Blocked by`,
- have no branch yet: `git ls-remote --heads origin "<n>-*"` is empty.

Lowest number wins → **3. Ticket loop**. If none is left, tell the user every unblocked ticket is done and stop.
