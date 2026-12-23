#!/usr/bin/env bash
# Runs the registry tool at TOOL on the tree in the current folder, for the release in the environment. Prints the
# tool output and returns its exit code. Each `warning: ` line also goes to stderr as a workflow warning, so a
# caller that captures stdout still gets it in the log.
set -u

tree=(--tree . --allow mods.hcl)
mod=(--namespace "${NAMESPACE:-}" --name "${NAME:-}")

case "${KIND:-}" in
  amml-held)
    args=(hold-amml "${tree[@]}" --repo "$REPO" --version "$VERSION" --api-version "$API_VERSION"
      --game-versions "$GAME_VERSIONS")
    ;;
  mod-staged)
    if [ "$AMML" = "public" ]; then
      args=(add-mod "${tree[@]}" --repo "$REPO" "${mod[@]}" --version "$VERSION")
    else
      args=(release-mod "${tree[@]}" --repo "$REPO" "${mod[@]}" --version "$VERSION" --amml "$AMML")
    fi
    ;;
  promote) args=(promote "${tree[@]}" --repo "$REPO" --version "$VERSION") ;;
  remove-amml) args=(drop-held "${tree[@]}" --version "$VERSION") ;;
  remove-mod) args=(drop-held "${tree[@]}" "${mod[@]}" --version "$VERSION") ;;
  *)
    echo "::error::unknown kind '${KIND:-}'" >&2
    exit 1
    ;;
esac

out=$("$TOOL" "${args[@]}")
code=$?
out="${out//$'\r'/}"
if [ -n "$out" ]; then
  printf '%s\n' "$out"
  while IFS= read -r line; do
    case "$line" in
      "warning: "*) echo "::warning::${line#warning: }" >&2 ;;
    esac
  done <<< "$out"
fi
exit "$code"
