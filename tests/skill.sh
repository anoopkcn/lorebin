#!/bin/sh
set -eu
bin=$(realpath "$1")
guide=$(realpath skills/lorebin/SKILL.md)
stubs=$(realpath skills/stubs)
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

expect_invalid setup --agent unknown
expect_invalid remove --force
expect_invalid status --dry-run
expect_invalid show --project
expect_invalid show unknown
grep -Fq 'lorebin help skill show' err
expect_invalid show records handoff
expect_invalid show records --force
expect_invalid show --agent codex
expect_invalid --project show records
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
"$bin" help skill show >show-help
grep -Fq 'lorebin skill show [TOPIC]' show-help
"$bin" skill show --help | cmp - show-help
"$bin" skill show records --help | cmp - show-help
expect_invalid unknown --help

check_words() {
    test -s "$1"
    words=$(wc -w <"$1")
    if test "$words" -gt "$2"; then
        echo "$1 has $words words, exceeding the limit of $2" >&2
        exit 1
    fi
}

sed -n '/^# /,$p' "$guide" >body.md
check_words body.md 165
"$bin" skill show | cmp - body.md
"$bin" skill show --json | jq -j '.result' | cmp - body.md

check_topic() {
    topic=$1
    file="${guide%/*}/references/$topic.md"
    check_words "$file" "$2"
    grep -Fq "\`$topic\`" body.md
    grep -q "^  $topic " show-help
    "$bin" skill show "$topic" | cmp - "$file"
    "$bin" skill show "$topic" --json | jq -j '.result' | cmp - "$file"
}

check_topic records 500
check_topic handoff 300
check_topic suggestions 600
check_topic connections 400
check_topic query 250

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
grep -Fxq "$(grep '^description:' "$guide")" "$shared"
grep -q '^  lorebin-stub: "3"$' "$shared"
grep -q 'lorebin skill show' "$shared"
grep -q 'lorebin help COMMAND' "$shared"
"$bin" skill setup --agent codex --agent pi --agent opencode --json | jq -e '
    [.result.steps[].change] == ["none"]' >/dev/null
"$bin" skill status --json | jq -e 'all(.result.steps[]; .state == "current")' >/dev/null

mkdir -p checkout/src
(
    cd checkout
    "$bin" init >/dev/null
    test ! -e AGENTS.md
    test ! -e .agents
    cd src
    "$bin" skill show | cmp - "$tmp/body.md"
    "$bin" project --json | jq -e --arg root "$(cd .. && pwd -P)" '.result.path == $root' >/dev/null
)

"$bin" skill remove --agent opencode --dry-run | grep -Fq 'codex,pi,opencode  [would remove]'
test -f "$shared"

sed 's/skill show/skill edit/' "$claude" >edited
for legacy in "$stubs"/v*.md; do
    cp "$legacy" "$shared"
    cp edited "$claude"
    "$bin" skill status --agent claude --json | jq -e '.result.steps[0].state == "unmanaged"' >/dev/null
    "$bin" skill status --agent pi | grep -Fq 'codex,pi,opencode  [outdated]'
    "$bin" skill setup --agent opencode --dry-run | grep -Fq 'codex,pi,opencode  [would upgrade]'
    cmp "$shared" "$legacy"
    expect_conflict setup --agent codex --agent claude
    expect_conflict remove
    cmp "$shared" "$legacy"
    cmp "$claude" edited
    "$bin" skill setup --agent codex --agent pi --json | jq -e '
        [.result.steps[] | [.state, .change]] == [["outdated", "upgrade"]]' >/dev/null
    cmp "$shared" "$HOME/.gemini/config/skills/lorebin/SKILL.md"
    "$bin" skill setup --agent pi --json | jq -e '
        [.result.steps[] | [.state, .change]] == [["current", "none"]]' >/dev/null
    sed 's/skill show/skill edit/' "$legacy" >"$claude"
    expect_conflict setup --agent claude
    expect_conflict remove --agent claude
done
sed 's/lorebin-stub: "3"/lorebin-stub: "4"/' "$shared" >"$claude"
expect_conflict setup --agent claude
expect_conflict remove --agent claude
cp "$shared" "$claude"
echo changed >>"$claude"
expect_conflict setup --agent claude
expect_conflict remove --agent claude
grep -q changed "$claude"
"$bin" skill setup --agent claude --force >/dev/null
cmp "$shared" "$claude"
cp "$stubs/v1.md" "$claude"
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
test ! -e repo/AGENTS.md
test ! -e repo/.lorebin
"$bin" --root repo skill remove --project --agent antigravity >/dev/null
test ! -e repo/.agents/skills/lorebin
test -f repo/.claude/skills/lorebin/SKILL.md

ln -s "$CLAUDE_CONFIG_DIR/skills/lorebin" repo/.agents/skills/lorebin
expect_conflict setup --project --root repo --agent codex --force
expect_conflict remove --project --root repo
test -f repo/.claude/skills/lorebin/SKILL.md
mkdir -p .agents/skills/lorebin
ln -s "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md" .agents/skills/lorebin/SKILL.md
expect_conflict setup --project --agent pi --force
expect_conflict remove --project --agent pi
test -f "$CLAUDE_CONFIG_DIR/skills/lorebin/SKILL.md"

for command in 'recall QUERY' 'show ID --full' 'recall --line PATH:LINE' 'review --diff' 'review --staged' 'review --commit HASH' 'verify ID' 'remember --check' 'resume ID'; do
    grep -Fq "$command" body.md
done
git init -q review
cd review
"$bin" init >/dev/null
"$bin" recall "pending writes" --json | jq -e '.result.empty_store' >/dev/null
echo 'flushCache();' >cache
git add cache
git -c user.name=Tester -c user.email=test@example.org commit -qm 'Flush pending writes'
"$bin" add "Unrelated" -m 'The cache contains no entries.' >/dev/null
"$bin" recall --line cache:1 --json | jq -e '.result.matches == []' >/dev/null
id=$("$bin" remember --check "Preserve pending writes" --file cache --verified now --input cache -m 'Use flushCache before closing.')
cp -R .lorebin/records "$tmp/original"
"$bin" recall 'pending writes' | grep -q "^$id "
"$bin" show "$id" --full | grep -q 'flushCache'
"$bin" recall --line cache:1 --json | jq -e --arg id "$id" '.result.matches[0] | .record.id == $id and .git == null' >/dev/null
echo 'closeCache();' >cache
for mode in --diff --staged; do
    if [ "$mode" = --staged ]; then git add cache; fi
    "$bin" review "$mode" --json | jq -e --arg id "$id" '.result.warnings | map(.id) == [$id]' >/dev/null
done
"$bin" verify "$id" --json | jq -e '.result.changed | any(.name == "cache")' >/dev/null
diff -r "$tmp/original" .lorebin/records
test -z "$("$bin" suggestion list)"
