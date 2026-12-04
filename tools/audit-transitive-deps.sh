#!/usr/bin/env bash
# Audit transitive dependency version changes in flake.lock
# Detects major version bumps in C libraries (FFmpeg, libssl, etc.)
# that could break dependent packages.
#
# Usage: audit-transitive-deps.sh [repo-path] [old-lock-file]
# Exit: 0 clean, 1 major bump found, 2 no package version could be evaluated.

set -euo pipefail

REPO_PATH="${1:-.}"
OLD_LOCK="${2:-}"

# Critical transitive deps that often break dependents
WATCH_PACKAGES=(
  "ffmpeg"
  "openssl"
  "curl"
  "zlib"
  "libpng"
  "libjpeg"
  "lua"
  "python3"
  "perl"
  "postgresql"
  "libxml2"
)

# Helper: Extract nixpkgs revision from flake.lock
get_nixpkgs_rev() {
  local lock_file="$1"
  if [ ! -f "$lock_file" ]; then
    return 1
  fi
  jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.rev' "$lock_file" 2>/dev/null || echo ""
}

# Helper: Get package version from nixpkgs at a given revision
get_package_version() {
  local pkg_name="$1"
  local nixpkgs_rev="$2"

  # Use nix eval to get the version
  nix eval --raw \
    "github:nixos/nixpkgs/$nixpkgs_rev#$pkg_name.version" \
    2>/dev/null || echo "unknown"
}

# Helper: Extract major version (e.g., "9.0.1" → "9")
get_major_version() {
  echo "$1" | cut -d. -f1
}

# Main audit
audit_transitive_deps() {
  local repo_path="$1"
  local lock_file="$repo_path/flake.lock"

  if [ ! -f "$lock_file" ]; then
    echo "❌ No flake.lock found at $lock_file"
    return 1
  fi

  local current_rev
  current_rev=$(get_nixpkgs_rev "$lock_file")

  if [ -z "$current_rev" ]; then
    echo "⚠️  Could not extract nixpkgs revision from flake.lock"
    return 1
  fi

  echo "📦 Auditing transitive dependencies for: $(basename "$repo_path")"
  echo "   nixpkgs rev: $current_rev"
  echo ""

  local has_changes=0 evaluated=0 compared=0 must_compare=0 skipped_compare=0
  if [ -n "$OLD_LOCK" ] && [ ! -f "$OLD_LOCK" ]; then
    echo "❌ Supplied old lockfile does not exist: $OLD_LOCK" >&2
    return 2
  fi

  for pkg in "${WATCH_PACKAGES[@]}"; do
    local current_version
    current_version=$(get_package_version "$pkg" "$current_rev" || echo "")

    if [ -z "$current_version" ] || [ "$current_version" = "unknown" ]; then
      echo "⚠️  $pkg: could not evaluate version at $current_rev, skipped" >&2
      skipped_compare=1
      continue
    fi
    evaluated=$((evaluated + 1))

    local current_major
    current_major=$(get_major_version "$current_version")

    # If old lock provided, compare versions
    if [ -n "$OLD_LOCK" ] && [ -f "$OLD_LOCK" ]; then
      local old_rev
      old_rev=$(get_nixpkgs_rev "$OLD_LOCK" || echo "")

      if [ -z "$old_rev" ]; then
        echo "⚠️  could not read the nixpkgs revision from $OLD_LOCK, $pkg not compared" >&2
        must_compare=1
        skipped_compare=1
      elif [ "$old_rev" != "$current_rev" ]; then
        must_compare=1
        local old_version
        old_version=$(get_package_version "$pkg" "$old_rev" || echo "")

        if [ -z "$old_version" ] || [ "$old_version" = "unknown" ]; then
          echo "⚠️  $pkg: could not evaluate version at $old_rev, not compared" >&2
          skipped_compare=1
        else
          compared=$((compared + 1))
          local old_major
          old_major=$(get_major_version "$old_version")

          if [ "$old_major" != "$current_major" ]; then
            echo "⚠️  $pkg: major version bump ($old_major → $current_major)"
            echo "   old: $old_version, new: $current_version"
            has_changes=1
          fi
        fi
      fi
    else
      # Just report what we found
      echo "  $pkg: $current_version"
    fi
  done

  if [ "$evaluated" -eq 0 ]; then
    echo "❌ No watched package version could be evaluated; the audit did not run" >&2
    return 2
  fi
  # An old lock with a different nixpkgs rev must yield complete comparisons.
  if [ "$must_compare" -eq 1 ] && { [ "$compared" -eq 0 ] || [ "$skipped_compare" -eq 1 ]; }; then
    echo "❌ Incomplete version comparison against $OLD_LOCK; the audit did not run cleanly" >&2
    return 2
  fi

  if [ $has_changes -eq 1 ]; then
    echo ""
    echo "⚠️  ATTENTION: Major version changes detected in transitive deps"
    echo "   Review build logs for compatibility issues (like FFmpeg 9.0 → waypipe)"
    return 1
  fi

  echo "✓ No major version bumps detected"
  return 0
}

audit_transitive_deps "$REPO_PATH" "$OLD_LOCK"
