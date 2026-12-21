#!/usr/bin/env bash
#
# This script closes stale PRs that are waiting on reporter action
#
# Staleness is based on GitHub's `updated_at`, which accounts for comments,
# pushes, reviews and label changes.
#
# Usage:
#
#   .github/scripts/close-stale-prs.sh            # dry run, lists what it *would* close
#   .github/scripts/close-stale-prs.sh --close    # closes the stale PRs, with an explanatory comment
#
# Optional settings via env vars:
#
# - `GH_REPO`  repository to act on     (default `ocaml/opam-repository`)
# - `DAYS`     number of inactive days triggering closure (default `14`)
# - `LABEL`    label to include in closure (default `needs reporter action`)
# - `MAX`      the max number of PRs to close in one run (default `25`)
#
# Requires `gh` authenticated with permission to comment on and close PRs.

set -euo pipefail

command -v gh >/dev/null 2>&1 || { echo "gh is required: https://cli.github.com" >&2; exit 1; }

export GH_REPO="${GH_REPO:-ocaml/opam-repository}"
DAYS="${DAYS:-14}"
LABEL="${LABEL:-needs reporter action}"
MAX="${MAX:-25}"

close=false
case "${1:-}" in
  "") ;;
  --close) close=true ;;
  *) echo "usage: $0 [--close]" >&2; exit 2 ;;
esac

# GNU date, then BSD date (macOS).
cutoff=$(date -u -d "$DAYS days ago" +%F 2>/dev/null || date -u -v-"$DAYS"d +%F)

# Search for PRs that have not been updated since the `cutoff`, optionally
# also matching a provided search term.
#
# Outputs line per PR with the following columns: number, last update, author, title.
list() {
  gh pr list --state open --limit 1000 --search "$1 updated:<$cutoff" \
    --json number,updatedAt,author,title \
    --jq '.[] | [.number, .updatedAt[0:10], .author.login, .title] | @tsv'
}


# Stale PRs matching our search criteria, with empty lines and duplicates removed
stale=$(list "label:\"$LABEL\"" | sed '/^$/d' | sort -un)

# NOTE: Early exit for no relevant results
if [ -z "$stale" ]; then
  echo "$GH_REPO: nothing stale (cutoff $cutoff)."
  exit 0
fi

echo "$GH_REPO: stale based on the cutoff $cutoff (number, last activity, author, title):"
echo "$stale"

# NOTE: Early exit for dry runs
if ! $close; then
  echo "DRY RUN. Pass --close to close up to $MAX of the above PRs."
  exit 0
fi

message="This pull request is being closed as stale, because it has had no activity for $DAYS days and is labelled \`$LABEL\`.

Please reopen this PR, or open a new one, to continue publishing the submitted package.

Let us know if you require any assistance or pointers.

_This is an automated action._"

# Get the numbers of the PRs to close, taking only the first MAX results
# We use `sed` instead of `head`, since the latter can result in a broken pipe
# in case of very large inputs. See https://unix.stackexchange.com/a/774911
pr_numbers=$(echo "$stale" | cut -f1 | sed -n "1,${MAX}p")

for pr_number in $pr_numbers; do
  gh pr close "$pr_number" --comment "$message"
done

echo "Closed $(echo "$pr_numbers" | wc -l | tr -d ' ') of $(echo "$stale" | wc -l | tr -d ' ')."
