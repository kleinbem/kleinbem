# shellcheck shell=bash
# Status, remote PR/CI, diff, and signature audit commands.

cmd_status_all() {
    local filter="${1:-}" targets
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "📊 Workspace Status (jj)"
    # Per-repo state comes from jj-toolbox's jj-ahead; this adds the REPO column.
    {
        printf "REPO\tCHANGE\t@ STATE\tAHEAD OF ORIGIN\n"
        for repo in $targets; do
            local dir
            dir="$(repo_path "$repo")"
            local name="$repo" change state ahead ready_part undesc_part
            [ -d "$dir" ] || continue
            IFS=$'\t' read -r change state ahead < <(cd "$dir" && "$JJ_TOOLBOX/bin/jj-ahead" --tsv 2>/dev/null) || continue
            [ -z "$change" ] && continue
            case "$state" in
                "(empty)") : ;;
                UNDESCRIBED) state="⚠ undescribed" ;;
                *) state="📝 $state" ;;
            esac
            case "$ahead" in
                none) ahead="(none)" ;;
                *,*)
                    # "N ready, M undescribed" -> "📝N ⚠M (mixed)"
                    ready_part="${ahead%%,*}"
                    undesc_part="${ahead#*, }"
                    ahead="📝${ready_part%% *} ⚠${undesc_part%% *} (mixed)"
                    ;;
                *undescribed) ahead="⚠ $ahead" ;;
                *ready) ahead="📝 $ahead" ;;
            esac
            printf "%s\t%s\t%s\t%s\n" "$name" "$change" "$state" "$ahead"
        done
    } | column -t -s $'\t'
}

