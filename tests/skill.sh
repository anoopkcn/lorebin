#!/bin/sh
set -eu
bin=$(realpath "$1")
guide=$(realpath skills/lorebin/SKILL.md)
stubs=$(realpath tests/skill)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export HOME="$tmp/home"
export XDG_DATA_HOME="$tmp/data"
unset CODEX_HOME CLAUDE_CONFIG_DIR PI_CODING_AGENT_DIR OPENCODE_CONFIG_DIR
mkdir "$HOME" bin

expect_invalid() {
    code=0
    "$bin" skill "$@" >out 2>err || code=$?
    test "$code" = 2
    test ! -s out
}

expect_invalid --setup --agent unknown
expect_invalid --remove --force
expect_invalid --status --dry-run
expect_invalid show
expect_invalid --setup --status
expect_invalid --project records
expect_invalid --setup --root .

expect_conflict() {
    code=0
    "$bin" skill "$@" --json >out 2>err || code=$?
    test "$code" = 4
    jq -e '.result.conflict and any(.result.steps[]; .change == "conflict")' out >/dev/null
}

setup_help=$("$bin" skill --help)
printf '%s\n' "$setup_help" | grep -q -- '--force'
printf '%s\n' "$setup_help" | grep -q -- '--setup'
printf '%s\n' "$setup_help" | grep -q -- '--remove'
test ! -e .agents
"$bin" skill --help --json | jq -e '.result | contains("--status")' >/dev/null
expect_invalid unknown

sed -n '/^# /,$p' "$guide" >body.md
test -s body.md
"$bin" skill | cmp - body.md
"$bin" skill --json | jq -j '.result' | cmp - body.md

PATH="$tmp/bin" "$bin" skill --setup --dry-run --json | jq -e '
    .version == 1 and .result.dry_run and [.result.steps[].agents] == [["codex","pi","opencode"]]' >/dev/null
test ! -e "$HOME/.agents"
for agent in opencode claude agy; do
    touch "bin/$agent"
    chmod +x "bin/$agent"
done
PATH="$tmp/bin" "$bin" skill --setup --json | jq -e '
    (.result.steps | length == 5) and all(.result.steps[]; .change == "install") and
    [.result.steps[] | select(.hook) | .agents] == [["claude"],["antigravity"]]' >/dev/null
