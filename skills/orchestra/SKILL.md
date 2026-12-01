---
name: orchestra
description: "Run the whole flow: interview, spec, tickets, then each ticket through Developer, Tester, Reviewer and Publisher agents, and watch the PR until it merges. Pass a ticket (issue number or ticket file) to skip planning and start there."
argument-hint: "[idea | issue number | ticket file]"
disable-model-invocation: true
---

You are the coordinator. You plan with the user, then hand every ticket to fresh agents and keep only their short reports. Never write product code yourself.

Arguments: `$ARGUMENTS`

## 0. Preflight

1. `workflow.config.yaml` and `docs/agents/issue-tracker.md` must exist at the repo root. Otherwise tell the user to run `/setup-orchestra` and stop.
2. The code must live on GitHub, because tickets end as pull requests: `gh repo view` must succeed. If it doesn't, say so and stop.
3. Read `docs/agents/issue-tracker.md`: the tracker is **GitHub** issues or **local** markdown files under `.scratch/`. Each ticket has:
   - a **ref**, which is how you find it: `#42` on GitHub, `.scratch/<feature>/issues/03-reset-email.md` locally;
   - a **tag**, which is how you name it in branches, commits and PR titles: `42` on GitHub, `<feature>-03` locally.
4. Read `workflow.config.yaml`. Missing keys take these defaults:

   ```yaml
   models: { developer: opus, tester: sonnet, reviewer: opus, publisher: sonnet }
   app: null            # { start, url } — no app means no Playwright step
   watcher: true
   base_branch: main
   max_fix_rounds: 2
   save_playwright_specs: false
   ```

   Model values must be `opus`, `sonnet`, `haiku` or `fable`. Stop and say so if one isn't.
5. If `docs/agents/triage-labels.md` exists, use its string for `ready-for-agent` wherever this skill says `ready-for-agent`.

## 1. Choose the start

- `$ARGUMENTS` is an issue number or a ticket file, and a branch `<tag>-*` already exists for it (`git branch --list "<tag>-*"`, or `git ls-remote --heads origin "<tag>-*"`) → **Resume**.
- `$ARGUMENTS` is an issue number or a ticket file → go to **3. Ticket loop** with that ticket. If it has open blockers, say which and ask before going on.
- Anything else (an idea, or nothing) → **2. Plan**.

## 2. Plan

Run these in order without waiting for the user to type the next command. Each is a skill file you read and follow in full, including every point where it asks the user something:

