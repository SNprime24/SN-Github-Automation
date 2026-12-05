#!/usr/bin/env bash
# Checks that lib/render-prompt.sh fills in each placeholder, keeps "&" as it is, and fails on a missing value.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../lib/render-prompt.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

# NAME EXPECTED_STATUS EXPECTED_OUTPUT TEMPLATE [VAR=value...]
check() {
  local name=$1 expected_status=$2 expected_output=$3 output status
  printf '%s\n' "$4" >"$work/template.md"
  shift 4
  set +e
  output=$(env "$@" bash "$script" "$work/template.md" 2>&1)
  status=$?
  set -e
  if [[ $status == "$expected_status" && $output == "$expected_output" ]]; then
    echo "PASS  $name"
  else
    echo "FAIL  $name: exit $status, output:"
    echo "$output"
    failures=$((failures + 1))
  fi
}

check "fills in each placeholder, also when it is there two times" 0 "Issue #7 in me/app. Again #7." \
  "Issue #{{NUMBER}} in {{REPO}}. Again #{{NUMBER}}." NUMBER=7 REPO=me/app
check "keeps & in a value" 0 "Repo a&b" "Repo {{REPO}}" "REPO=a&b"
check "fills in a value with more than one line" 0 "List:
- one
- two" "List:
{{LIST}}" "LIST=- one
- two"
check "fills in an empty value" 0 "Owner: ." "Owner: {{OWNER}}." OWNER=
check "fails on a missing value" 1 "::error::$work/template.md needs REPO, but it is not set" \
  "Issue in {{REPO}}"
check "prints a template with no placeholders as it is" 0 "No placeholders." "No placeholders."

if ((failures)); then
  echo "$failures case(s) failed"
  exit 1
fi
echo "All cases passed"
