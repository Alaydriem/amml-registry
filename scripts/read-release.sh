#!/usr/bin/env bash
# Reads the release from the dispatch payload or from the manual inputs, checks its shape and writes the fields
# that its kind uses to GITHUB_OUTPUT. The payload comes from outside this repo: it only arrives in variables.
set -eu

refuse() {
  # the message can quote a refused value, and a line break there would start a new log command
  echo "::error::${1//[$'\r\n']/}"
  exit 1
}

check() {
  if ! [[ "$2" =~ $3 ]]; then
    refuse "$1 '$2' is not in the expected shape"
  fi
}

by_hand="run the Publish workflow by hand with kind mod-staged, and set amml_ref to the AMML tag or to public"
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
slug='^[a-z0-9][a-z0-9_-]*$'

if [ "${EVENT:-}" = "repository_dispatch" ]; then
  kind="${PAYLOAD_KIND:-}"; repo="${PAYLOAD_REPO:-}"; namespace="${PAYLOAD_NAMESPACE:-}"; name="${PAYLOAD_NAME:-}"
  version="${PAYLOAD_VERSION:-}"; api_version="${PAYLOAD_API_VERSION:-}"
  game_versions="${PAYLOAD_GAME_VERSIONS:-}"; amml="${PAYLOAD_AMML:-}"
  case "$kind" in
    # AMML release workflows made before the staged kinds send `amml`
    amml) kind="amml-held" ;;
    mod) refuse "a dispatch of kind mod has no AMML tag: $by_hand" ;;
    remove-*) refuse "a dispatch cannot remove a release: run the Publish workflow by hand" ;;
  esac
else
  kind="${INPUT_KIND:-}"; repo="${INPUT_REPO:-}"; namespace="${INPUT_NAMESPACE:-}"; name="${INPUT_NAME:-}"
  version="${INPUT_VERSION:-}"; api_version="${INPUT_API_VERSION:-}"
  game_versions="${INPUT_GAME_VERSIONS:-}"; amml="${INPUT_AMML_REF:-}"
fi

check kind "$kind" '^(amml-held|mod-staged|promote|remove-amml|remove-mod)$'
check repo "$repo" '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'
check version "$version" "$semver"

# a field that the kind does not use is not checked, so it must not reach GITHUB_OUTPUT
case "$kind" in
  mod-staged | remove-mod)
    check namespace "$namespace" "$slug"
    check name "$name" "$slug"
    ;;
  *) namespace=""; name="" ;;
esac
if [ "$kind" = "amml-held" ]; then
  check api_version "$api_version" '^[1-9][0-9]*$'
  check game_versions "$game_versions" '^[0-9]+(\.[0-9]+){3}(,[0-9]+(\.[0-9]+){3})*$'
else
  api_version=""; game_versions=""
fi
if [ "$kind" = "mod-staged" ]; then
  # only a person may say that a mod needs no held AMML
  if ! [[ "$amml" =~ $semver ]] && ! { [ "$amml" = "public" ] && [ "${EVENT:-}" = "workflow_dispatch" ]; }; then
    refuse "amml '$amml' is not an AMML tag: $by_hand"
  fi
else
  amml=""
fi

{
  echo "kind=$kind"; echo "repo=$repo"; echo "namespace=$namespace"; echo "name=$name"
  echo "version=$version"; echo "api_version=$api_version"; echo "game_versions=$game_versions"; echo "amml=$amml"
} >> "$GITHUB_OUTPUT"
