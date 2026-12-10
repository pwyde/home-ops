#!/usr/bin/env bash
#
# Rejects a commit message whose first line breaks the rules of the root AGENTS.md.

set -euo pipefail

readonly MAX_LENGTH=50
readonly PATTERN='^(feat|fix|docs|style|refactor|perf|chore|revert)(\([a-z0-9._/-]+\))?!?: [^ ]'

main() {
  local subject
  subject="$(grep -v -m 1 '^#' "$1" || true)"

  # git commit --fixup and --squash add a prefix that git rebase --autosquash removes.
  if [[ "${subject}" =~ ^(fixup|squash|amend)!\  ]]; then
    return 0
  fi

  if [[ ! "${subject}" =~ ${PATTERN} ]]; then
    echo "The first line does not follow type[(scope)][!]: subject from AGENTS.md:" >&2
    echo "  ${subject}" >&2
    return 1
  fi

  if ((${#subject} > MAX_LENGTH)); then
    echo "The first line has ${#subject} characters, more than ${MAX_LENGTH}:" >&2
    echo "  ${subject}" >&2
    return 1
  fi
}

main "$@"
