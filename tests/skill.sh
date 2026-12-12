#!/bin/sh
set -eu
bin=$(realpath "$1")
guide=$(realpath skills/lorebin/SKILL.md)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export HOME="$tmp/home"
unset CODEX_HOME CLAUDE_CONFIG_DIR PI_CODING_AGENT_DIR HERMES_HOME OPENCODE_CONFIG_DIR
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

"$bin" skill show | cmp - "$guide"
"$bin" skill show --json | jq -j '.result' | cmp - "$guide"

# Control detection without running any installed agent or touching a real profile.
PATH="$tmp/bin" "$bin" skill setup --dry-run --json | jq -e '
    .version == 1 and .result.dry_run and [.result.steps[].agents] == [["codex","pi","opencode"]]' >/dev/null
test ! -e "$HOME/.agents"
for agent in opencode claude agy hermes; do
    touch "bin/$agent"
    chmod +x "bin/$agent"
done
PATH="$tmp/bin" "$bin" skill setup --json | jq -e '
    (.result.steps | length == 4) and all(.result.steps[]; .change == "install")' >/dev/null
shared="$HOME/.agents/skills/lorebin/SKILL.md"
hermes="$HOME/.hermes/skills/lorebin/SKILL.md"
cmp "$shared" "$HOME/.claude/skills/lorebin/SKILL.md"
cmp "$shared" "$HOME/.gemini/config/skills/lorebin/SKILL.md"
cmp "$shared" "$hermes"
grep -q '^name: lorebin$' "$shared"
grep -q 'lorebin skill show' "$shared"
"$bin" skill setup --agent codex --agent pi --agent opencode --json | jq -e '
    [.result.steps[].change] == ["none"]' >/dev/null
"$bin" skill status --json | jq -e 'all(.result.steps[]; .state == "managed")' >/dev/null
"$bin" skill remove --agent opencode --dry-run | grep -q 'codex,pi,opencode  would remove'
test -f "$shared"

# A local edit blocks the whole operation, even if the managed marker remains.
echo changed >>"$hermes"
expect_conflict remove
test -f "$shared"
expect_conflict setup --agent hermes
grep -q changed "$hermes"
"$bin" skill setup --agent hermes --force >/dev/null
cmp "$shared" "$hermes"
touch "$HOME/.hermes/skills/lorebin/notes"
"$bin" skill remove >/dev/null
test ! -d "$HOME/.agents/skills/lorebin"
test ! -e "$hermes"
test -f "$HOME/.hermes/skills/lorebin/notes"
"$bin" skill remove --json | jq -e 'all(.result.steps[]; .state == "missing")' >/dev/null

export HERMES_HOME="$tmp/custom hermes" CLAUDE_CONFIG_DIR="$HOME/custom claude"
CLAUDE_CONFIG_DIR="$HERMES_HOME" "$bin" skill setup --agent hermes --agent claude --dry-run --json |
    jq -e '[.result.steps[].agents] == [["claude","hermes"]]' >/dev/null
"$bin" skill setup --agent hermes --agent claude >/dev/null
cmp "$HERMES_HOME/skills/lorebin/SKILL.md" "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md"
test ! -e "$hermes"

mkdir -p repo/src
touch repo/.git
(cd repo/src && unset HOME && "$bin" skill setup --project --agent opencode --agent claude --json) |
    jq -e '[.result.steps[].agents] == [["codex","pi","antigravity","hermes","opencode"],["claude"]]' >/dev/null
cmp repo/.agents/skills/lorebin/SKILL.md repo/.claude/skills/lorebin/SKILL.md
test ! -e repo/.lorebin
"$bin" --root repo skill remove --project --agent antigravity >/dev/null
test ! -e repo/.agents/skills/lorebin
test -f repo/.claude/skills/lorebin/SKILL.md

# Neither --force nor remove may follow symlinks in a checkout.
ln -s "$HERMES_HOME/skills/lorebin" repo/.agents/skills/lorebin
expect_conflict setup --project --root repo --agent codex --force
expect_conflict remove --project --root repo
test -f repo/.claude/skills/lorebin/SKILL.md
mkdir -p .agents/skills/lorebin
ln -s "$HERMES_HOME/skills/lorebin/SKILL.md" .agents/skills/lorebin/SKILL.md
expect_conflict setup --project --agent pi --force
expect_conflict remove --project --agent pi
test -f "$HERMES_HOME/skills/lorebin/SKILL.md"
