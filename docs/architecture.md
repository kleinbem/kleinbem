# Architecture — kleinbem Fleet Hub

```mermaid
flowchart TB
  Hub["kleinbem (Fleet Hub: repos.nix, .just/, jj-fleet)"]
  Hub --> NixCond["nix (NixOS Conductor + OpenTofu IaC)"]
  Hub --> OwrtCond["openwrt (Router Conductor)"]

  NixCond --> NixCfg["nix-config (Hosts, Users, inventory.nix, Ground-Truth Docs)"]
  NixCfg --> Presets["nix-presets (Containers & Bundles)"]
  NixCfg --> Gantry["nix-gantry (Standalone Container Updater)"]
  NixCfg --> Pkgs["nix-packages + nix-hardware + nix-omarchy + nix-devshells"]

  OwrtCond --> OwrtCfg["openwrt-config (Ansible)"]
  OwrtCond --> OwrtBld["openwrt-builder (Firmware Images)"]

  subgraph Quality["Fleet-Wide Quality & ArjanCodes Enforcement"]
    Actions["kleinbem/actions (fleet-lint: doc-paths, ruff, deadnix, shellcheck, zizmor)"]
    Skills["kleinbem/skills (arch-review, code-metrics.py, visual-audit.mjs)"]
    WebCfg["kleinbem/web-config (Shared Semantic Tokens & Contrast Contract)"]
    Revue["kleinbem-dev/revue (Automated PR Review)"]
    Surveyor["kleinbem-dev/nix-surveyor (Option/Import/Revdep Indexer)"]
  end

  Quality -.->|enforces| NixCfg
  Quality -.->|enforces| OwrtCfg
  Quality -.->|enforces| Hub
```

## Components

| Component | Purpose | Key Files |
|---|---|---|
| Repo Atlas | Authoritative list of fleet repositories and clone URLs used by conductor fan-out recipes. | `repos.nix` |
| Shared Just Modules | Reusable fleet-wide recipes (`jj`, `maintenance`, `dev`, `ship-all`) consumed by all conductors. | `.just/` |
| Fleet Dashboard CLI | Modular Jujutsu fleet status, sync, and workspace manager packaged via `flake.nix`. | `tools/jj-fleet.sh`, `tools/jj-fleet/status.sh`, `tools/jj-fleet/sync.sh`, `tools/jj-fleet/workspace.sh`, `flake.nix` |
| Automated Tests | Unit and integration tests covering `jj-fleet` and shared helper scripts. | `tests/` |
| Fleet Enforcement Layer | Cross-repo quality gates (`kleinbem/actions`, `kleinbem/skills`, `kleinbem/web-config`, `kleinbem-dev/revue`, `kleinbem-dev/nix-surveyor`) ensuring every active repo maintains cohesive modules, deterministic tests, verified `docs/architecture.md`, and semantic theme/a11y parity. | `AGENTS.md`, `docs/architecture.md` |

## Invariants

1. **Conductor separation:** `kleinbem` orchestrates cross-repo tooling; `nix` owns NixOS/OpenTofu IaC; `openwrt` owns router firmware and Ansible config.
2. **Workspace isolation:** Concurrent sessions always operate in dedicated `<repo>.ws/<name>` Jujutsu workspaces rather than primary checkouts.
3. **Zero stale docs:** Every repo's `AGENTS.md` and `docs/architecture.md` paths are checked on every PR by `kleinbem/actions`'s `doc-paths` linter.
