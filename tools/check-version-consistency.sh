#!/usr/bin/env bash
# Pre-commit hook: Detect version pinning drift across the fleet
# Finds cases where the same package is pinned to different versions in different files

set -euo pipefail

# Search for version pinning patterns in Nix files
TEMP_FILE=$(mktemp)
trap 'rm -f "$TEMP_FILE"' EXIT

# Find all version assignments (platformToolsVersion, cmdLineToolsVersion, etc.), excluding # and /* ... */ comments
python3 - <<'PY' > "$TEMP_FILE"
import pathlib, re
block_re = re.compile(r"/\*.*?\*/", re.DOTALL)
line_re = re.compile(r"^\s*([^#\s].*\b(?:platform|build|tools|cmdLine)[A-Za-z0-9_]*Version\s*=\s*\"[0-9][^\"]*\")")
for p in sorted(pathlib.Path(".").rglob("*.nix")):
    text = block_re.sub(lambda m: "\n" * m.group(0).count("\n"), p.read_text(errors="replace"))
    for line in text.splitlines():
        if line_re.match(line):
            print(f"{p}:{line}")
PY

if [ ! -s "$TEMP_FILE" ]; then
  exit 0  # No version pins found, all good
fi

# Extract package names and versions
declare -A versions
drift_found=0

while IFS=: read -r file assignment; do
  # Full attribute name, e.g. platformToolsVersion; empty when the line isn't an assignment.
  package=$(echo "$assignment" | sed -nE 's/.*\b([A-Za-z_][A-Za-z0-9_]*Version)[[:space:]]*=.*/\1/p')
  # Extract version (quoted value immediately after the selected attribute's equals sign)
  version=$(echo "$assignment" | sed -nE "s/.*\\b${package}[[:space:]]*=[[:space:]]*\"([^\"]+)\".*/\1/p")

  if [ -z "$package" ] || [ -z "$version" ]; then
    continue
  fi

  # Check if we've seen this package before with a different version
  if [ -v "versions[$package]" ] && [ "${versions[$package]}" != "$version" ]; then
    if [ $drift_found -eq 0 ]; then
      echo "❌ Version pinning drift detected:"
      echo ""
      drift_found=1
    fi
    echo "  Package: $package"
    echo "    Pinned to ${versions[$package]} in: (earlier occurrence)"
    echo "    Pinned to $version in: $file"
    echo ""
  else
    versions[$package]=$version
  fi
done < "$TEMP_FILE"

if [ $drift_found -eq 1 ]; then
  echo "⚠️  Please update all occurrences to use the same version."
  echo ""
  echo "💡 Tip: Use 'just audit-versions <package>' to find all occurrences"
  exit 1
fi

exit 0
