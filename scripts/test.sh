#!/usr/bin/env bash
# Tests read-release.sh and run-tool.sh with a stub tool. No network and no real tool.
set -u

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=0
total=0

stub="$work/tool"
cat > "$stub" <<'STUB'
#!/usr/bin/env bash
printf '[%s]' "$@"
printf '\n'
if [ -n "${STUB_LINE:-}" ]; then printf '%s\r\n' "$STUB_LINE"; fi
exit "${STUB_CODE:-0}"
STUB
chmod +x "$stub"

pass() { total=$((total + 1)); echo "ok: $1"; }
fail() {
  total=$((total + 1))
  failed=$((failed + 1))
  echo "FAIL: $1"
  shift
  printf '  %s\n' "$@"
}

# read_release [VAR=value]...; sets code, log and outputs
read_release() {
  : > "$work/output"
  log=$(env EVENT=workflow_dispatch \
    PAYLOAD_KIND= PAYLOAD_REPO= PAYLOAD_NAMESPACE= PAYLOAD_NAME= PAYLOAD_VERSION= PAYLOAD_API_VERSION= \
    PAYLOAD_GAME_VERSIONS= PAYLOAD_AMML= \
    INPUT_KIND= INPUT_REPO= INPUT_NAMESPACE= INPUT_NAME= INPUT_VERSION= INPUT_API_VERSION= INPUT_GAME_VERSIONS= \
    INPUT_AMML_REF= \
    GITHUB_OUTPUT="$work/output" "$@" bash "$here/read-release.sh" 2>&1)
  code=$?
  outputs=$(cat "$work/output")
}

# accepts NAME "kind|repo|namespace|name|version|api_version|game_versions|amml" [VAR=value]...
accepts() {
  local name="$1" want expected
  IFS='|' read -r -a want <<< "$2"
  shift 2
  expected=$(printf 'kind=%s\nrepo=%s\nnamespace=%s\nname=%s\nversion=%s\napi_version=%s\ngame_versions=%s\namml=%s' \
    "${want[0]:-}" "${want[1]:-}" "${want[2]:-}" "${want[3]:-}" "${want[4]:-}" "${want[5]:-}" "${want[6]:-}" "${want[7]:-}")
  read_release "$@"
  if [ "$code" = 0 ] && [ "$outputs" = "$expected" ]; then
    pass "$name"
  else
    fail "$name" "exit $code" "$log" "$outputs"
  fi
}

# refuses NAME "text in the message" [VAR=value]...
refuses() {
  local name="$1" text="$2"
  shift 2
  read_release "$@"
  if [ "$code" = 1 ] && [ -z "$outputs" ] && [[ "$log" == *"::error::"*"$text"* ]]; then
    pass "$name"
  else
    fail "$name" "exit $code" "$log" "$outputs"
  fi
}

amml_repo=alaydriem/amml
zoom_repo=alaydriem/amml-zoom
games=1.26.70.03,1.26.71.01

dispatch=(EVENT=repository_dispatch PAYLOAD_REPO="$zoom_repo" PAYLOAD_VERSION=26.71.1)
held_payload=(PAYLOAD_REPO="$amml_repo" PAYLOAD_API_VERSION=3 PAYLOAD_GAME_VERSIONS="$games")
mod_payload=(PAYLOAD_KIND=mod-staged PAYLOAD_NAMESPACE=alaydriem PAYLOAD_NAME=zoom)
manual=(INPUT_REPO="$zoom_repo" INPUT_VERSION=26.71.1)
manual_mod=(INPUT_KIND=mod-staged INPUT_NAMESPACE=alaydriem INPUT_NAME=zoom)
by_hand="run the Publish workflow by hand with kind mod-staged, and set amml_ref to the AMML tag or to public"

accepts "dispatch amml-held" "amml-held|$amml_repo|||26.71.1|3|$games|" \
  "${dispatch[@]}" PAYLOAD_KIND=amml-held "${held_payload[@]}"
