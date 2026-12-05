#!/usr/bin/env bash
# Keep the documentation scope, both entrypoints and the required CI aggregate wired.
set -euo pipefail

root="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
yq -o=json '.' "$root/.github/workflows/ci.yaml" >"$work/ci.json"
yq -o=json '.' "$root/.github/workflows/retired-links.yaml" >"$work/main.json"
jq -n --slurpfile ci "$work/ci.json" --slurpfile post "$work/main.json" \
  --slurpfile config "$root/.github/retired-repo-links.json" \
  '{ci:$ci[0],post:$post[0],config:$config[0]}' >"$work/bundle.json"

guard() {
  jq -e '
    def shared_caller:
      type == "object" and keys == ["name","permissions","uses"] and
      .name == "Validate retired repository links" and
      .permissions == {contents:"read"} and
      (.uses | test("^devantler-tech/[.]github/[.]github/workflows/validate-retired-repo-links[.]yaml@[0-9a-f]{40}$"));
    .ci as $ci | .post as $post |
    $ci.jobs["validate-retired-links"] as $pr_job |
    $post.jobs["validate-retired-links"] as $main_job |
    $ci.jobs["ci-required-checks"] as $required |
    if .config != {version:1,repositories:["devantler-tech/reusable-workflows"],paths:["README.md","AGENTS.md"],exceptions:[]}
    then error("consumer scope must be explicit and bounded")
    elif $ci.on != {pull_request:{branches:["main"]}} or $post.on != {push:{branches:["main"]}}
    then error("shared validation must run on pull requests and after merges")
    elif $ci.permissions != {contents:"read"} or $post.permissions != {contents:"read"} or
      ($pr_job | shared_caller | not) or ($main_job | shared_caller | not) or $pr_job.uses != $main_job.uses
    then error("both callers must invoke the same pinned read-only workflow")
    elif $ci.jobs.lint.if != null or ($ci.jobs.lint["continue-on-error"] // false) or
      ([$ci.jobs.lint.steps[] | select(.run == "bash scripts/retired-repo-links.test.sh")] |
        length != 1 or any(.[]; .if != null or (.["continue-on-error"] // false)))
    then error("required lint must run the documentation wiring guard")
    elif (["always()", "${{ always() }}"] | index($required.if)) == null or
      ($required.needs | index("validate-retired-links")) == null or
      ($required.needs | index("lint")) == null or
      ($required.steps | any(.with["job-results"] ==
        ($required.needs | map("${{ needs.\(.).result }}") | join(" ")))) != true
    then error("both the shared scan and the wiring guard must gate required CI")
    else true end' "$1" >/dev/null
}

guard "$work/bundle.json"
count=0
while IFS=$'\t' read -r label mutation diagnostic; do
  jq "$mutation" "$work/bundle.json" >"$work/mutated.json"
  if guard "$work/mutated.json" >"$work/result" 2>&1; then
    echo "FAIL: $label was accepted" >&2
    exit 1
  fi
  if ! grep -qF "$diagnostic" "$work/result"; then
    cat "$work/result" >&2
    echo "FAIL: $label did not report $diagnostic" >&2
    exit 1
  fi
  count=$((count + 1))
done <<'CASES'
missing config	.config=null	explicit and bounded
broadened scope	.config.paths += ["."]	explicit and bounded
historical bypass	.config.exceptions=[{}]	explicit and bounded
lost PR observation	del(.ci.on.pull_request)	run on pull requests
lost main observation	del(.post.on.push)	run on pull requests
single-consumer export	.post.on.workflow_call=null	run on pull requests
skipped PR job	.ci.jobs["validate-retired-links"].if="false"	same pinned read-only workflow
skipped main job	.post.jobs["validate-retired-links"].if="false"	same pinned read-only workflow
lost main job	del(.post.jobs["validate-retired-links"])	same pinned read-only workflow
write access	.post.jobs["validate-retired-links"].permissions.contents="write"	same pinned read-only workflow
moving PR pin	.ci.jobs["validate-retired-links"].uses |= sub("@.*$";"@main")	same pinned read-only workflow
different main pin	.post.jobs["validate-retired-links"].uses |= sub("@.*$";"@0000000000000000000000000000000000000000")	same pinned read-only workflow
inherited secrets	.post.jobs["validate-retired-links"].secrets="inherit"	same pinned read-only workflow
alternate scan root	.ci.jobs["validate-retired-links"].with["catalogue-fixture"]=true	same pinned read-only workflow
lost local guard	.ci.jobs.lint.steps |= map(select(.run != "bash scripts/retired-repo-links.test.sh"))	run the documentation wiring guard
skipped local guard	.ci.jobs.lint.steps |= map(if .run == "bash scripts/retired-repo-links.test.sh" then .if="false" else . end)	run the documentation wiring guard
ignored local failure	.ci.jobs.lint.steps |= map(if .run == "bash scripts/retired-repo-links.test.sh" then .["continue-on-error"]=true else . end)	run the documentation wiring guard
skipped aggregate	.ci.jobs["ci-required-checks"].if="false"	must gate required CI
lost aggregation	.ci.jobs["ci-required-checks"].needs |= map(select(. != "validate-retired-links"))	must gate required CI
lost lint result	.ci.jobs["ci-required-checks"].steps |= map(if .with["job-results"] then .with["job-results"] |= gsub("needs.lint.result";"needs.other.result") else . end)	must gate required CI
lost scan result	.ci.jobs["ci-required-checks"].steps |= map(if .with["job-results"] then .with["job-results"] |= gsub("needs.validate-retired-links.result";"needs.other.result") else . end)	must gate required CI
masked lint result	.ci.jobs["ci-required-checks"].steps[0].with["job-results"] |= sub("needs[.]lint[.]result";"needs.lint.result && true")	must gate required CI
masked scan result	.ci.jobs["ci-required-checks"].steps[0].with["job-results"] |= sub("needs[.]validate-retired-links[.]result";"needs.validate-retired-links.result && true")	must gate required CI
CASES
echo "PASS: consumer wiring rejects $count independent regressions"