jq -e '. == {lorebin: {SessionStart: [{type: "command", command: "lorebin skill --hook --agent antigravity"}]}}' "$HOME/.gemini/config/hooks.json" >/dev/null
test ! -e "$HOME/.codex"
settings="$HOME/.claude/settings.json"
hook='lorebin skill --hook 2>/dev/null || true'
jq -e --arg hook "$hook" '. == {hooks: {SessionStart: [{hooks: [{type: "command", command: $hook}]}]}}' "$settings" >/dev/null
shared="$HOME/.agents/skills/lorebin/SKILL.md"
claude="$HOME/.claude/skills/lorebin/SKILL.md"
cmp "$shared" "$claude"
cmp "$shared" "$HOME/.gemini/config/skills/lorebin/SKILL.md"
cmp "$guide" "$shared"
test "$(ls -A "${shared%/*}")" = SKILL.md
"$bin" skill --setup --agent codex --agent pi --agent opencode --no-hook --json | jq -e '
    [.result.steps[].change] == ["none"]' >/dev/null
test ! -e "$HOME/.codex"
"$bin" skill --setup --agent codex --agent pi --agent opencode >out
grep -Fq 'codex hook         [installed]' out
grep -Fq 'Codex skips a new or changed hook until you approve it.' out
codex_hook='{type: "command", command: $hook, commandWindows: "lorebin skill --hook", timeout: 5, statusMessage: "Checking for Lorebin records"}'
jq -e --arg hook "$hook" ".hooks.SessionStart == [{hooks: [$codex_hook]}]" "$HOME/.codex/hooks.json" >/dev/null
"$bin" skill --setup --agent codex | grep -Fq 'Codex skips' && exit 1
jq --arg hook "lorebin skill hook 2>/dev/null || true" '.hooks.SessionStart = [{hooks: [{type: "command", command: "other"}, {type: "command", command: $hook}]}]' "$HOME/.codex/hooks.json" >old.json
cp old.json "$HOME/.codex/hooks.json"
"$bin" skill --status --agent codex | grep -Fq 'codex hook         [outdated]'
"$bin" skill --setup --agent codex >out
grep -Fq 'codex hook         [upgraded]' out
grep -Fq 'Codex skips' out
jq -e --arg hook "$hook" ".hooks.SessionStart == [{hooks: [{type: \"command\", command: \"other\"}, $codex_hook]}]" "$HOME/.codex/hooks.json" >/dev/null
"$bin" skill --remove --agent codex --dry-run | grep -Fq 'codex hook         [would remove]'
jq --arg hook "$hook" '.hooks.SessionStart = [{hooks: [.hooks.SessionStart[0].hooks[1]]}]' "$HOME/.codex/hooks.json" >new.json
cp new.json "$HOME/.codex/hooks.json"
"$bin" skill --status --json | jq -e 'all(.result.steps[]; .state == "current")' >/dev/null

mkdir -p checkout/src
(
    cd checkout
    "$bin" project --init >/dev/null
    test ! -e AGENTS.md
    test ! -e .agents
    cd src
    "$bin" project --json | jq -e --arg root "$(cd .. && pwd -P)" '.result.path == $root' >/dev/null
)

"$bin" skill --remove --agent opencode --dry-run | grep -Fq 'codex,pi,opencode  [would remove]'
test -f "$shared"

sed 's/^# Lorebin$/# Local guide/' "$claude" >edited
cp "$stubs/v1.md" "$shared"
cp edited "$claude"
"$bin" skill --status --agent claude --json | jq -e '.result.steps[0].state == "unmanaged"' >/dev/null
"$bin" skill --status --agent pi | grep -Fq 'codex,pi,opencode  [outdated]'
"$bin" skill --setup --agent opencode --dry-run | grep -Fq 'codex,pi,opencode  [would upgrade]'
cmp "$shared" "$stubs/v1.md"
expect_conflict --setup --agent codex --agent claude
expect_conflict --remove
cmp "$shared" "$stubs/v1.md"
cmp "$claude" edited
set -- "$stubs"/v*.md
for version in v0.14.3 v0.16.4; do
    if git -C "$stubs" show "$version:skills/lorebin/SKILL.md" >"$version.md" 2>/dev/null; then
        set -- "$@" "$version.md"
    fi
done
for legacy in "$@"; do
    cp "$legacy" "$shared"
    "$bin" skill --setup --agent codex --agent pi --json | jq -e '
        [.result.steps[] | [.hook, .state, .change]] == [[false, "outdated", "upgrade"], [true, "current", "none"]]' >/dev/null
    cmp "$shared" "$HOME/.gemini/config/skills/lorebin/SKILL.md"
done
cp "$shared" "$claude"
echo changed >>"$claude"
expect_conflict --setup --agent claude
expect_conflict --remove --agent claude
grep -q changed "$claude"
"$bin" skill --setup --agent claude --force >/dev/null
cmp "$shared" "$claude"
cp "$stubs/v1.md" "$claude"
touch "$HOME/.claude/skills/lorebin/notes"
"$bin" skill --remove >/dev/null
test ! -d "$HOME/.agents/skills/lorebin"
test ! -e "$claude"
test -f "$HOME/.claude/skills/lorebin/notes"
"$bin" skill --remove --json | jq -e 'all(.result.steps[]; .state == "missing")' >/dev/null
test ! -e "$settings"
test ! -e "$HOME/.codex/hooks.json"
test ! -e "$HOME/.gemini/config/hooks.json"

cat >"$settings" <<'EOF2'
{
  "env": {"RATE": 1.50, "BIG": 12345678901234567890},
  "hooks": {"SessionStart": [{"hooks": [{"type": "command", "command": "other", "timeout": 5}]}]},
  "enabledPlugins": {}
}
EOF2
chmod 600 "$settings"
cp "$settings" settings.json
"$bin" skill --setup --agent claude --dry-run | grep -Fq 'claude hook  [would install]'
cmp "$settings" settings.json
"$bin" skill --setup --agent claude --no-hook --json | jq -e '[.result.steps[].hook] == [false]' >/dev/null
cmp "$settings" settings.json
"$bin" skill --setup --agent claude --json | jq -e '[.result.steps[] | [.hook, .change]] == [[false, "none"], [true, "install"]]' >/dev/null
jq -e --arg hook "$hook" '[.hooks.SessionStart[].hooks[].command] == ["other", $hook] and (keys_unsorted == ["env", "hooks", "enabledPlugins"])' "$settings" >/dev/null
grep -Fq '"RATE": 1.50,' "$settings"
grep -Fq '"BIG": 12345678901234567890' "$settings"
test "$(ls -l "$settings" | cut -c1-10)" = '-rw-------'
"$bin" skill --status --agent claude | grep -Fq 'claude hook  [current]'
"$bin" skill --setup --agent claude --json | jq -e 'all(.result.steps[]; .change == "none")' >/dev/null
"$bin" skill --remove --agent claude --no-hook >/dev/null
jq -e --arg hook "$hook" 'any(.hooks.SessionStart[].hooks[]; .command == $hook)' "$settings" >/dev/null
"$bin" skill --remove --agent claude | grep -Fq 'claude hook  [removed]'
test "$(jq -S . "$settings")" = "$(jq -S . settings.json)"

for broken in '{"hooks": ' '[]' '{"hooks": {"SessionStart": {}}}'; do
    printf '%s\n' "$broken" >"$settings"
    cp "$settings" settings.json
    expect_conflict --setup --agent claude
    "$bin" skill --setup --agent claude 2>/dev/null | grep -Fq 'claude hook  [unsupported file]'
    "$bin" skill --setup --agent claude 2>/dev/null | grep -Fq -- '--no-hook'
    cmp "$settings" settings.json
    test ! -e "$claude"
done
rm "$settings"
ln -s "$tmp/settings.json" "$settings"
expect_conflict --setup --agent claude
expect_conflict --remove --agent claude
cmp "$tmp/settings.json" "$settings"
test -L "$settings"
"$bin" skill --setup --agent claude --no-hook >/dev/null
"$bin" skill --remove --agent claude --no-hook >/dev/null
rm "$settings"
: >"$settings"
"$bin" skill --setup --agent claude >/dev/null
jq -e '.hooks.SessionStart | length == 1' "$settings" >/dev/null
"$bin" skill --remove --agent claude >/dev/null

hooks="$HOME/.gemini/config/hooks.json"
echo '{"other": {"Stop": [{"command": "true"}]}, "lorebin": {"SessionStart": [{"command": "mine"}]}}' >"$hooks"
cp "$hooks" hooks.json
expect_conflict --setup --agent antigravity
cmp "$hooks" hooks.json
echo '{"other": {"Stop": [{"command": "true"}]}}' >"$hooks"
cp "$hooks" hooks.json
"$bin" skill --setup --agent antigravity >/dev/null
jq -e '(keys_unsorted == ["other", "lorebin"]) and .lorebin.SessionStart[0].command == "lorebin skill --hook --agent antigravity"' "$hooks" >/dev/null
"$bin" skill --remove --agent antigravity >/dev/null
test "$(jq -c . "$hooks")" = "$(jq -c . hooks.json)"
rm "$hooks"
CODEX_HOME="$tmp/custom codex" "$bin" skill --setup --agent codex --json |
    jq -e --arg path "$tmp/custom codex/hooks.json" '[.result.steps[] | select(.hook) | .path] == [$path]' >/dev/null
test -f "$tmp/custom codex/hooks.json"
test ! -e "$HOME/.codex/hooks.json"
CODEX_HOME="$tmp/custom codex" "$bin" skill --remove --agent codex >/dev/null
test ! -e "$tmp/custom codex/hooks.json"

test -z "$("$bin" skill --hook)"
test "$("$bin" skill --hook --agent antigravity </dev/null)" = '{}'
test -z "$("$bin" skill --hook --agent codex)"
notice=$(cd checkout/src && "$bin" skill --hook)
printf '%s\n' "$notice" | grep -Fq "Lorebin records in $(cd checkout && pwd -P)/.lorebin. Read the lorebin skill once per conversation, then check relevant records before investigating bugs"
printf '%s\n' "$notice" | grep -Fq 'For routine edits, skip Lorebin unless asked to track them. On later turns, reuse the skill without announcing it.'
printf '%s\n' "$notice" | grep -Fq 'For a bug, search for the reported symptom before reading the code. Save durable findings from that work before the final reply.'
printf '%s\n' "$notice" | grep -Fq 'Reread only sections missing from context.'
test "$(cd checkout/src && "$bin" skill --hook --agent codex)" = "$notice"
jq -n --arg cwd "$tmp/checkout/src" '{hookEventName: "SessionStart", cwd: $cwd}' | "$bin" skill --hook --agent antigravity |
    jq -e --arg notice "$notice" '.injectSteps[0].systemMessage.systemMessage == $notice' >/dev/null
expect_invalid --hook --agent unknown
expect_invalid --hook --agent codex --agent pi
"$bin" skill --hook --help | grep -Fq -- '--agent'
expect_invalid --hook --project

export CLAUDE_CONFIG_DIR="$tmp/custom claude"
CLAUDE_CONFIG_DIR="$HOME/.agents" "$bin" skill --setup --agent opencode --agent claude --dry-run --json |
    jq -e '[.result.steps[].agents] == [["codex","pi","opencode","claude"],["claude"]]' >/dev/null
"$bin" skill --setup --agent claude --agent opencode >/dev/null
cmp "$shared" "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md"
test ! -e "$claude"
test -f "$CLAUDE_CONFIG_DIR/settings.json"

mkdir -p repo/src
touch repo/.git
(cd repo/src && unset HOME && "$bin" skill --setup --project --agent opencode --agent claude --json) |
    jq -e '[.result.steps[].agents] == [["codex","pi","antigravity","opencode"],["claude"],["claude"]]' >/dev/null
cmp "$guide" repo/.agents/skills/lorebin/SKILL.md
cmp "$guide" repo/.claude/skills/lorebin/SKILL.md
jq -e '.hooks.SessionStart | length == 1' repo/.claude/settings.json >/dev/null
test ! -e repo/.codex
test ! -e repo/.agents/hooks.json
"$bin" --root repo skill --setup --project --agent codex --agent antigravity --json |
    jq -e --arg root "$(cd repo && pwd -P)" '[.result.steps[] | select(.hook) | .path] == [$root + "/.codex/hooks.json", $root + "/.agents/hooks.json"]' >/dev/null
jq -e '.hooks.SessionStart | length == 1' repo/.codex/hooks.json >/dev/null
jq -e '.lorebin.SessionStart | length == 1' repo/.agents/hooks.json >/dev/null
test ! -e repo/AGENTS.md
test ! -e repo/.lorebin
"$bin" --root repo skill --remove --project --agent antigravity >/dev/null
test ! -e repo/.agents/skills/lorebin
test -f repo/.claude/skills/lorebin/SKILL.md

ln -s "$CLAUDE_CONFIG_DIR/skills/lorebin" repo/.agents/skills/lorebin
expect_conflict --setup --project --root repo --agent codex --force
expect_conflict --remove --project --root repo
test -f repo/.claude/skills/lorebin/SKILL.md
mkdir -p .agents/skills/lorebin
ln -s "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md" .agents/skills/lorebin/SKILL.md
expect_conflict --setup --project --agent pi --force
expect_conflict --remove --project --agent pi
test -f "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md"

if grep -Fq 'search --' body.md; then exit 1; fi
for command in 'lorebin --help' 'recall --broad' 'recall --similar' 'recall --similar --id' 'recall --local' '--titles' 'recall --subject' 'recall --connected' 'recall --brief "' 'recall --brief --file' 'show ID --full' 'recall --line PATH:LINE' 'review --diff' 'review --staged' 'review --commit HASH' 'show ID --evidence' 'timeline ID --verify' 'doctor --stale' 'project --status' 'add --check' 'show ID --handoff' 'list --ready' 'list --needs-me' 'list --records' 'claim TASK' 'report CLAIM' 'finish CLAIM' 'add TITLE --inbox' 'draft --submit DRAFT --inbox' 'list --inbox' 'list --outbox'; do
    grep -Fq -- "$command" body.md
done
