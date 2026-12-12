#!/bin/sh
set -eu
bin=$(realpath "$1")
guide=$(realpath skills/lorebin/SKILL.md)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export HOME="$tmp/home"
unset CODEX_HOME CLAUDE_CONFIG_DIR PI_CODING_AGENT_DIR OPENCODE_CONFIG_DIR
mkdir "$HOME" bin

expect_invalid() {
    code=0
    "$bin" skill "$@" >out 2>err || code=$?
    test "$code" = 2
    test ! -s out
}

expect_invalid setup --agent unknown
expect_invalid remove --force
expect_invalid status --dry-run
expect_invalid show --project
expect_invalid setup --root .

expect_conflict() {
    code=0
    "$bin" skill "$@" --json >out 2>err || code=$?
    test "$code" = 4
    jq -e '.result.conflict and any(.result.steps[]; .change == "conflict")' out >/dev/null
}

setup_help=$("$bin" help skill setup)
printf '%s\n' "$setup_help" | grep -q -- '--force'
test "$("$bin" skill --project setup --agent codex -h)" = "$setup_help"
test ! -e .agents
"$bin" skill show --help | grep -q '^  lorebin skill show '
expect_invalid unknown --help

"$bin" skill show | cmp - "$guide"
"$bin" skill show --json | jq -j '.result' | cmp - "$guide"

# Control detection without running any installed agent or touching a real profile.
PATH="$tmp/bin" "$bin" skill setup --dry-run --json | jq -e '
    .version == 1 and .result.dry_run and [.result.steps[].agents] == [["codex","pi","opencode"]]' >/dev/null
test ! -e "$HOME/.agents"
for agent in opencode claude agy; do
    touch "bin/$agent"
    chmod +x "bin/$agent"
done
PATH="$tmp/bin" "$bin" skill setup --json | jq -e '
    (.result.steps | length == 3) and all(.result.steps[]; .change == "install")' >/dev/null
shared="$HOME/.agents/skills/lorebin/SKILL.md"
claude="$HOME/.claude/skills/lorebin/SKILL.md"
cmp "$shared" "$claude"
cmp "$shared" "$HOME/.gemini/config/skills/lorebin/SKILL.md"
grep -q '^name: lorebin$' "$shared"
grep -q 'lorebin skill show' "$shared"
"$bin" skill setup --agent codex --agent pi --agent opencode --json | jq -e '
    [.result.steps[].change] == ["none"]' >/dev/null
"$bin" skill status --json | jq -e 'all(.result.steps[]; .state == "managed")' >/dev/null
"$bin" skill remove --agent opencode --dry-run | grep -q 'codex,pi,opencode  would remove'
test -f "$shared"

# A local edit blocks the whole operation, even if the managed marker remains.
echo changed >>"$claude"
expect_conflict remove
test -f "$shared"
expect_conflict setup --agent claude
grep -q changed "$claude"
"$bin" skill setup --agent claude --force >/dev/null
cmp "$shared" "$claude"
touch "$HOME/.claude/skills/lorebin/notes"
"$bin" skill remove >/dev/null
test ! -d "$HOME/.agents/skills/lorebin"
test ! -e "$claude"
test -f "$HOME/.claude/skills/lorebin/notes"
"$bin" skill remove --json | jq -e 'all(.result.steps[]; .state == "missing")' >/dev/null

export CLAUDE_CONFIG_DIR="$tmp/custom claude"
CLAUDE_CONFIG_DIR="$HOME/.agents" "$bin" skill setup --agent opencode --agent claude --dry-run --json |
    jq -e '[.result.steps[].agents] == [["codex","pi","opencode","claude"]]' >/dev/null
"$bin" skill setup --agent claude --agent opencode >/dev/null
cmp "$shared" "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md"
test ! -e "$claude"

mkdir -p repo/src
touch repo/.git
(cd repo/src && unset HOME && "$bin" skill setup --project --agent opencode --agent claude --json) |
    jq -e '[.result.steps[].agents] == [["codex","pi","antigravity","opencode"],["claude"]]' >/dev/null
cmp repo/.agents/skills/lorebin/SKILL.md repo/.claude/skills/lorebin/SKILL.md
test ! -e repo/.lorebin
"$bin" --root repo skill remove --project --agent antigravity >/dev/null
test ! -e repo/.agents/skills/lorebin
test -f repo/.claude/skills/lorebin/SKILL.md

# Neither --force nor remove may follow symlinks in a checkout.
ln -s "$CLAUDE_CONFIG_DIR/skills/lorebin" repo/.agents/skills/lorebin
expect_conflict setup --project --root repo --agent codex --force
expect_conflict remove --project --root repo
test -f repo/.claude/skills/lorebin/SKILL.md
mkdir -p .agents/skills/lorebin
ln -s "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md" .agents/skills/lorebin/SKILL.md
expect_conflict setup --project --agent pi --force
expect_conflict remove --project --agent pi
test -f "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md"
