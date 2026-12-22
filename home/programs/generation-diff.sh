# shellcheck shell=bash
# scripts.nix sets PROFILE_DIR and GENERATION_PREFIX for each command.

generations=()
for link in "$PROFILE_DIR"/"$GENERATION_PREFIX"*-link; do
  [[ -e "$link" ]] || continue
  generation=${link#"$PROFILE_DIR/$GENERATION_PREFIX"}
  timestamp=$(stat -c %Y -- "$link" 2>&1) || {
    status=$?
    # A generation can be removed between the existence check and stat.
    [[ -e "$link" ]] || continue
    printf '%s\n' "$timestamp" >&2
    exit "$status"
  }
  printf -v row '%s\t%(%Y-%m-%d %H:%M)T  gen %s\t%s' \
    "$timestamp" "$timestamp" "${generation%-link}" "$link"
  generations+=("$row")
done
if ((${#generations[@]} < 2)); then
  echo "need at least 2 generations in $PROFILE_DIR" >&2
  exit 1
fi

# Version sort compares the timestamp first, then the generation number on ties.
selection=$(
  printf '%s\n' "${generations[@]}" | sort -Vr |
    fzf --multi=2 --delimiter=$'\t' --with-nth=2 \
      --header 'TAB to mark 2, then Enter' |
    sort -V | cut -sf3-
)
mapfile -t selectedLinks <<< "$selection"
if ((${#selectedLinks[@]} != 2)) || [[ "${selectedLinks[0]}" == "${selectedLinks[1]}" ]]; then
  echo "pick exactly 2 generations" >&2
  exit 1
fi

# A generation can be removed while fzf is open.
for link in "${selectedLinks[@]}"; do
  if [[ ! -e "$link" ]]; then
    echo "generation no longer exists: $link" >&2
    exit 1
  fi
done
nvd diff "${selectedLinks[@]}"
