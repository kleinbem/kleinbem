# shellcheck shell=bash
# Workspace lifecycle, abandon-merged, and clean commands.

cmd_workspace_new() {
    local repo="${1:?repo required}" name="${2:-}"
    shift; [ $# -gt 0 ] && shift
    # Anything left (e.g. `-r <change-id>`) is handed to jj-ws-new as is.
    local dir
    dir="$(repo_path "$repo")"
    [ -d "$dir" ] || { gum style --foreground 196 "❌ No such repo dir: $repo ($dir)"; exit 1; }
    # Resolve the name here (rather than letting jj-ws-new auto-generate
    # one) so this can print the exact path without parsing its output.
    [ -z "$name" ] && name="ws-$(date +%H%M%S)-$RANDOM"
    local ws_path="${dir}.ws/$name"
    if (cd "$dir" && "$JJ_TOOLBOX/bin/jj-ws-new" "$name" "$@") >/dev/null 2>&1; then
        gum style --foreground 46 --margin "1 0" "✅ Workspace '$name' ready — cd here and work:"
        gum style --foreground 212 "   cd $ws_path"
    else
        gum style --foreground 196 "❌ jj workspace add failed — is trunk tracked here? Try: just jj::init-bookmarks $repo"
        exit 1
    fi
}

cmd_workspace_list() {
    local filter="" only="" targets any=0
    while [ $# -gt 0 ]; do
        case "$1" in
        --name) only="${2:?}"; shift 2 ;;
        *) filter="$1"; shift ;;
        esac
    done
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🗂  Agent workspaces"
    local rows=("REPO	WORKSPACE	@ STATE	DIR")
    for repo in $targets; do
        local dir out
        dir="$(repo_path "$repo")"
        [ -d "$dir" ] || continue
        out=$(cd "$dir" && "$JJ_TOOLBOX/bin/jj-ws-list" --tsv 2>/dev/null) || continue
        [ -z "$out" ] && continue
        while IFS=$'\t' read -r wname state wroot; do
            [ -z "$wname" ] && continue
            [ -n "$only" ] && [ "$wname" != "$only" ] && continue
            any=1
            rows+=("$(printf '%s\t%s\t%.40s\t%s' "$repo" "$wname" "$state" "$wroot")")
        done <<<"$out"
    done
    if [ "$any" -eq 0 ]; then
        gum style --foreground 46 --margin "1 0" "✓ No agent workspaces open."
    else
        printf '%s\n' "${rows[@]}" | print_tsv_table
    fi
}

# --name WS reaps only workspaces called WS. Naming one says its work is
# done, so the age minimum drops to 0 unless --hours is given.
cmd_workspace_gc() {
    local filter="" hours="" only=""
    while [ $# -gt 0 ]; do
        case "$1" in
        --hours) hours="${2:?}"; shift 2 ;;
        --name) only="${2:?}"; shift 2 ;;
        *) filter="$1"; shift ;;
        esac
    done
    [ -z "$hours" ] && { [ -n "$only" ] && hours=0 || hours=4; }
    local name_args=()
    [ -n "$only" ] && name_args=(--name "$only")
    local targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🧹 Agent workspace GC (age ≥ ${hours}h, no unmerged work or unsaved edits)"
    # The reap decision is jj-toolbox's jj-ws-gc; this sums the totals.
    local reaped=0 kept=0
    for repo in $targets; do
        local dir out
        dir="$(repo_path "$repo")"
        [ -d "$dir" ] || continue
        out=$(cd "$dir" && "$JJ_TOOLBOX/bin/jj-ws-gc" --hours "$hours" "${name_args[@]}" 2>&1) || true
        [ -z "$out" ] && continue
        while IFS= read -r line; do
            case "$line" in
                reaped\ *)
                    gum style --foreground 46 "  ✓ reaped $repo/${line#reaped }"
                    ;;
                "GC done:"*)
                    local r k
                    r=$(printf '%s' "$line" | grep -oE '^GC done: [0-9]+' | grep -oE '[0-9]+')
                    k=$(printf '%s' "$line" | grep -oE '[0-9]+ kept' | grep -oE '[0-9]+')
                    reaped=$((reaped + r))
                    kept=$((kept + k))
                    ;;
            esac
        done <<<"$out"
    done
    gum style --foreground 46 --margin "1 0" "✅ GC done: $reaped reaped, $kept kept (unmerged work, unsaved edits, or too new)."
}