# --- remote-status ---
cmd_remote_status() {
    local filter="${1:-}" targets out
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "📡 Remote Workspace Status (GitHub)"
    export ROOT targets JJ_TOOLBOX
    # shellcheck disable=SC2016 # single-quoted on purpose: $targets/$repo/etc are expanded by the child bash -c, not here
    out=$(gum spin --spinner dot --title "Querying GitHub..." --show-output -- bash -c '
        {
            printf "REPO\tMAIN\tCI\tPRs\tISSUES\n"
            for repo in $targets; do
                name="$repo"
                ghrepo=$(gh_repo_of "$repo")
                rpath=$(repo_path "$repo")
                sha=$(git -C "$rpath" rev-parse --short origin/main 2>/dev/null || echo "?")
                ci=$(gh run list --repo "$ghrepo" --branch main --limit 1 --json conclusion,status \
                    --jq ".[0] | if .status==\"in_progress\" then \"🔄\" elif .conclusion==\"success\" then \"✅\" elif .conclusion==\"failure\" then \"❌\" elif .conclusion==\"cancelled\" then \"⏹\" else \"?\" end" 2>/dev/null || echo "—")
                prs=$(gh pr list --repo "$ghrepo" --state open --json number --jq "length" 2>/dev/null || echo "?")
                issues=$(gh issue list --repo "$ghrepo" --state open --json number --jq "length" 2>/dev/null || echo "?")
                printf "%s\t%s\t%s\t%s\t%s\n" "$name" "$sha" "$ci" "$prs" "$issues"
            done
        }
    ')
    echo "$out" | print_tsv_table
}

# --- remote-prs ---
cmd_remote_prs() {
    local filter="${1:-}" targets out n
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🔀 Open PRs across the workspace"
    export targets
    # shellcheck disable=SC2016 # single-quoted on purpose: $targets/$repo/etc are expanded by the child bash -c, not here
    out=$(gum spin --spinner dot --title "Fetching PRs..." --show-output -- bash -c '
        {
            printf "REPO\t#\tTITLE\tAUTHOR\n"
            for repo in $targets; do
                name="$repo"
                ghrepo=$(gh_repo_of "$repo")
                gh pr list --repo "$ghrepo" --state open --json number,title,author \
                    --jq ".[] | \"$name\t#\(.number)\t\(.title)\t@\(.author.login)\"" 2>/dev/null || true
            done
        }
    ')
    n=$(echo "$out" | tail -n +2 | grep -c .)
    if [ "$n" -eq 0 ]; then
        gum style --foreground 46 "✓ No open PRs anywhere."
    else
        echo "$out" | print_tsv_table
    fi
}

# --- remote-ci ---
cmd_remote_ci() {
    local limit="${1:-5}" filter="${2:-}" targets out
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🚦 Recent CI runs (last $limit per repo)"
    export targets limit
    # shellcheck disable=SC2016 # single-quoted on purpose: $targets/$repo/etc are expanded by the child bash -c, not here
    out=$(gum spin --spinner dot --title "Fetching CI runs..." --show-output -- bash -c '
        {
            printf "REPO\tSTATUS\tWORKFLOW\tTITLE\n"
            for repo in $targets; do
                name="$repo"
                ghrepo=$(gh_repo_of "$repo")
                gh run list --repo "$ghrepo" --limit "$limit" --json conclusion,status,name,displayTitle \
                    --jq ".[] | \"$name\t\(if .status==\"in_progress\" then \"🔄\" elif .status==\"queued\" then \"⏳\" elif .conclusion==\"success\" then \"✅\" elif .conclusion==\"failure\" then \"❌\" elif .conclusion==\"cancelled\" then \"⏹\" elif .conclusion==\"skipped\" then \"⏭\" else \"?\" end)\t\(.name)\t\(.displayTitle)\"" 2>/dev/null || true
            done
        }
    ')
    echo "$out" | print_tsv_table
}

# --- diff-all ---
cmd_diff_all() {
    local filter="${1:-}"
    shift || true
    local targets any=0
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🔍 Workspace diff (per-repo, dirty only)"
    for repo in $targets; do
        local name="$repo" dir
        dir="$(repo_path "$repo")"
        [ -d "$dir" ] || continue
        if [ -n "$(cd "$dir" && jj diff --summary 2>/dev/null)" ]; then
            any=1
            gum style --foreground 212 --padding "0 1" --margin "1 0 0 0" "📦 $name"
            (cd "$dir" && jj diff "$@")
        fi
    done
    if [ "$any" -eq 0 ]; then
        gum style --foreground 46 --margin "1 0" "✓ Workspace clean — no uncommitted changes anywhere."
    fi
}

# --- check-signatures ---
cmd_check_signatures() {
    local filter="${1:-}" targets any_unsigned=0 any_unverified=0
    targets=$(resolve_targets "$filter")
    gum style --border normal --padding "0 2" --border-foreground 212 --foreground 212 "🔐 Signature audit (commits ahead of origin/main)"
    # Per-repo audit is jj-toolbox's jj-check-signatures; this folds it into one table.
    local rows=("REPO	COMMITS	STATUS	DETAIL")
    for repo in $targets; do
        local name="$repo" dir out status ahead detail
        dir="$(repo_path "$repo")"
        [ -d "$dir" ] || continue
        out=$(cd "$dir" && "$JJ_TOOLBOX/bin/jj-check-signatures" 2>&1) && status=0 || status=$?
        ahead=$(printf '%s\n' "$out" | tail -n +2 | grep -c '.' || true)
        if [ "$status" -ne 0 ]; then
            detail=$(printf '%s\n' "$out" | grep -m1 'UNSIGNED' || echo "—")
            rows+=("$(printf '%s\t%s\t%s\t%s' "$name" "$ahead" "❌ UNSIGNED" "$detail")")
            any_unsigned=1
        elif printf '%s\n' "$out" | grep -q 'unverified'; then
            rows+=("$(printf '%s\t%s\t%s\t%s' "$name" "$ahead" "⚠ unverified" "—")")
            any_unverified=1
        elif printf '%s\n' "$out" | grep -q 'nothing to check'; then
            rows+=("$(printf '%s\t0\t✓ none\t—' "$name")")
        else
            rows+=("$(printf '%s\t%s\t✓ all signed\t—' "$name" "$ahead")")
        fi
    done
    printf '%s\n' "${rows[@]}" | print_tsv_table
    if [ "$any_unsigned" -eq 1 ]; then
        gum style --foreground 196 --margin "1 0" "🔧 Fix unsigned with: just jj::sign-unsigned"
        exit 1
    elif [ "$any_unverified" -eq 1 ]; then
        gum style --foreground 220 --margin "1 0" "ℹ Unverified ≠ rejected. Push will likely succeed; local mismatch is cosmetic."
    else
        gum style --foreground 46 --margin "1 0" "✅ All ahead-of-origin commits are signed and verified"
    fi
}

# --- bootstrap ---