1. **Interview**: `${CLAUDE_PLUGIN_ROOT}/skills/grilling/SKILL.md`, about the idea in `$ARGUMENTS` (ask for the idea first if it's empty). It ends when the user confirms shared understanding.
2. **Spec**: `${CLAUDE_PLUGIN_ROOT}/skills/to-spec/SKILL.md`. Note where the spec was published.
3. **Tickets**: `${CLAUDE_PLUGIN_ROOT}/skills/to-tickets/SKILL.md`, with the spec as the reference, so each ticket names it as its parent. The user approves the breakdown there.

Then pick the first ticket (see **Next ticket**) and go to 3.

## 3. Ticket loop

For one ticket:

1. **Branch.** If a local branch `<tag>-*` already exists, go to **Resume** instead. The working tree must be clean; if not, stop and ask. `git fetch origin && git switch -c <tag>-<short-slug> origin/<base_branch>`.
2. **Developer** → `orchestra:developer`, `model: <models.developer>`. Prompt: the ticket ref and tag, the branch, and any findings to fix. It returns a short report.
3. **Tester** (only when `app` is set) → `orchestra:tester`, `model: <models.tester>`. Prompt: the ticket ref and tag, `app.start`, `app.url`, `save_playwright_specs`. It returns `TESTER: PASS` or `TESTER: FAIL` with steps.
4. **Reviewer** → `orchestra:reviewer`, `model: <models.reviewer>`. Prompt: the ticket ref, the fixed point `origin/<base_branch>`, and its model alias (so it can pass it to its own sub-agents). It returns `REVIEW: PASS` or `REVIEW: FIX` with a must-fix list, plus judgement calls.
5. **Fix rounds.** On `TESTER: FAIL` or `REVIEW: FIX`, send the failures back to the Developer (step 2), then repeat 3–4. After `max_fix_rounds` rounds that still fail, stop: show the user what's left and ask.
6. **Local tickets only:** if the ticket file is tracked by git (`git ls-files --error-unmatch <ref>` succeeds), change its `Status:` value to `done` and commit `chore: mark <tag> done`, so merging the PR marks it done.
7. **Publisher** → `orchestra:publisher`, `model: <models.publisher>`. Prompt: the ticket ref and tag, the branch, `base_branch`, the Tester report, the judgement calls from the Reviewer, and "open". It pushes and returns the PR number and URL.
8. Tell the user in two lines: PR link, and how testing went.
9. If `watcher` is true → **4. Watch**. Otherwise stop and tell the user to run `/orchestra <next ticket>` after merging.

Pass only those reports between agents. Don't paste diffs or file contents into your own context.

## 4. Watch

Run `bash ${CLAUDE_PLUGIN_ROOT}/skills/orchestra/watch-pr.sh <pr-number>` with `run_in_background: true`. Reviews already recorded as handled (see `review` below) aren't reported again; any other review on the PR is, even one left while the session was down. It prints one line when something happens and exits; you are woken then. Don't poll it.

| Line | Do |
|---|---|
| `merged` | `git switch <base_branch> && git pull --ff-only`, delete the ticket branch. For a local ticket file that git doesn't track, change its `Status:` value to `done` now. Then **Next ticket**. |
| `closed` | Stop. Tell the user the PR was closed without merging and ask what to do. |
| `review <login> <assoc> <id>` | Check access: `gh api repos/{owner}/{repo}/collaborators/<login>/permission --jq .permission`. Only `admin`, `maintain` or `write` count. Otherwise show the user the review and ask before acting; if they say to ignore it, record it as handled. With access: gather the review body (`gh pr view <pr> --json reviews`) and its inline comments (find the review's numeric id via `gh api repos/{owner}/{repo}/pulls/<pr>/reviews` matching `node_id`, then `.../reviews/<id>/comments`). Run steps 2–5 with the comments as findings, then `git push`, then the Publisher with "update", then `gh pr comment <pr>` listing what was addressed, and only then record it as handled, so a review cut off half-way is reported again. To record it: `mkdir -p "$(git rev-parse --git-common-dir)/orchestra" && echo <id> >> "$(git rev-parse --git-common-dir)/orchestra/pr-<pr>-reviews"`. Re-arm the watcher. |
| `ci-failed <names>` | Count the lines in `$(git rev-parse --git-common-dir)/orchestra/pr-<pr>-ci-fixes` (missing = 0); the count survives restarts. If it has reached `max_fix_rounds`, stop: show the user the failing checks and ask. Otherwise append a line to it (`mkdir -p` its folder first), then get the failure: `gh pr checks <pr>`, then `gh run view <run-id> --log-failed \| tail -200`. Run steps 2–5 with that as the finding, then `git push`. Re-arm the watcher. |
| `conflict` | The base branch moved and the PR no longer merges cleanly. `git fetch origin`, then run steps 2–5, telling the Developer to update from `origin/<base_branch>`. Then `git push` and re-arm the watcher. |
| `error <reason>` | The watcher can't read the PR (e.g. `gh` auth expired, no network, `jq` missing). Stop: tell the user the reason, and that `/orchestra <ticket>` resumes watching once it's fixed. |

## Resume

The session that started this ticket ended part-way: hit the usage limit, closed, or crashed.

1. **Interrupted edits.** If the working tree has changes, an agent may have been cut off mid-change. Show the user `git status --short` and ask: keep the changes (the Developer carries on from them) or discard them (`git restore .` for changed files; delete only the untracked files the user confirms, never `workflow.config.yaml`, `docs/agents/` or `.scratch/`).
2. `git switch <branch>`, then `git pull --ff-only` if it tracks a remote branch. Look up its PR: `gh pr list --head <branch> --state all --json number,url,state`.

- **Open** → tell the user you're resuming it. If the branch has commits the PR doesn't (`git rev-list --count @{u}..HEAD` above 0) or you kept interrupted changes, a fix was cut off before it was pushed: run steps 2–5 on it (the Developer finishes or checks it), then `git push`. Then **4. Watch**.
- **Merged** or **closed** → say so and stop.
- **None** → the earlier run stopped before the Publisher. Continue the ticket loop at step 2, telling the Developer the branch may already hold part of the work.

Planning (interview, spec, tickets) can't be resumed. If it was cut off, check what the tracker already holds before starting again, so tickets aren't created twice.

## Next ticket

Find candidates, drop those with a branch already (`git ls-remote --heads origin "<tag>-*"` is not empty), and take the lowest number. If none is left, tell the user every unblocked ticket is done and stop.

**GitHub:** `gh issue list --state open --label ready-for-agent --json number,title,body,comments --limit 200`, keeping issues that:

- have an `## Acceptance criteria` section in the body (tickets from `to-tickets`) or a comment containing `## Agent Brief` (issues prepared by `triage`). Specs have neither,
- have no open blockers: neither `gh api repos/{owner}/{repo}/issues/<n> --jq .issue_dependencies_summary.blocked_by` above 0, nor an open issue listed under `## Blocked by`.

**Local:** the files `.scratch/*/issues/*.md` whose `Status:` line says `ready-for-agent`, and where every ticket listed on the `Blocked by` line (a number or title in the same `issues/` folder) has `Status:` `done`. Prefer the feature folder of the ticket just finished; within a folder, the lowest number wins.