# --- abandon-merged ---
# Fleet-wide fan-out of jj-toolbox's jj-abandon-merged (which holds the proof
# logic), with a REPO column and totals.
cmd_abandon_merged() {
    local filter="" dry=0
    while [ $# -gt 0 ]; do
        case "$1" in
        --dry-run) dry=1; shift ;;
        *) filter="$1"; shift ;;
        esac
    done
    local targets title="🧽 Abandoning local copies of merged changes"
    [ "$dry" -eq 1 ] && title="🧽 Local copies of merged changes (dry run)"
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "$title"
    local rows=("REPO	REASON	COMMIT	SUBJECT") n=0 repos=0
    for repo in $targets; do
        local dir out flag=""
        dir="$(repo_path "$repo")"
        [ -d "$dir" ] || continue
        [ "$dry" -eq 1 ] && flag="--dry-run"
        # shellcheck disable=SC2086 # $flag is intentionally empty or one flag
        out=$(cd "$dir" && "$JJ_TOOLBOX/bin/jj-abandon-merged" --tsv $flag 2>/dev/null) || continue
        [ -z "$out" ] && continue
        repos=$((repos + 1))
        while IFS=$'	' read -r why commit subject; do
            [ -z "$why" ] && continue
            n=$((n + 1))
            rows+=("$(printf '%s	%s	%s	%.60s' "$repo" "$why" "$commit" "$subject")")
        done <<<"$out"
    done
    if [ "$n" -eq 0 ]; then
        gum style --foreground 46 --margin "1 0" "✓ No local copy of a merged change anywhere in scope."
        return
    fi
    printf '%s
' "${rows[@]}" | column -t -s "$(printf '	')"
    if [ "$dry" -eq 1 ]; then
        gum style --foreground 220 --margin "1 0" "Dry run — $n commit(s) in $repos repo(s) would be abandoned. Run without --dry-run to do it."
    else
        gum style --foreground 46 --margin "1 0" "✅ Abandoned $n commit(s) in $repos repo(s). Undo per repo: jj op undo"
    fi
}

# --- clean ---
# One table answering "is the fleet clean enough to start new work?". GitHub
# data (PRs, issues, extra branches) comes from ONE GraphQL request; nothing
# here fetches, though jj log/diff may snapshot a dirty working copy. Below
# it, Claude settings files with permission rules (claude-settings-audit.sh);
# only settings.local.json is info-only. Open issues never count against the
# verdict.
CLEAN_ALLOWED_BRANCHES="main production" # long-lived branches that never count as clutter

