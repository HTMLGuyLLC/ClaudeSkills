#!/usr/bin/env bash
# Watches pull requests into the given branches and exits as soon as one changes:
# a new PR, a new push, a new reply, or a merge or close. Read-only.
# The first run saves a baseline and exits, so the caller can review what's already open.
# Skips bots and PRs opened by the signed-in gh account (its own work isn't self-reviewed).
#
# Usage: watch.sh --state <dir> --bases <b1,b2,...> [--once] <owner/repo>...
#   --once  check one time and exit, printing "no changes" when nothing moved
# Output lines: "NEW <repo#n> ...", "CHANGED <repo#n> ...: <what>", "baseline: <n> PRs", "no changes".
# Exit codes: 0 done, 1 gh kept failing, 2 bad arguments, 3 ran MAX_HOURS with no changes.
set -uo pipefail

POLL_SECONDS=300  # 5 minutes: people push and reply in bursts, and each poll costs one API call per repo
SINCE_DAYS=2      # PRs updated in the last 2 days: recent work, plus a day of slack for a slow reply
MAX_HOURS=10      # about one working day, so a forgotten watcher stops on its own
MAX_ERRORS=3      # consecutive gh failures before giving up instead of retrying forever
LIST_LIMIT=200    # per repo per poll; a warning prints if a repo reaches it

state='' bases='' once=''
repos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --state) state=${2:-}; shift 2 ;;
    --bases) bases=${2:-}; shift 2 ;;
    --once) once=1; shift ;;
    -*) echo "error: unknown option $1" >&2; exit 2 ;;
    */*) repos+=("$1"); shift ;;
    *) echo "error: expected owner/repo, got: $1" >&2; exit 2 ;;
  esac
done
[ -n "$state" ] && [ -n "$bases" ] && [ ${#repos[@]} -gt 0 ] || {
  echo "usage: watch.sh --state <dir> --bases <b1,b2,...> [--once] <owner/repo>..." >&2; exit 2; }

mkdir -p "$state" || exit 2
snap="$state/snapshot.jsonl"
bases_json=$(jq -cn --arg b "$bases" '$b | split(",") | map(select(length > 0))')
since=$(date -u -d "-$SINCE_DAYS days" +%FT%TZ 2>/dev/null || date -u -v-"$SINCE_DAYS"d +%FT%TZ)

me=$(gh api user --jq .login) && [ -n "$me" ] || { echo "error: gh isn't signed in" >&2; exit 1; }

# Prints one JSON line per PR, or fails without printing a partial set.
snapshot() {
  local repo out count all=''
  for repo in "${repos[@]}"; do
    # Own PRs are dropped in the search, not after it, so they don't use up LIST_LIMIT.
    out=$(gh pr list -R "$repo" --state all --search "updated:>=$since -author:$me" --limit "$LIST_LIMIT" \
      --json number,author,baseRefName,headRefName,state,headRefOid,comments,reviews,mergedBy,title) || return 1
    count=$(jq length <<<"$out") || return 1
    [ "$count" -lt "$LIST_LIMIT" ] || echo "warning: $repo hit $LIST_LIMIT PRs; older ones may be missed" >&2
    all+=$(jq -c --arg repo "$repo" --arg me "$me" --argjson bases "$bases_json" '
      def bot: (.is_bot == true) or ((.login // "") | endswith("[bot]"));
      # Apps such as review bots often lack is_bot and a [bot] suffix here, but have no association with the repo.
      def person($pr_author): (.author | bot | not) and .author.login != $me
        and ((.authorAssociation // "NONE") != "NONE" or .author.login == $pr_author);
      .[] | select((.author | bot | not) and .author.login != $me and (.baseRefName as $b | $bases | index($b)))
      | .author.login as $pr_author
      | { key: "\($repo)#\(.number)", state, sha: .headRefOid[0:9],
          replies: ([.comments[], .reviews[] | select(person($pr_author))] | length),
          merged_by: (.mergedBy.login // ""), author: .author.login, base: .baseRefName,
          head: .headRefName, title }' <<<"$out") || return 1
    all+=$'\n'
  done
  printf '%s' "$all" | sed '/^$/d' | sort
}

save() { local tmp; tmp=$(mktemp "$state/.snap.XXXXXX") && printf '%s\n' "$1" > "$tmp" && mv "$tmp" "$snap"; }

if [ ! -f "$snap" ]; then
  cur=$(snapshot) || { echo "error: gh failed; no baseline saved" >&2; exit 1; }
  save "$cur"
  echo "baseline: $(grep -c . <<<"$cur") PRs"
  exit 0
fi

errors=0
deadline=$(( $(date +%s) + MAX_HOURS * 3600 ))
while :; do
  if cur=$(snapshot); then
    errors=0
    # A promotion PR (its head is a watched branch) moves whenever that branch does, so its pushes are ignored.
    changes=$(jq -rn --slurpfile old "$snap" --argjson bases "$bases_json" '
      (reduce $old[] as $p ({}; .[$p.key] = $p)) as $o
      | inputs | . as $c | $o[$c.key] as $p
      | if $p == null then "NEW \($c.key) by \($c.author) -> \($c.base) [\($c.state)] \($c.title)"
        else [ (if $p.state != $c.state then "state \($p.state)->\($c.state)" + (if $c.merged_by != "" then " by \($c.merged_by)" else "" end) else empty end),
               (if $p.sha != $c.sha and ($bases | index($c.head)) == null then "new push \($p.sha)->\($c.sha)" else empty end),
               (if $p.replies != $c.replies then "replies \($p.replies)->\($c.replies)" else empty end) ]
          | if length > 0 then "CHANGED \($c.key) (\($c.author) -> \($c.base)) \($c.title): \(join("; "))" else empty end
        end' <<<"$cur")
    if [ -n "$changes" ]; then
      save "$cur"
      echo "$changes"
      exit 0
    fi
    [ -z "$once" ] || { echo "no changes"; exit 0; }
  else
    errors=$((errors + 1))
    echo "error: gh failed ($errors of $MAX_ERRORS)" >&2
    [ -z "$once" ] && [ "$errors" -lt "$MAX_ERRORS" ] || exit 1
  fi
  [ "$(date +%s)" -lt "$deadline" ] || { echo "stopped after $MAX_HOURS hours with no changes"; exit 3; }
  sleep "$POLL_SECONDS"
done
