#!/usr/bin/env bash
# Waits until something happens on a pull request, prints one line, exits.
#   merged
#   closed
#   review <login> <OWNER|MEMBER|COLLABORATOR|CONTRIBUTOR|NONE|...> <review-id>
#   ci-failed <check names, comma separated>
#   conflict
# Usage: watch-pr.sh <pr-number> [poll-seconds]
# ponytail: polling, not webhooks; up to one interval of delay.
set -u
pr="$1"; every="${2:-60}"

fetch() { gh pr view "$pr" --json state,mergeable,reviews,statusCheckRollup 2>/dev/null; }

# Reviews already on the PR when we start are not news.
until seen=$(fetch | jq -r '[.reviews[].id] | join(" ")'); do sleep "$every"; done

while true; do
  if json=$(fetch); then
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
