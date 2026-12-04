# Fleet Maintenance Automation

Automated auditing and monitoring for the kleinbem infrastructure fleet, derived from [CI-HARDENING-RECOMMENDATIONS.md](CI-HARDENING-RECOMMENDATIONS.md).

## Overview

Three complementary systems monitor code quality and dependency health:

### 1. Version Pinning Audit (`just audit-versions`)
**Purpose:** List pinned SDK/tool versions so they can be checked against nixpkgs.

**Triggers:**
- Manual: `just audit-versions [filter]`
- Weekly: GitHub Actions (Tuesday 09:00 UTC)

**Output:** Lists every `platformToolsVersion`, `buildToolsVersions`, etc. in the nix-* and openwrt-* repos. It flags nothing by itself; CI puts the list in the run summary and fails only when the scan can't run.

**Example:**
```bash
just audit-versions android  # Only lines mentioning "android"
```

---

### 2. Flake Lock Freshness Check (`just check-flake-lock-age`)
**Purpose:** Alert when a repo's locked nixpkgs (`lastModified` in flake.lock) is over 30 days old.

**Triggers:**
- Manual: `just check-flake-lock-age`
- Weekly: GitHub Actions (Wednesday 09:00 UTC)

**Remediation:** `cd <repo> && nix flake update` to refresh. CI opens or updates the issue "Audit: flake lock age".

**Example:**
```bash
just check-flake-lock-age
# ⚠️  github-config: 60 days old (2026-06-18)
# ✅ nix-config: 1 days old (2026-08-16)
```

---

### 3. Transitive Dependency Monitoring (`audit-transitive-deps.sh`)
**Purpose:** Detect major version bumps in C libraries (FFmpeg, OpenSSL, curl, etc.) that break dependent packages.

**Triggers:**
- Manual: `just audit-transitive-deps [filter]`
- On PRs in this repo (`kleinbem`) that change a `flake.lock`: CI comments on breaking changes. PRs in nix-config, nix-devshells and the other audited repos don't trigger it; their locks are only covered by the weekly run (which compares each repo's last commit with the one before)
- Weekly: GitHub Actions (Thursday 10:00 UTC)

**Watches:** FFmpeg, OpenSSL, curl, zlib, libpng, libjpeg, lua, Python3, PostgreSQL, libxml2

**Example:** the `just` recipe passes no old lock, so it lists the current versions:
```bash
just audit-transitive-deps nix-config
# 📦 Auditing transitive dependencies for: nix-config
#    nixpkgs rev: f6e5b...
#   ffmpeg: 9.0.0
#   openssl: 3.6.0
```

To compare against an older lock, run from the workspace root directory containing both `kleinbem` and `nix-config`; `pull_request` runs pass `HEAD~1`, while scheduled runs (Thursday 10:00 UTC) pass the second most recent commit that changed `flake.lock` (falling back to `HEAD~1`):
```bash
git -C nix-config show HEAD~1:flake.lock > /tmp/old-flake.lock
kleinbem/tools/audit-transitive-deps.sh nix-config /tmp/old-flake.lock
# ⚠️  ffmpeg: major version bump (8 → 9)
#    old: 8.1.1, new: 9.0.0
```

---

## GitHub Actions Workflows

All three audits run as GitHub Actions in `.github/workflows/`:

| Workflow | Trigger | Schedule | Action |
|----------|---------|----------|--------|
| `audit-versions.yaml` | Manual / Schedule | Tue 09:00 UTC | Lists pinned versions in the run summary |
| `check-flake-lock-age.yaml` | Manual / Schedule | Wed 09:00 UTC | Opens or updates an issue on stale locks |
| `audit-transitive-deps.yaml` | PR (flake.lock) / Schedule | Thu 10:00 UTC | Comments on breaking changes |

The version and lock-age audits shallow-clone the public repos in `repos.nix` (`tools/fetch-public-repos.sh`) and run the same scripts as the `just` recipes. They fail when a scan can't run.

---

## Version Consistency Check (not wired up yet)

`tools/check-version-consistency.sh` flags the same `*Version` attribute pinned to different
values across `.nix` files under the directory it runs in. No pre-commit hook runs it yet;
[CI-HARDENING-RECOMMENDATIONS.md](CI-HARDENING-RECOMMENDATIONS.md) has the proposed hook.

```bash
cd ~/Develop/github.com/kleinbem && kleinbem/tools/check-version-consistency.sh
# ❌ Version pinning drift detected:
#   Package: platformToolsVersion
#     Pinned to 36.0.1 in: (earlier occurrence)
#     Pinned to 37.0.1 in: ./nix-presets/...
```

---

## Implementation Timeline

| Date | Item | Status |
|------|------|--------|
| 2026-08-17 | Audit versions (`just audit-versions`) | ✅ Implemented |
| 2026-08-17 | Check flake.lock age (`just check-flake-lock-age`) | ✅ Implemented |
| 2026-08-17 | Audit transitive deps (`audit-transitive-deps.sh`) | ✅ Implemented |
| 2026-08-17 | GitHub Actions workflows (audit-versions.yaml) | ✅ Implemented |
| 2026-08-17 | GitHub Actions workflows (check-flake-lock-age.yaml) | ✅ Implemented |
| 2026-08-17 | GitHub Actions workflows (audit-transitive-deps.yaml) | ✅ Implemented |
| 2026-08-17 | Version consistency script (`tools/check-version-consistency.sh`) | ✅ Implemented; pre-commit hook not wired up |

---

## Future Enhancements

### Dependency Graph Visualization
Build a `nix-tree` report that shows the full dependency chain and helps identify which packages depend on breaking libraries.

### Binary Cache Invalidation Alerts
Alert when key packages drop out of the binary cache (slower rebuilds incoming).

### License Audit
Periodically scan for license changes in dependencies (compliance).

### Security Advisory Integration
Auto-flag packages with known CVEs in nixpkgs.

---

## Troubleshooting

### "device not found" when pushing
YubiKey SSH signing issue. Plug in the key and try again: `jj git push`

### Audit skips a package ("could not evaluate version")
The script prints this on stderr for every `nix eval` that failed. That can be a package missing
from that nixpkgs revision, but also a fetch, rate-limit or evaluation error that hides a version
change. Rerun `nix eval --raw github:nixos/nixpkgs/<rev>#<pkg>.version` to see which. When no
package evaluates at all, the script exits 2 and the workflow fails.

### Workflow artifacts are empty
Check the workflow run logs — the script may have failed on package evaluation. This usually means a package was removed or renamed in nixpkgs.

---

See also: [CI-HARDENING-RECOMMENDATIONS.md](CI-HARDENING-RECOMMENDATIONS.md)
