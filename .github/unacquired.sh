#!/bin/sh
# Whether a run publishes although some of its jobs did not succeed
# (build.yml's publish-npm and release): only when each of them is a macOS
# job that never got a machine. GitHub cancels a job no runner takes after
# about 15 minutes ("The job was not acquired by Runner of type hosted",
# macOS arm64 being short of machines): such a job has no runner and no
# steps. A job that ran, on any machine, and failed, timed out or was
# cancelled stops the publish.
#   GH_TOKEN=<token> REPO=<owner/repo> RUN=<run id> sh .github/unacquired.sh
set -eu
summary=${GITHUB_STEP_SUMMARY:-/dev/null}

# (the run's latest attempt of each job; the jobs still running, the
# publishing ones among them, are not counted)
list=$(gh api --paginate "repos/$REPO/actions/runs/$RUN/jobs?filter=latest&per_page=100" --jq '
	.jobs[]
	| select(.status == "completed" and .conclusion != "success" and .conclusion != "skipped")
	| [(if (.labels | any(startswith("macos"))) and (.runner_name // "") == "" and (.steps | length) == 0
		then "unacquired" else "failed" end), .conclusion, .name]
	| @tsv')

[ -z "$list" ] && { echo "every job succeeded"; exit 0; }
echo "$list"
if echo "$list" | grep -q '^failed'; then
	echo "::error::jobs failed: no publish"
	exit 1
fi
{
	echo "Published without these macOS jobs, which no runner took:"
	echo
	echo "$list" | cut -f3 | sed 's/^/- /'
} >> "$summary"
echo "::warning::published without macOS jobs no runner took: $(echo "$list" | cut -f3 | paste -sd ';' -)"
