#!/usr/bin/env bash
# Runs watch-pr.sh against a fake `gh` that serves canned PR states in order.
# Usage: bash watch-pr.test.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

open='{"state":"OPEN","reviews":[{"id":"R1","state":"COMMENTED","body":"old","author":{"login":"a"},"authorAssociation":"OWNER"}],"statusCheckRollup":[{"name":"ci","status":"IN_PROGRESS","conclusion":""}]}'
approved='{"state":"OPEN","reviews":[{"id":"R1","state":"COMMENTED","body":"old","author":{"login":"a"},"authorAssociation":"OWNER"},{"id":"R2","state":"APPROVED","body":"","author":{"login":"b"},"authorAssociation":"MEMBER"}],"statusCheckRollup":[]}'
review='{"state":"OPEN","reviews":[{"id":"R1","state":"COMMENTED","body":"old","author":{"login":"a"},"authorAssociation":"OWNER"},{"id":"R3","state":"CHANGES_REQUESTED","body":"fix","author":{"login":"c"},"authorAssociation":"COLLABORATOR"}],"statusCheckRollup":[]}'
failed='{"state":"OPEN","reviews":[],"statusCheckRollup":[{"name":"build","status":"COMPLETED","conclusion":"FAILURE"},{"context":"lint","state":"ERROR"},{"name":"ok","conclusion":"SUCCESS"}]}'
merged='{"state":"MERGED","reviews":[],"statusCheckRollup":[]}'
closed='{"state":"CLOSED","reviews":[],"statusCheckRollup":[]}'
unknown='{"state":"OPEN","mergeable":"UNKNOWN","reviews":[],"statusCheckRollup":[]}'
conflict='{"state":"OPEN","mergeable":"CONFLICTING","reviews":[],"statusCheckRollup":[]}'

# $1.. = responses in order; the last one repeats. Review R1 counts as handled unless $handled says otherwise.
handled=R1
run() {
  printf '%s\n' "$@" > "$tmp/responses"; echo 0 > "$tmp/n"
  printf '%s\n' $handled > "$tmp/handled"
  cat > "$tmp/gh" <<EOF
#!/usr/bin/env bash
n=\$(cat "$tmp/n"); echo \$((n+1)) > "$tmp/n"
total=\$(wc -l < "$tmp/responses")
line=\$(( n+1 > total ? total : n+1 ))
r=\$(sed -n "\${line}p" "$tmp/responses")
if [ "\$r" = FAIL ]; then echo "HTTP 401: Bad credentials" >&2; exit 1; fi
echo "\$r"
EOF
  chmod +x "$tmp/gh"
  PATH="$tmp:$PATH" perl -e 'alarm 3; exec @ARGV' bash "$here/watch-pr.sh" 7 0 "$tmp/handled"
}

fail=0
check() { if [ "$1" == "$2" ]; then echo "ok   $3"; else echo "FAIL $3: got '$1' want '$2'"; fail=1; fi; }

check "$(run "$open" "$open" "$merged")" "merged" "merged after waiting"
check "$(run "$open" "$closed")" "closed" "closed without merge"
check "$(run "$open" "$open" "$review")" "review c COLLABORATOR R3" "new review, handled one ignored"
handled=""
check "$(run "$open" "$merged")" "review a OWNER R1" "unhandled review from before a restart is reported"
handled=R1
check "$(run "$open" "$approved" "$merged")" "merged" "bare approval is not an event"
check "$(run "$open" "$failed")" "ci-failed build,lint" "failed checks named"
check "$(run "$open" "$unknown" "$conflict")" "conflict" "conflict with base, unknown ignored"
check "$(run "$open" "$open" "$open" "$open")" "" "nothing happens: keeps waiting"
check "$(run "$open" FAIL FAIL "$merged")" "merged" "gh blip is ridden out"
check "$(run FAIL FAIL "$open" "$merged")" "merged" "gh blip on first fetch is ridden out"
check "$(run "$open" FAIL)" "error HTTP 401: Bad credentials" "lasting gh failure is reported"
exit $fail