accepts "dispatch amml means amml-held" "amml-held|$amml_repo|||26.71.1|3|$games|" \
  "${dispatch[@]}" PAYLOAD_KIND=amml "${held_payload[@]}"
accepts "dispatch mod-staged" "mod-staged|$zoom_repo|alaydriem|zoom|26.71.1|||26.71.0" \
  "${dispatch[@]}" "${mod_payload[@]}" PAYLOAD_AMML=26.71.0
accepts "dispatch promote drops unused fields" "promote|$amml_repo|||26.71.1|||" \
  "${dispatch[@]}" PAYLOAD_KIND=promote PAYLOAD_REPO=$amml_repo PAYLOAD_NAME=$'x\nkind=remove-amml'
accepts "manual amml-held" "amml-held|$amml_repo|||26.71.1|3|$games|" \
  "${manual[@]}" INPUT_KIND=amml-held INPUT_REPO=$amml_repo INPUT_API_VERSION=3 INPUT_GAME_VERSIONS=$games
accepts "manual mod-staged with a tag" "mod-staged|$zoom_repo|alaydriem|zoom|26.71.1|||26.71.0" \
  "${manual[@]}" "${manual_mod[@]}" INPUT_AMML_REF=26.71.0
accepts "manual mod-staged with public" "mod-staged|$zoom_repo|alaydriem|zoom|26.71.1|||public" \
  "${manual[@]}" "${manual_mod[@]}" INPUT_AMML_REF=public
accepts "manual promote" "promote|$amml_repo|||26.71.1|||" \
  "${manual[@]}" INPUT_KIND=promote INPUT_REPO=$amml_repo
accepts "manual remove-amml" "remove-amml|$amml_repo|||26.71.1|||" \
  "${manual[@]}" INPUT_KIND=remove-amml INPUT_REPO=$amml_repo
accepts "manual remove-mod" "remove-mod|$zoom_repo|alaydriem|zoom|26.71.1|||" \
  "${manual[@]}" INPUT_KIND=remove-mod INPUT_NAMESPACE=alaydriem INPUT_NAME=zoom

for ref in "" master refs/tags/26.71.0 1a2b3c4 26.71; do
  refuses "dispatch mod-staged with amml '$ref'" "$by_hand" "${dispatch[@]}" "${mod_payload[@]}" PAYLOAD_AMML="$ref"
  refuses "manual mod-staged with amml '$ref'" "$by_hand" "${manual[@]}" "${manual_mod[@]}" INPUT_AMML_REF="$ref"
done
refuses "dispatch mod-staged with public" "$by_hand" "${dispatch[@]}" "${mod_payload[@]}" PAYLOAD_AMML=public
refuses "dispatch mod has no AMML tag" "$by_hand" "${dispatch[@]}" PAYLOAD_KIND=mod
refuses "dispatch remove-amml" "by hand" "${dispatch[@]}" PAYLOAD_KIND=remove-amml
refuses "dispatch remove-mod" "by hand" "${dispatch[@]}" PAYLOAD_KIND=remove-mod
refuses "unknown kind" "kind 'other'" "${dispatch[@]}" PAYLOAD_KIND=other
refuses "manual old kind amml" "kind 'amml'" "${manual[@]}" INPUT_KIND=amml
refuses "bad repo" "repo" "${manual[@]}" INPUT_KIND=promote INPUT_REPO="a/b c"
refuses "bad version" "version" "${manual[@]}" INPUT_KIND=promote INPUT_VERSION=26.71.1-rc1
refuses "version with a second line" "version" "${manual[@]}" INPUT_KIND=promote INPUT_VERSION=$'26.71.1\nkind=amml-held'
refuses "amml-held without api_version" "api_version" "${manual[@]}" INPUT_KIND=amml-held INPUT_GAME_VERSIONS=$games
refuses "amml-held with bad game_versions" "game_versions" \
  "${manual[@]}" INPUT_KIND=amml-held INPUT_API_VERSION=3 INPUT_GAME_VERSIONS=1.26