cmd_clean() {
    local filter="" local_only=0 strict=0
    while [ $# -gt 0 ]; do
        case "$1" in
        --local) local_only=1; shift ;;
        --strict) strict=1; shift ;;
        *) filter="$1"; shift ;;
        esac
    done
    local targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🧼 Fleet clean check"

    declare -A gh_prs gh_issues gh_branches
    local repo i
    if [ "$local_only" -eq 0 ]; then
        local q="" json=""
        i=0
        for repo in $targets; do
            local ghrepo owner reponame
            ghrepo=$(gh_repo_of "$repo")
            owner="${ghrepo%%/*}"
            reponame="${ghrepo#*/}"
            q+="r$i: repository(owner:\"$owner\", name:\"$reponame\") { pullRequests(states:OPEN){totalCount} issues(states:OPEN){totalCount} refs(refPrefix:\"refs/heads/\", first:100){nodes{name}} } "
            i=$((i + 1))
        done
        json=$(gum spin --spinner dot --title "Querying GitHub..." --show-output -- \
            gh api graphql -f query="{ $q }" 2>/dev/null) || json=""
        i=0
        for repo in $targets; do
            if [ -n "$json" ]; then
                gh_prs[$repo]=$(jq -r ".data.r$i.pullRequests.totalCount // \"?\"" <<<"$json")
                gh_issues[$repo]=$(jq -r ".data.r$i.issues.totalCount // \"?\"" <<<"$json")
                gh_branches[$repo]=$( (jq -r ".data.r$i.refs.nodes[].name" <<<"$json" || true) \
                    | grep -vxF -f <(tr ' ' '\n' <<<"$CLEAN_ALLOWED_BRANCHES") | paste -sd, - || true)
            else
                gh_prs[$repo]="?"
                gh_issues[$repo]="?"
                gh_branches[$repo]="?"
            fi
            i=$((i + 1))
        done
    fi

    local n_repos=0 n_dirty=0 n_dirtyfiles=0 n_ahead=0 n_conflicts=0 n_ws=0 n_prs=0 n_issues=0 n_branches=0 n_unclean=0
    local rows=()
    if [ "$local_only" -eq 1 ]; then
        rows+=("$(printf 'REPO\tWORKING COPY\tNOT IN MAIN\tCONFLICTS\tJJ WS\tOK')")
    else
        rows+=("$(printf 'REPO\tWORKING COPY\tNOT IN MAIN\tCONFLICTS\tJJ WS\tPRs\tISSUES\tEXTRA BRANCHES\tOK')")
    fi
    for repo in $targets; do
        local dir change state ahead_raw ahead=0 files=0 conflicts=0 ws=0 wc ok=1 n
        dir="$(repo_path "$repo")"
        n_repos=$((n_repos + 1))
        if [ ! -d "$dir" ]; then
            wc="(not cloned)"; ahead="-"; conflicts="-"; ws="-"
        else
            IFS=$'\t' read -r change state ahead_raw < <(cd "$dir" && "$JJ_TOOLBOX/bin/jj-ahead" --tsv 2>/dev/null) || ahead_raw="?"
            : "$change" "$ahead_raw"
            # Everything not in trunk: this @, other workspaces, orphaned heads.
            # jj-ahead only sees trunk()..@ of the default workspace.
            ahead=$(cd "$dir" && jj log -r 'mutable() & ~empty()' --no-graph -T '"x\n"' 2>/dev/null | grep -c . || true)
            files=$(cd "$dir" && jj diff -r @ --summary 2>/dev/null | grep -c . || true)
            conflicts=$(cd "$dir" && jj log -r 'conflicts() & mutable()' --no-graph -T '"x\n"' 2>/dev/null | grep -c . || true)
            ws=$(cd "$dir" && jj workspace list -T 'name ++ "\n"' 2>/dev/null | grep -vc '^default$' || true)
            local plural="s"
            [ "$files" -eq 1 ] && plural=""
            if [ "$files" -eq 0 ]; then
                wc="✓"
            elif [ "$state" = "UNDESCRIBED" ]; then
                wc="⚠ $files file$plural, undescribed"
            else
                wc="📝 $files file$plural, described"
            fi
            [ "$files" -gt 0 ] && { n_dirty=$((n_dirty + 1)); n_dirtyfiles=$((n_dirtyfiles + files)); ok=0; }
            [ "$ahead" -gt 0 ] && { n_ahead=$((n_ahead + ahead)); ok=0; }
            [ "$conflicts" -gt 0 ] && { n_conflicts=$((n_conflicts + conflicts)); ok=0; }
            [ "$ws" -gt 0 ] && { n_ws=$((n_ws + ws)); ok=0; }
            [ "$ahead" -eq 0 ] && ahead="-"
            [ "$conflicts" -eq 0 ] && conflicts="-"
            [ "$ws" -eq 0 ] && ws="-"
        fi
        local prs issues branches
        if [ "$local_only" -eq 0 ]; then
            prs="${gh_prs[$repo]}"; issues="${gh_issues[$repo]}"; branches="${gh_branches[$repo]}"
            case "$prs" in ''|'?'|0) : ;; *) n_prs=$((n_prs + prs)); ok=0 ;; esac
            case "$issues" in ''|'?'|0) : ;; *) n_issues=$((n_issues + issues)) ;; esac
            if [ -n "$branches" ] && [ "$branches" != "?" ]; then
                n_branches=$((n_branches + $(tr ',' '\n' <<<"$branches" | grep -c .)))
                ok=0
            fi
            [ "$prs" = "0" ] && prs="-"
            [ "$issues" = "0" ] && issues="-"
            [ -z "$branches" ] && branches="-"
        fi
        [ "$ok" -eq 0 ] && n_unclean=$((n_unclean + 1))
        local mark="✅"
        [ "$ok" -eq 0 ] && mark="⚠"
        if [ "$local_only" -eq 1 ]; then
            rows+=("$(printf '%s\t%s\t%s\t%s\t%s\t%s' "$repo" "$wc" "$ahead" "$conflicts" "$ws" "$mark")")
        else
            rows+=("$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' "$repo" "$wc" "$ahead" "$conflicts" "$ws" "$prs" "$issues" "$branches" "$mark")")
        fi
    done
    printf '%s\n' "${rows[@]}" | column -t -s "$(printf '\t')"

    local claude_rows="" n_claude=0 n_claude_attn=0 claude_incomplete=0
    # A failed scan (unreadable dir, missing script) must not read as clean.
    local claude_roots=("$ROOT")
    [ -d "$ROOT/../kleinbem-dev" ] && claude_roots+=("$ROOT/../kleinbem-dev")
    claude_rows=$(bash "$ROOT/kleinbem/tools/claude-settings-audit.sh" "${claude_roots[@]}" 2>/dev/null) || claude_incomplete=1
    if [ -n "$filter" ] && [ -n "$claude_rows" ]; then
        # Keep rows under a targeted repo or its workspaces (checking both repo keys and resolved dirnames).
        local target_patterns="$targets"
        for t in $targets; do
            local rdir
            rdir=$(basename "$(repo_path "$t")")
            [ "$rdir" != "$t" ] && target_patterns+=" $rdir"
        done
        claude_rows=$(awk -F'\t' -v t="$target_patterns" 'BEGIN { n = split(t, r, /[[:space:]]+/) }
            { for (i = 1; i <= n; i++) if (r[i] != "" && (index($3, r[i] "/") == 1 || index($3, r[i] ".ws/") == 1)) { print; next } }' <<<"$claude_rows")
    fi
    if [ -n "$claude_rows" ]; then
        n_claude=$(grep -c . <<<"$claude_rows" || true)
        n_claude_attn=$(awk -F'\t' '$1 != "local"' <<<"$claude_rows" | grep -c . || true)
        echo
        gum style --foreground 212 "Claude Code permission rules outside the managed policy"
        { printf 'KIND\tRULES\tFILE\n'; printf '%s\n' "$claude_rows"; } | column -t -s "$(printf '\t')"
    fi

    echo
    local summary="repos: $n_repos · dirty working copies: $n_dirty ($n_dirtyfiles files) · commits not in main: $n_ahead · conflicts: $n_conflicts · jj workspaces: $n_ws"
    [ "$local_only" -eq 0 ] && summary+=" · open PRs: $n_prs · extra branches: $n_branches · open issues: $n_issues (info only)"
    summary+=" · claude rule files: $n_claude ($n_claude_attn to move)"
    [ "$claude_incomplete" -eq 1 ] && summary+=" · claude scan INCOMPLETE"
    gum style --foreground 245 "$summary"
    if [ "$n_unclean" -eq 0 ] && [ "$n_claude_attn" -eq 0 ] && [ "$claude_incomplete" -eq 0 ]; then
        gum style --foreground 46 "✅ ALL CLEAN — safe to start new work."
    else
        [ "$n_unclean" -gt 0 ] && gum style --foreground 214 "⚠ $n_unclean of $n_repos repos need attention before starting new work."
        [ "$n_claude_attn" -gt 0 ] && gum style --foreground 214 "⚠ $n_claude_attn Claude settings file(s) hold rules outside the managed policy."
        [ "$claude_incomplete" -eq 1 ] && gum style --foreground 214 "⚠ The Claude settings scan failed or was partial (unreadable directory?); its list may be incomplete."
        gum style --foreground 245 "   dirty → just save-all / diff-all · not in main → just abandon-merged (proven copies) then push-all · workspaces → just jj::ws-list / ws-gc · PRs/branches → gh pr list / just sweep-merged · claude rules → nix-config modules/nixos/files/claude-code-policy.json, then delete the file (workspace copies go with ws-gc or a rebase onto main)"
        [ "$strict" -eq 1 ] && return 1
    fi
    return 0
}

