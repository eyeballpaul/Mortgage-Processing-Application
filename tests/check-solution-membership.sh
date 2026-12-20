#!/usr/bin/env bash
# Fails when a project file exists outside PD.Mortgages.slnx without being listed as a
# deliberate exception. Keeps CI honest: a project that is not in the solution is neither
# built nor tested by the main workflow. Compatible with bash 3 (macOS) and bash 5 (CI).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Projects intentionally outside the solution, one per line, each with the CI step that covers it.
allowed_outside='
tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj
'
# ^ browser journeys; built and run by dedicated CI steps so the normal solution run never needs a browser.

in_solution=$(grep -oE 'Project Path="[^"]+"' PD.Mortgages.slnx | sed -E 's/Project Path="([^"]+)"/\1/' | sort)
on_disk=$(find . -name '*.csproj' -not -path '*/bin/*' -not -path '*/obj/*' | sed 's|^\./||' | sort)

status=0
while IFS= read -r project; do
  [[ -z "$project" ]] && continue
  if printf '%s\n' "$in_solution" | grep -qxF -- "$project"; then continue; fi
  if printf '%s\n' "$allowed_outside" | grep -qxF -- "$project"; then continue; fi
  echo "::error::$project is not in PD.Mortgages.slnx and is not an allowed exception." >&2
  status=1
done <<< "$on_disk"

while IFS= read -r project; do
  [[ -z "$project" ]] && continue
  if [[ ! -f "$project" ]]; then
    echo "::error::PD.Mortgages.slnx lists $project but the file does not exist." >&2
    status=1
  fi
done <<< "$in_solution"

if [[ $status -eq 0 ]]; then
  echo "All $(printf '%s\n' "$on_disk" | grep -c .) project files are in the solution or listed exceptions."
fi
exit $status
