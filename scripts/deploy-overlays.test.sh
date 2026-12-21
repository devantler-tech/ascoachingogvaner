#!/bin/sh
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

kubectl kustomize "$repo_root/deploy" > "$work/root.yaml" || fail "deploy/ does not render"
kubectl kustomize "$repo_root/deploy/prod" > "$work/prod.yaml" || fail "deploy/prod does not render"

# The platform reconciles deploy/ for production, so it must be exactly deploy/prod.
cmp -s "$work/root.yaml" "$work/prod.yaml" ||
	fail "deploy/kustomization.yaml must include only ./prod"
