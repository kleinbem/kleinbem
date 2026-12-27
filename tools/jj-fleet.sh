#!/usr/bin/env bash
# jj-fleet: the fleet dashboard behind the jj:: just recipes, packaged in
# kleinbem/flake.nix. Per-repo jj work is delegated to jj-toolbox/bin/*; this
# script fans it out over repos.nix and builds the tables.
#
# ROOT comes from the env (just passes it) or by walking up from $PWD to the
# directory holding kleinbem/repos.nix, so it runs from anywhere in the workspace.
#
# Usage: jj-fleet <subcommand> [args...]
set -euo pipefail

find_root() {
    local dir="$PWD"
    while [ "$dir" != "/" ]; do
        # Skip repos: nix/ has a kleinbem -> ../kleinbem symlink.
        if [ -f "$dir/kleinbem/repos.nix" ] && [ ! -d "$dir/.jj" ]; then
            printf '%s\n' "$dir"
            return 0
        fi
        dir="$(dirname "$dir")"
    done
    echo "jj-fleet: could not find the workspace root (no kleinbem/repos.nix found walking up from $PWD)" >&2
    return 1
}

ROOT="${ROOT:-$(find_root)}"

# "name url" per repo, so gh_repo_of needs no nix eval per call.
# shellcheck disable=SC2016 # ${n} is Nix interpolation, not shell
ALL_REPO_URLS="$(nix eval --raw --file "$ROOT/kleinbem/repos.nix" \
    --apply 'rs: builtins.concatStringsSep "\n" (map (n: "${n} ${rs.${n}}") (builtins.attrNames rs))' 2>/dev/null || true)"
if [ -z "$ALL_REPO_URLS" ] && [ -f "$ROOT/kleinbem/repos.nix" ]; then
    ALL_REPO_URLS=$(sed -nE 's/^[[:space:]]*"?([a-zA-Z0-9_.-]+)"?[[:space:]]*=[[:space:]]*"([^"]+)".*/\1 \2/p' "$ROOT/kleinbem/repos.nix")
fi
export ALL_REPO_URLS
ALL_REPOS=$(awk '{print $1}' <<<"$ALL_REPO_URLS" | tr '\n' ' ')
# An empty list would make every fan-out (and `clean`) report success on nothing.
if [ -z "${ALL_REPOS// /}" ]; then
    echo "jj-fleet: no repos read from $ROOT/kleinbem/repos.nix" >&2
    exit 1
fi

# GitHub "owner/name" from the repo's URL in repos.nix; repos live under both
# kleinbem and kleinbem-dev. Exported for the `bash -c` children below.
gh_repo_of() {
    local name u url=""
    while read -r name u; do
        [ "$name" = "$1" ] && { url="$u"; break; }
    done <<<"$ALL_REPO_URLS"
    url="${url#git@github.com:}"
    url="${url#https://github.com/}"
    url="${url%.git}"
    echo "${url:-kleinbem/$1}"
}
export -f gh_repo_of

# Finds the on-disk directory for a repository:
# 1. $ROOT/<name> (primary workspace directory)
# 2. $ROOT/../<org>/<reponame> (sibling org directory, e.g. kleinbem-dev/cadre)
# 3. $ROOT/../<org>/<name> (sibling org directory with key name)
# 4. Default target based on repos.nix URL owner
repo_path() {
    local name="${1:?repo required}"
    [ -n "$name" ] || return 1
    if [ -d "$ROOT/$name" ]; then
        printf '%s\n' "$ROOT/$name"
        return 0
    fi
    local ghrepo
    ghrepo=$(gh_repo_of "$name")
    local org="${ghrepo%%/*}"
    local reponame="${ghrepo#*/}"
    if [ "$org" != "kleinbem" ]; then
        if [ -d "$ROOT/../$org/$reponame" ]; then
            printf '%s\n' "$ROOT/../$org/$reponame"
            return 0
        fi
        if [ -d "$ROOT/../$org/$name" ]; then
            printf '%s\n' "$ROOT/../$org/$name"
            return 0
        fi
    fi
    if [ "$org" = "kleinbem" ]; then
        printf '%s\n' "$ROOT/$name"
    else
        printf '%s\n' "$ROOT/../$org/$reponame"
    fi
}
export -f repo_path

JJ_TOOLBOX="${JJ_TOOLBOX:-$(repo_path jj-toolbox)}"

resolve_targets() {
    # shellcheck disable=SC2086 # intentional word-splitting of ALL_REPOS
    bash "$ROOT/kleinbem/tools/resolve-targets.sh" "$1" $ALL_REPOS
}

# Workaround: gum table parses CSV, so a field starting with a quote breaks
# it, even with --lazy-quotes. Drop with charmbracelet/gum#1186.
print_tsv_table() {
    tr '"' "'" | gum table -s "$(printf '\t')" --print
}

# --- status-all ---

FLEET_LIB_DIR="${JJ_FLEET_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/jj-fleet}"
# shellcheck disable=SC1091
source "$FLEET_LIB_DIR/status.sh"
# shellcheck disable=SC1091
source "$FLEET_LIB_DIR/sync.sh"
# shellcheck disable=SC1091
source "$FLEET_LIB_DIR/workspace.sh"

# --- dispatch ---
subcommand="${1:-}"
[ -n "$subcommand" ] || { echo "Usage: jj-fleet <subcommand> [args...]" >&2; exit 1; }
shift
case "$subcommand" in
repo-path)
    [ $# -gt 0 ] && [ -n "${1:-}" ] || { echo "Usage: jj-fleet repo-path <repo>" >&2; exit 1; }
    repo_path "$1"
    ;;
status-all) cmd_status_all "$@" ;;
clean) cmd_clean "$@" ;;
abandon-merged) cmd_abandon_merged "$@" ;;
remote-status) cmd_remote_status "$@" ;;
remote-prs) cmd_remote_prs "$@" ;;
remote-ci) cmd_remote_ci "$@" ;;
diff-all) cmd_diff_all "$@" ;;
check-signatures) cmd_check_signatures "$@" ;;
bootstrap) cmd_bootstrap "$@" ;;
sync-agent-links) cmd_sync_agent_links "$@" ;;
init-bookmarks) cmd_init_bookmarks "$@" ;;
pull-all) cmd_pull_all "$@" ;;
save-all) cmd_save_all "$@" ;;
save) cmd_save "$@" ;;
sign-unsigned) cmd_sign_unsigned "$@" ;;
push-all) cmd_push_all "$@" ;;
sync) cmd_sync "$@" ;;
branch-all) cmd_branch_all "$@" ;;
sweep-merged) cmd_sweep_merged "$@" ;;
workspace-new) cmd_workspace_new "$@" ;;
workspace-list) cmd_workspace_list "$@" ;;
workspace-gc) cmd_workspace_gc "$@" ;;
*)
    echo "Unknown subcommand: $subcommand" >&2
    echo "Available: status-all clean abandon-merged diff-all remote-status remote-prs remote-ci check-signatures bootstrap init-bookmarks pull-all save-all save sign-unsigned push-all sync branch-all sweep-merged workspace-new workspace-list workspace-gc" >&2
    exit 1
    ;;
esac
