# Architecture

High-level hub layout and fleet fan-out design for `kleinbem`.

## System Overview

```mermaid
flowchart LR
  Manifest["repos.nix (Fleet Repo SSOT)"] --> Dashboard["tools/jj-fleet.sh (Multi-Repo Fan-Out)"]
  Just[".just/common.just + .just/jj.just"] --> Conductors["Symlinked into nix/ & openwrt/ conductors"]
  Just --> Dashboard
  Dashboard --> Toolbox["jj-toolbox (cwd-scoped scripts)"]
```

## Layout & Key Entry Points

| Path | Role | Key Entry Points |
|---|---|---|
| `repos.nix` | Master list of every fleet repository and its GitHub remote URL. | `repos.nix` |
| `.just/common.just`, `.just/jj.just` | Canonical fleet-wide `just` recipes symlinked into conductor repositories. | `.just/common.just`, `.just/jj.just` |
| `tools/jj-fleet.sh`, `tools/jj-fleet/` | Fleet dashboard dispatcher (`tools/jj-fleet.sh`) and sourced command modules (`status.sh`, `sync.sh`, `workspace.sh`) delegating per-repo work to `jj-toolbox`. | `tools/jj-fleet.sh`, `tools/jj-fleet/` |
| `flake.nix` | Packages the fleet dashboard tooling cleanly with Nix. | `flake.nix` |

## Invariants

1. **Single repo manifest:** `repos.nix` is the sole list of fleet repositories used by bootstrap, sync, and dashboard recipes.
2. **Delegation over duplication:** Per-repo VCS logic lives in `jj-toolbox`; `tools/jj-fleet.sh` only handles fleet-wide fan-out and aggregation.
