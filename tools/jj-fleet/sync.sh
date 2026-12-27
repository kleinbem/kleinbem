# shellcheck shell=bash
# Bootstrap, pull, save, sign, push, sync, sweep, and branch commands.

cmd_bootstrap() {
    local filter="${1:-}" targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🌱 Bootstrapping workspace from kleinbem/repos.nix"
    local failed=0
    for repo in $targets; do
        local rpath url name u
        rpath="$(repo_path "$repo")"
        if [ -d "$rpath/.jj" ]; then
            gum style --foreground 46 "  ✓ $repo (already cloned)"
            continue
        fi
        url=""
        while read -r name u; do
            [ "$name" = "$repo" ] && { url="$u"; break; }
        done <<<"$ALL_REPO_URLS"
        mkdir -p "$(dirname "$rpath")"
        # A clone left without .jj by an earlier failed run only gets the jj setup redone.
        # shellcheck disable=SC2016 # $1/$2 expand in the child shell
        if gum spin --show-error --spinner dot --title "cloning $repo..." -- bash -c '
            set -e
            [ -d "$2" ] || git clone -q "$1" "$2"
            cd "$2"
            jj git init --colocate
            jj bookmark track main --remote=origin
        ' _ "$url" "$rpath"; then
            gum style --foreground 46 "  ✓ $repo cloned + jj-initialised"
        else
            gum style --foreground 196 "  ✗ $repo: clone or jj setup failed (see above)"
            failed=1
        fi
    done
    # Root files (CLAUDE.md, justfile, .envrc) are symlinks into kleinbem/root/.
    # A differing local file is reported, not overwritten — don't fail the run.
    gum style --foreground 212 "🔗 Workspace-root links"
    bash "$ROOT/kleinbem/tools/link-root-files.sh" "$ROOT" || true
    gum style --foreground 212 "🔗 Repo agent links (CLAUDE.md -> AGENTS.md)"
    bash "$ROOT/kleinbem/tools/sync-agent-links.sh" "$ROOT" "$filter" || true
    if [ "$failed" -ne 0 ]; then
        gum style --foreground 196 --margin "1 0" "❌ Some repos failed to bootstrap; rerun to retry them."
        return 1
    fi
    gum style --foreground 46 --margin "1 0" "✅ Workspace bootstrapped."
}

# --- sync-agent-links ---
cmd_sync_agent_links() {
    local filter="${1:-}"
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🔗 Syncing agent links (CLAUDE.md -> AGENTS.md)"
    bash "$ROOT/kleinbem/tools/sync-agent-links.sh" "$ROOT" "$filter"
}

# --- init-bookmarks ---
cmd_init_bookmarks() {
    local filter="${1:-}" targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🔗 Linking local main ↔ origin/main"
    for repo in $targets; do
        local name="$repo" rpath
        rpath="$(repo_path "$repo")"
        [ -d "$rpath" ] || continue
        gum spin --spinner dot --title "$name..." -- \
            bash -c "cd '$rpath' && jj bookmark track main --remote=origin 2>&1 | grep -v 'already tracked' || true"
    done
    gum style --foreground 46 --margin "1 0" "✅ Bookmark tracking ensured."
}

# --- pull-all ---
cmd_pull_all() {
    local filter="${1:-}" targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "📥 Fetching + rebasing all repositories"
    # jj-toolbox's jj-pull does fetch+rebase+abandon-merged; only its
    # "Abandoned N commits" line is worth showing.
    for repo in $targets; do
        local name="$repo" rpath out summary
        rpath="$(repo_path "$repo")"
        [ -d "$rpath" ] || continue
        out=$(gum spin --spinner dot --title "$name..." --show-output -- \
            bash -c "cd '$rpath' && '$JJ_TOOLBOX/bin/jj-pull' 2>&1 || true")
        summary=$(printf '%s\n' "$out" | grep -E '^Abandoned [0-9]+ commit' || true)
        [ -n "$summary" ] && gum style --foreground 244 "  $name: $summary"
    done
    gum style --foreground 46 --margin "1 0" "✅ pull-all complete. Run: just jj::status-all"
}

