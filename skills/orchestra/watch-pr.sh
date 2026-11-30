#!/usr/bin/env bash
# Waits until something happens on a pull request, prints one line, exits.
#   merged
#   closed
#   review <login> <OWNER|MEMBER|COLLABORATOR|CONTRIBUTOR|NONE|...> <review-id>
#   ci-failed <check names, comma separated>
#   conflict
#   error <reason>   (jq missing, or gh failing 5 polls in a row: expired auth, no network)
# Usage: watch-pr.sh <pr-number> [poll-seconds]
# ponytail: polling, not webhooks; up to one interval of delay.
set -u
pr="$1"; every="${2:-60}"

command -v jq >/dev/null || { echo "error jq is not installed"; exit 1; }
errf=$(mktemp); trap 'rm -f "$errf"' EXIT
fails=0

# Sets $json. Rides out a blip; reports a lasting failure instead of sleeping on it forever.
fetch() {
  if json=$(gh pr view "$pr" --json state,mergeable,reviews,statusCheckRollup 2>"$errf") \
     && jq -e . >/dev/null 2>&1 <<<"$json"; then
    fails=0; return 0
  fi
  fails=$((fails + 1))
  if [ "$fails" -ge 5 ]; then
    msg=$(tail -1 "$errf"); echo "error ${msg:-gh returned no data}"; exit 1
  fi
  return 1
}

# Reviews already on the PR when we start are not news.
until fetch; do sleep "$every"; done
seen=$(jq -r '[.reviews[].id] | join(" ")' <<<"$json")

while true; do
  if fetch; then
    echo "$json" | jq -r --arg seen " $seen " '
      if .state == "MERGED" then "merged"
      elif .state == "CLOSED" then "closed"
      else
        ( [ .reviews[]
            | .id as $id | select($seen | contains(" " + $id + " ") | not)
            | select(.state != "APPROVED" or (.body | length) > 0)
            | select(.state != "PENDING") ] | first ) as $r
        | ( [ .statusCheckRollup[]?
              | select(.conclusion == "FAILURE" or .conclusion == "TIMED_OUT"
                       or .conclusion == "ACTION_REQUIRED"
                       or .state == "FAILURE" or .state == "ERROR")
              | (.name // .context) ] ) as $failed
        | if $r then "review \($r.author.login) \($r.authorAssociation) \($r.id)"
          elif ($failed | length) > 0 then "ci-failed \($failed | join(","))"
          elif .mergeable == "CONFLICTING" then "conflict"
          else empty end
      end' | grep . && exit 0
  fi
  sleep "$every"
done