refuses "mod-staged without namespace" "namespace" "${manual[@]}" INPUT_KIND=mod-staged INPUT_NAME=zoom INPUT_AMML_REF=public
refuses "remove-mod without name" "name" "${manual[@]}" INPUT_KIND=remove-mod INPUT_NAMESPACE=alaydriem

# a refused value cannot start a second log line, which the runner could read as a workflow command
for break in $'\n' $'\r'; do
  read_release "${manual[@]}" INPUT_KIND=promote INPUT_VERSION="26.71.1${break}::warning::injected"
  if [ "$code" = 1 ] && [ -z "$outputs" ] && [[ "$log" == "::error::"* ]] && [[ "$log" != *[$'\r\n']* ]]; then
    pass "a refused value with a ${break@Q} stays on one line"
  else
    fail "a refused value with a ${break@Q} stays on one line" "exit $code" "$log"
  fi
done

# run_tool [VAR=value]...; sets code, out (stdout) and err
run_tool() {
  out=$(env TOOL="$stub" KIND= REPO=$zoom_repo NAMESPACE=alaydriem NAME=zoom VERSION=26.71.1 API_VERSION=3 \
    GAME_VERSIONS=$games AMML=26.71.0 STUB_CODE=0 STUB_LINE= "$@" bash "$here/run-tool.sh" 2> "$work/err")
  code=$?
  err=$(cat "$work/err")
}

# command_is NAME "expected output" [VAR=value]...
command_is() {
  local name="$1" expected="$2"
  shift 2
  run_tool "$@"
  if [ "$code" = 0 ] && [ "$out" = "$expected" ] && [ -z "$err" ]; then
    pass "$name"
  else
    fail "$name" "exit $code" "want $expected" "got  $out" "$err"
  fi
}

tree="[--tree][.][--allow][mods.hcl]"
mod="[--namespace][alaydriem][--name][zoom]"
command_is "amml-held command" \
  "[hold-amml]${tree}[--repo][$zoom_repo][--version][26.71.1][--api-version][3][--game-versions][$games]" KIND=amml-held
command_is "mod-staged command" \
  "[release-mod]${tree}[--repo][$zoom_repo]${mod}[--version][26.71.1][--amml][26.71.0]" KIND=mod-staged
command_is "mod-staged public command" \
  "[add-mod]${tree}[--repo][$zoom_repo]${mod}[--version][26.71.1]" KIND=mod-staged AMML=public
command_is "promote command" "[promote]${tree}[--repo][$zoom_repo][--version][26.71.1]" KIND=promote
command_is "remove-amml command" "[drop-held]${tree}[--version][26.71.1]" KIND=remove-amml
command_is "remove-mod command" "[drop-held]$tree${mod}[--version][26.71.1]" KIND=remove-mod

for want in 0 10 1; do
  run_tool KIND=promote STUB_CODE=$want STUB_LINE="line from the tool"
  if [ "$code" = "$want" ] && [[ "$out" == *$'\n'"line from the tool" ]]; then
    pass "exit code $want and output come back"
  else
    fail "exit code $want and output come back" "exit $code" "$out"
  fi
done

run_tool KIND=mod-staged STUB_LINE="warning: @alaydriem/zoom: held version 1.0.0 is lower"
if [ "$code" = 0 ] && [ "$err" = "::warning::@alaydriem/zoom: held version 1.0.0 is lower" ] \
  && [[ "$out" != *"::warning::"* ]] && [[ "$out" == *$'\n'"warning: @alaydriem/zoom: held"* ]]; then
  pass "a warning line goes to the log and not to the output"
else
  fail "a warning line goes to the log and not to the output" "exit $code" "out $out" "err $err"
fi

run_tool KIND=other
if [ "$code" = 1 ] && [ -z "$out" ] && [[ "$err" == *"::error::"*"other"* ]]; then
  pass "unknown kind does not run the tool"
else
  fail "unknown kind does not run the tool" "exit $code" "$out" "$err"
fi

echo "$((total - failed)) of $total cases passed"
[ "$failed" = 0 ]