# --- save-all ---
cmd_save_all() {
    local msg="${1:-}" filter="${2:-}"
    if [ -z "$msg" ]; then
        msg=$(gum input --header "Commit message" --placeholder "feat(...): ...")
    fi
    if [ -z "$msg" ]; then
        gum style --foreground 196 "❌ No message provided. Aborting."
        exit 1
    fi
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "💾 Saving workspace state: $msg"
    local targets
    targets=$(resolve_targets "$filter")
    local author=""
    local sec_path cfg_path
    sec_path="$(repo_path kleinbem-secrets)"
    cfg_path="$(repo_path nix-config)"
    if [ -n "${KLEINBEM_PERSONA:-}" ]; then
        # full-name/email only exist in lib/personas.nix's joined view.
        # personas/contact.nix is plain Nix (the data goes public with the
        # first commit anyway), so no sops decrypt is needed here.
        author=$(nix eval --raw --impure --expr "
            let
              lib = (import <nixpkgs> {}).lib;
              contact = import $sec_path/personas/contact.nix;
              p = import $cfg_path/lib/personas.nix { inherit lib contact; };
            in p.all.${KLEINBEM_PERSONA}.\"full-name\" + \" <\" + p.all.${KLEINBEM_PERSONA}.email + \">\"
        " 2>/dev/null)
        gum style --foreground 99 "🎭 Acting as: $author"
    fi
    # Classify dirty repos first: in a fan-out save, a repo whose ONLY change
    # is flake.lock churn gets a lockfile message instead of the unrelated
    # fan-out message. If EVERY dirty repo is lock-only, the given message is
    # kept — that's a deliberate lock bump.
    local dirty=() lockonly=() nonlock=0
    for repo in $targets; do
        local rpath summary
        rpath="$(repo_path "$repo")"
        [ -d "$rpath" ] || continue
        summary=$(cd "$rpath" 2>/dev/null && jj diff --summary 2>/dev/null) || summary=""
        if [ -n "$summary" ]; then
            dirty+=("$repo")
            if printf '%s\n' "$summary" | grep -qv 'flake\.lock$'; then
                nonlock=1
            else
                lockonly+=("$repo")
            fi
        fi
    done
    local any=0
    for repo in ${dirty[@]+"${dirty[@]}"}; do
        local name="$repo" rpath rmsg="$msg"
        rpath="$(repo_path "$repo")"
        any=1
        if [ "$nonlock" -eq 1 ] && printf '%s\n' ${lockonly[@]+"${lockonly[@]}"} | grep -qxF -- "$repo"; then
            rmsg="chore: update flake lockfiles"
        fi
        gum style --foreground 212 "  📝 $name — describing ($rmsg)..."
        # Show exactly what's being committed — a fan-out save can otherwise
        # silently scoop another session's in-flight work.
        (cd "$rpath" && jj diff --summary 2>/dev/null | sed 's/^/     /')
        local save_args=("$rmsg")
        [ -n "$author" ] && save_args=(--author "$author" "$rmsg")
        (cd "$rpath" && "$JJ_TOOLBOX/bin/jj-save" "${save_args[@]}") >/dev/null 2>&1
    done
    if [ "$any" -eq 0 ]; then
        gum style --foreground 220 --margin "1 0" "✓ Workspace clean — nothing to describe."
    else
        gum style --foreground 46 --margin "1 0" "✅ Workspace state saved."
    fi
}

# --- save (single repo, fan-out-free) ---
cmd_save() {
    local repo="${1:?repo required}" msg="${2:?message required}"
    local dir
    dir="$(repo_path "$repo")"
    [ -d "$dir" ] || { gum style --foreground 196 "❌ No such repo dir: $repo ($dir)"; exit 1; }
    local summary
    summary=$(cd "$dir" && jj diff --summary 2>/dev/null) || summary=""
    if [ -z "$summary" ]; then
        gum style --foreground 220 "✓ $repo clean — nothing to describe."
        exit 0
    fi
    printf '%s\n' "$summary" | sed 's/^/  /'
    (cd "$dir" && "$JJ_TOOLBOX/bin/jj-save" "$msg") >/dev/null 2>&1
    gum style --foreground 46 "✅ $repo described: $msg"
}

# --- sign-unsigned ---
cmd_sign_unsigned() {
    local filter="${1:-}" targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🔐 Signing unsigned commits ahead of origin"
    # Per-repo signing is jj-toolbox's jj-sign-unsigned.
    local any_done=0
    for repo in $targets; do
        local name="$repo" rpath out status
        rpath="$(repo_path "$repo")"
        [ -d "$rpath" ] || continue
        out=$(cd "$rpath" && "$JJ_TOOLBOX/bin/jj-sign-unsigned" 2>&1) && status=0 || status=$?
        if printf '%s\n' "$out" | grep -q '^Nothing to sign'; then
            continue
        fi
        any_done=1
        if [ "$status" -eq 0 ]; then
            local header rest
            header=$(printf '%s\n' "$out" | head -1)
            rest=$(printf '%s\n' "$out" | tail -n +2)
            gum style --foreground 212 "  🖊  $name — ${header,,}"
            [ -n "$rest" ] && printf '%s\n' "$rest" | sed 's/^/    ↳ /'
        else
            gum style --foreground 196 "  ⚠ rebase failed in $name — fix manually"
            printf '%s\n' "$out" | sed 's/^/    /'
        fi
    done
    if [ "$any_done" -eq 0 ]; then
        gum style --foreground 46 --margin "1 0" "✓ Nothing to sign — all ahead-of-origin commits already signed"
    else
        gum style --foreground 46 --margin "1 0" "✅ Done. Verify with: just jj::check-signatures"
    fi
}

# --- push-all ---
cmd_push_all() {
    local filter="${1:-}" targets
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "📤 Pushing all changes (verified on origin)"
    targets=$(resolve_targets "$filter")
    local failed=()
    for repo in $targets; do
        local name="$repo" rpath url
        rpath="$(repo_path "$repo")"
        url="https://github.com/$(gh_repo_of "$repo").git"
        (
        cd "$rpath" 2>/dev/null || { gum style --foreground 196 "  ❌ $name (dir missing: $rpath)"; exit 1; }
        target=$(jj log -r main --no-graph -T 'commit_id' 2>/dev/null)
        [ -z "$target" ] && { gum style --foreground 244 "  ⏭  $name (no main bookmark)"; exit 0; }
        before=$(git -c credential.helper= -c credential.helper='!gh auth git-credential' ls-remote "$url" refs/heads/main 2>/dev/null | cut -f1)
        # A described commit past main hasn't been advanced onto the
        # bookmark yet (jj-push does that itself) — only skip when there's
        # truly nothing to advance AND remote already matches.
        pending=$(jj log -r 'main..@' --no-graph -T 'description' 2>/dev/null)
        [ "$before" = "$target" ] && [ -z "$pending" ] && { gum style --foreground 244 "  ✓ $name up to date (${target:0:12})"; exit 0; }
        # jj-toolbox's jj-push does the push (and one fetch+rebase retry);
        # this loop verifies the result against origin.
        out=$("$JJ_TOOLBOX/bin/jj-push" 2>&1 || true)
        target=$(jj log -r main --no-graph -T 'commit_id' 2>/dev/null)
        after=$(git -c credential.helper= -c credential.helper='!gh auth git-credential' ls-remote "$url" refs/heads/main 2>/dev/null | cut -f1)
        if [ "$after" = "$target" ] && [ -n "$target" ]; then
            git update-ref refs/remotes/origin/main "$target" 2>/dev/null || true
            jj git import >/dev/null 2>&1 || true
            gum style --foreground 46 "  ✅ $name → ${target:0:12} (verified on origin)"
        else
            gum style --foreground 196 "  ❌ $name — remote still ${after:0:12}, NOT pushed"
            printf '%s\n' "$out" | grep -iE 'rejected|error|denied|signature|fetch first|behind|protected' | sed 's/^/     /' | head -3
            exit 1
        fi
        ) || failed+=("$name")
    done
    if [ ${#failed[@]} -gt 0 ]; then
        gum style --foreground 196 --margin "1 0" "❌ NOT pushed: ${failed[*]}"
        gum style --foreground 220 "   ↳ diverged remote → 'just jj::pull-all' then retry  ·  unsigned → 'just jj::sign-unsigned'  ·  scope → 'gh auth refresh -s workflow'"
        exit 1
    else
        gum style --foreground 46 --margin "1 0" "✅ All pushes verified on origin."
    fi
}

# --- sync (bootstrap + pull-all) ---
cmd_sync() {
    local filter="${1:-}"
    cmd_bootstrap "$filter"
    cmd_pull_all "$filter"
}

# --- sweep-merged ---
# Read-only: reports local branches other than main and whether they are on
# origin/main (detection lives in jj-toolbox's jj-sweep-merged). Never deletes:
# a heuristic false positive across the fleet is worse than one manual step.
cmd_sweep_merged() {
    local filter="${1:-}" targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🧹 Branch sweep — local branches vs. origin/main"
    local rows=("REPO	BRANCH	STATUS	DETAIL") any=0
    for repo in $targets; do
        local dir name="$repo" out
        dir="$(repo_path "$repo")"
        [ -d "$dir" ] || continue
        out=$(cd "$dir" && "$JJ_TOOLBOX/bin/jj-sweep-merged" --tsv 2>/dev/null) || continue
        [ -z "$out" ] && continue
        any=1
        while IFS=$'\t' read -r branch status detail; do
            [ -z "$branch" ] && continue
            case "$status" in
                MERGED) status="✅ MERGED" ;;
                RESIDUE) status="🗑 RESIDUE" ;;
                *) status="⚠ $status" ;;
            esac
            rows+=("$(printf '%s\t%s\t%s\t%s' "$name" "$branch" "$status" "$detail")")
        done <<<"$out"
    done
    if [ "$any" -eq 0 ]; then
        gum style --foreground 46 --margin "1 0" "✅ Every repo in scope is main-only. Nothing to sweep."
        return
    fi
    printf '%s\n' "${rows[@]}" | print_tsv_table
    gum style --foreground 220 --margin "1 0" "ℹ Read-only — nothing deleted. To clean up a flagged branch:"
    gum style --foreground 244 "   jj bookmark forget <branch>                 # local cleanup"
    gum style --foreground 244 "   jj git push --deleted                      # only if it was ever pushed to origin"
    gum style --foreground 244 "   git branch -r -D pr/<N> && jj git import   # for gh-pr-checkout residue"
}

# --- branch-all ---
cmd_branch_all() {
    # Not "name": the loop below uses $name as its own local.
    local bookmark_name="${1:?bookmark name required}" filter="${2:-}"
    gum confirm "🌿 Create bookmark '$bookmark_name' across the workspace?" || exit 0
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🌿 Creating bookmark '$bookmark_name'"
    local targets
    targets=$(resolve_targets "$filter")
    for repo in $targets; do
        local name="$repo" rpath
        rpath="$(repo_path "$repo")"
        [ -d "$rpath" ] || continue
        gum spin --spinner dot --title "$name..." -- \
            bash -c "cd '$rpath' && jj bookmark create '$bookmark_name'"
    done
    gum style --foreground 46 --margin "1 0" "✅ Bookmark created."
}

# --- workspace-new / workspace-list / workspace-gc ---
# Each session gets its own working copy at <repo>.ws/<name>/ (jj-only, no
# .git), outside repos.nix so no *-all recipe touches it.
