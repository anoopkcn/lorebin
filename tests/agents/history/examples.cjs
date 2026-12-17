const fs = require('node:fs')
const path = require('node:path')

function populate(root, key, record, write) {
  function setup(lines) {
    write('setup.sh', ['set -eu', 'bin=$1', ...lines, ''].join('\n'))
  }
  const init = 'for dir in local peer; do mkdir "$dir"; "$bin" --root "$dir" init >/dev/null; done'
  const connect = '"$bin" --root local project connect "$(cat peer/.lorebin/id)" >/dev/null'
  const register = 'git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Initial input"'
  const db = 'db="$XDG_DATA_HOME/lorebin/registry.sqlite"'
  const rec = n => '.lorebin/records/20261201-' + String(n).padStart(10, '0') + '/RECORD.md'
  switch (key) {
    case 'D1':
      record(root, 41, 'legacy-task', 'Back up the index', ['STATUS: CLOSED'], 'Finished.\n\n## Next step (2026-12-10)\n\n### Operator\n\nCheck the backup.')
      break
    case 'D2':
      setup(['mkdir -p real/parent/checkout', 'ln -s real alias', '"$bin" --root alias/parent/checkout init >/dev/null', 'mv real/parent moved'])
      break
    case 'D3':
    case 'V2':
      return record(root, 41, 'legacy-note', 'Copper inventory')
    case 'D5':
      setup([init, 'peer=$(cat peer/.lorebin/id)', 'id=${peer#p-}',
        'for dir in local peer; do mkdir -p "$dir/.lorebin/records/$id"; printf "# Evidence in %s\\n\\n- TYPE: note\\n" "$dir" > "$dir/.lorebin/records/$id/RECORD.md"; done',
        'printf "%s\\n%s\\n%s and %s\\n" "$peer/$id" "../$id/RECORD.md" "$peer/$id" "$id" >local/refs.txt'])
      break
    case 'D6':
      return ['~~~', '<!--'].map((start, i) => record(root, i + 41, 'legacy-note', 'Draft ' + i, [], start + '\nExample.'))
    case 'R2':
      setup(['"$bin" init >/dev/null', '"$bin" suggestion new "Review the release" >pending', db,
        'case "${2:-supported}" in',
        'legacy) sqlite3 "$db" "DROP TABLE suggestion_events; ALTER TABLE suggestions DROP COLUMN merge_revision; CREATE TABLE suggestion_evidence(suggestion,project,section,body); UPDATE suggestions SET id=\'20261212-bbbbbbbbbb\'; INSERT INTO suggestion_evidence SELECT id,recipient,\'Notes\',\'Retest\' FROM suggestions; PRAGMA user_version=5;" ;;',
        'future) sqlite3 "$db" "PRAGMA user_version=88;" ;;',
        'supported) ;;', '*) exit 2 ;;', 'esac'])
      break
    case 'R4':
      setup(['"$bin" init >/dev/null', '"$bin" new "Release plan" >target', '"$bin" new "Operator checklist" --inbox >pending',
        '"$bin" new "Empty plan" >control', '"$bin" edit "$(cat target)" --append "Suggestion $(cat pending)" -m "Previously entered." >/dev/null'])
      break
    case 'R5': {
      const id = record(root, 41, 'legacy-note', 'Review the import')
      for (const dir of ['src', 'zig-pkg', 'zig-pkg-sibling']) {
        fs.mkdirSync(path.join(root, dir))
        write(dir + '/input.zig', '// TODO: Recheck the import\nconst evidence = "' + id + '";\n')
      }
      return id
    }
    case 'R6':
      setup([init, connect, '"$bin" --root peer new "Copper neighbor" >/dev/null',
        'mkdir -p local/' + path.dirname(rec(41)), 'printf "# Copper home\\n\\n- TYPE: task\\n" >local/' + rec(41)])
      break
    case 'X1':
      return ['Initial', 'Second', 'Third'].map((title, i) => record(root, 41 + i, 'task', title, ['STATUS: OPEN']))
    case 'X2':
      return ['HTTPServer dependency_list write-buffer', 'HTTP audit dependency write', 'Server list buffer'].map((s, i) =>
        record(root, 41 + i, 'legacy-note', 'Naming ' + i, [], s))
    case 'X3':
    case 'X6':
      return [record(root, 41, 'task', 'Repair ls', ['STATUS: OPEN', 'FILES: cache.zig']),
        record(root, 42, 'task', 'Completed release', ['STATUS: CLOSED']),
        record(root, 43, 'note', 'Release notes'), record(root, 44, 'decision', 'Keep the archive')]
    case 'X4':
      record(root, 41, 'legacy-note', 'Copper')
      write(rec(41), ['', '# Copper', '', '- TYPE: note', '', '## Findings', '', 'Copper.', '', '```', 'One', '', 'Two', '```', '', 'Copper.'].join('\r\n'))
      return rec(41)
    case 'X5':
      setup(['git init -q -b trunk local', 'cd local', '"$bin" init >/dev/null',
        '"$bin" new "Cobalt relay" >../shared', 'git add .lorebin', register, 'git worktree add -q -b topic ../branch',
        'cd ..', '"$bin" --root branch project >/dev/null', 'mkdir peer', '"$bin" --root peer init >/dev/null',
        'cp -R local/.lorebin/records/. peer/.lorebin/records/', connect,
        '"$bin" --root local edit "$(cat shared)" --title "Completed" --status closed >/dev/null'])
      break
    case 'V1':
      setup(['git init -q -b trunk', '"$bin" init >/dev/null', 'echo initial >parser.zig', 'echo fixed >format.zig',
        'printf "checked\\ndated\\n.lorebin/\\n" >.gitignore', 'git add .gitignore parser.zig format.zig setup.sh', register,
        '"$bin" new "Release verification" --verified now --input parser.zig --input format.zig --tool builder=1.2 >checked',
        '"$bin" new "Earlier run" --verified 2025-03-01 -f parser.zig >dated', 'echo revised >parser.zig'])
      break
    case 'V3':
      setup(['"$bin" init >/dev/null', db, 'case "${2:-fresh}" in', 'fresh) exit 0 ;;',
        '1) sqlite3 "$db" "DROP TABLE acceptance; DROP TABLE suggestions;" ;;',
        '2) "$bin" project acceptance manual >/dev/null ;;', '*) exit 2 ;;', 'esac',
        'sqlite3 "$db" "DROP TABLE search_scope; CREATE TABLE connected_search(stamp TEXT, id TEXT, PRIMARY KEY(stamp,id)); INSERT INTO connected_search SELECT stamp,id FROM checkouts; PRAGMA user_version=$2;"'])
      break
    case 'V4':
      setup([init, connect, 'cp -R peer alternate', '"$bin" --root alternate project info >/dev/null'])
      break
    case 'V5':
      setup([init, 'for dir in local peer; do mkdir -p "$dir/' + path.dirname(rec(41)) + '"; printf "# %s\\n\\n- TYPE: note\\n\\n## Findings\\n\\nozone found\\n\\nozone\\n" "$dir" > "$dir/' + rec(41) + '"; done'])
      break
    default: throw new Error(key)
  }
}

module.exports = populate
