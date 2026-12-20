# shellcheck shell=sh

start_workflow_test() {
	work=$(mktemp -d)
	# Some shells report exit 0 from an EXIT trap after set -e fires.
	completed=0
	trap 'rm -rf "$work"; [ "$completed" -eq 1 ] || exit 1' EXIT
}

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

workflow_job_for_command() {
	TEST_COMMAND=$2 yq -r '
	  [.jobs // {} | to_entries | .[] |
	    select([.value.steps[]? | select(.run == strenv(TEST_COMMAND))] | length > 0) |
	    .key] | .[0] // ""
	' "$1"
}
