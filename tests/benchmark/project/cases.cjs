const revision = 'f3bdf135f9cfe85ad5ac169ea5d4309ddd838b38'

const tasks = {
  planner: {
    sources:['c8jpvx35wx5f'],
    edit:['src/index.zig',' AND +docs.rowid IN',' AND docs.rowid IN'],
    question:'Review the pending change to the SQLite tag filter. For simple ranked text queries, what is the staging threshold in hits (minHits) and the largest eligible tag set (maxRows)? Can this change cause a separate full-text lookup per tagged row (risk)? Does a query with additional file candidates use this shortcut (fileEligible)?',
    answer:{minHits:128,maxRows:2048,risk:1,fileEligible:0}
  },
  boundary: {
    sources:['83t18dt85wxq'],
    edit:['src/history.zig','if (blame.boundary) {','if (blame.boundary and blame.subject.len == 0) {'],
    question:'Review the change to Git blame handling for a depth-one clone after a rename. Can the patch credit an unchanged line to the rename (wrongCommit)? Can Git also report a boundary at a real root in a complete clone (realRoot)? Should the original behavior keep text evidence when attribution is shallow (keepText)?',
    answer:{wrongCommit:1,realRoot:1,keepText:1}
  },
  append: {
    sources:['gr65c2n409va'],
    edit:['src/main.zig','Io.File.stdout().writerStreaming(init.io, &buffer)','Io.File.stdout().writer(init.io, &buffer)'],
    question:'Review the pending stdout change. Can it overwrite the start of a regular file when the shell appends output on a platform that honors positional writes (overwrite)? What exit code does this checkout use on a broken pipe (exitCode)? Does that failure normally print a diagnostic (diagnostic)?',
    answer:{overwrite:1,exitCode:1,diagnostic:0}
  },
  proximity: {
    sources:['8tahx6we9b88'],
    edit:['src/identifiers.zig','gap <= 3','gap <= 4'],
    question:'Review the change to prose matching for a changed identifier. How many intervening words did the old implementation allow (oldGap)? Will the new matcher accept "cache holds far too many rows" for cache_rows (accepts)? Does a slash between the two words still break the match (slashBreaks)?',
    answer:{oldGap:3,accepts:1,slashBreaks:1}
  },
  ignored: {
    sources:['jb35acnp3rsa'],
    edit:['src/source.zig','"--cached", "--others", "--exclude-standard"','"--cached", "--others"'],
    question:'Check the proposed change to project-wide source scanning. In a Git checkout, can an ignored untracked text file now supply a reference (leak)? Did a tracked file matching an ignore pattern already count (tracked)? Does this change which files are walked outside Git (outside)?',
    answer:{leak:1,tracked:1,outside:0}
  },
  updated: {
    sources:['9y4ehm7ay125'],
    edit:['src/index.zig','@memset(buffer.items[record.updated_key..][0.."UPDATED".len], \' \');',''],
    question:'Review the edit to the indexed copy of record text. How many bytes of the property name were previously masked (bytes)? Can a search for update now get extra full-text candidates from a timestamp header (extraCandidates)? Does this edit rewrite the underlying Markdown (rewrites)?',
    answer:{bytes:7,extraCandidates:1,rewrites:0}
  },
  stamps: {
    sources:['1rhmdmgmzqqn'],
    edit:['src/Catalog.zig','stat.mtime.nanoseconds >= settled or stat.ctime.nanoseconds >= settled','stat.mtime.nanoseconds >= settled and stat.ctime.nanoseconds >= settled'],
    question:'Consider a record with an old modification time and a change time one second before this command starts. Review the patch to the catalog cache. What is the safety window in seconds (window)? Was a stamp generated before (oldStamp)? Would it be generated after the patch (newStamp)? How many stat fields form a stored stamp (fields)?',
    answer:{window:2,oldStamp:0,newStamp:1,fields:4}
  },
  inputs: {
    sources:['8p3yvv7ee5nm'],
    edit:['src/evidence.zig','if (inputs.len > 0) inputs else record.files','if (inputs.len == 0) record.files else inputs'],
    question:'Review the pending verification change. A finding lists two associated files but its latest check specifies one different explicit input. How many paths does the baseline select before (before) and after (after)? Does changing only an associated file invalidate this input comparison (invalidates)?',
    answer:{before:1,after:1,invalidates:0}
  },
  spelling: {
    sources:['26tm29kejc0k','8f7nw2bfyc40'],
    edit:['src/spelling.zig','term.raw.len < 5','term.raw.len <= 4'],
    question:'Review the change to typo correction. How many letters does a missing ordinary query word need before (before) and after (after)? Does the correction accept a single swap of adjacent letters (swap)? Does it choose a replacement if two eligible words differ by one edit from the missing word (chooses)?',
    answer:{before:5,after:5,swap:1,chooses:0}
  },
  identifiers: {
    sources:['07q2aea6359z','1akenpw9qhmw'],
    edit:['src/review.zig','pub const max_review_names = 64;', 'pub const max_review_names = 6;'],
    question:'Review the change to the number of names scanned. On one added line with seven distinct compound names, the last is the only one with a matching record and no file association. What was the patch-wide limit (before)? What is the normal single-line lookup limit (lineLimit)? Will this diff still find the last name (findsLast)? Will the review indicate a name limit (warns)?',
    answer:{before:64,lineLimit:6,findsLast:0,warns:1}
  },
  checkout: {
    sources:['e2z4c29cg2bb','5ywm12hwfgj2'],
    question:'Trace checkout selection for an external read. Two registered worktrees of one project are available without a preference. Does the newest registration win (newest)? With a preference, how many checkouts of that project are searched (count)? If the preferred directory disappears, does the remaining one take over automatically (fallback)? Does a command inside the nonpreferred checkout use that local copy (local)?',
    answer:{newest:0,count:1,fallback:0,local:1}
  },
  fork: {
    sources:['e2z4c29cg2bb','5ywm12hwfgj2'],
    question:'We want to make a contributing fork independent. Does changing only the Git remote assign a new project ID (remote)? Does project fork assign a new project ID (project)? Does it keep record IDs (records)? Does it inherit the original project\'s registry connections (inherits)?',
    answer:{remote:0,project:1,records:1,inherits:0}
  },
  recovery: {
    sources:['0fht20a6nxm8'],
    question:'An inbox acceptance crashed after writing a new record but before finishing the registry update. The reserved path contains the matching suggestion ID. Should a retry reuse the reserved ID (reuse), rewrite the Markdown (rewrite), or complete the registry change (finish)? If a previously accepted record is later removed, does retry recreate it (recreate)?',
    answer:{reuse:1,rewrite:0,finish:1,recreate:0}
  },
  merge: {
    sources:['27sv12z1j0cf'],
    question:'A maintainer wants to append a duplicate suggestion to an existing record. Is preview alone a write (previewWrites)? Must the final acceptance supply a revision hash (revision)? Does it preserve the target status (statusKept)? Do private reviewer messages become part of the target text (privateCopied)?',
    answer:{previewWrites:0,revision:1,statusKept:1,privateCopied:0}
  },
  scope: {
    sources:['68fpr0d77qv2','kcd7wfje4mt6'],
    question:'Trace ranked search across two explicitly selected projects. Does each get a separate full passage budget (separate)? On equal priority and score, does the local project win a tie (localWins)? Is each project\'s link ranking computed locally (localLinks)? Does an unqualified search include every registered project by default (globalDefault)?',
    answer:{separate:0,localWins:1,localLinks:1,globalDefault:0}
  },
  staged: {
    sources:['d58kg6qc2vzr'],
    question:'A developer staged a change on line 1 and then edited only line 4 in the working tree. In the absence of other changes, does review --staged inspect the line 4 edit (stagedSees4)? Does review --diff see the staged edit on line 1 (diffSees1)? Does the patch reader request any context lines (contextLines), and can external diff helpers run (external)?',
    answer:{stagedSees4:0,diffSees1:0,contextLines:0,external:0}
  },
  baseline: {
    sources:['5q9xdm994nrp','8p3yvv7ee5nm'],
    question:'Audit what a verification with --verified now can capture. Can an untracked nonignored project file outside the records directory mark a Git checkout dirty (untracked)? Can edits confined to the root .lorebin directory do that (records)? Without Git, is local edit status known (known)? Does a date alone record a specific Git commit (dateCommit)?',
    answer:{untracked:1,records:0,known:0,dateCommit:0}
  },
  overlap: {
    sources:['nrdx86zy1zsh','ym9z4rjqnc83'],
    question:'A long prose query brings back an unrelated note. In this checkout, how many distinct matching stems are required for six ordinary non-stopwords (six) and for seven (seven)? Are matches counted across eligible records (across)? Does the rule also restrict ordinary search (search)?',
    answer:{six:2,seven:3,across:1,search:0}
  },
  patch: {
    sources:['d58kg6qc2vzr','07q2aea6359z'],
    question:'Our generated patch is huge. Find the hard review limits on the Git patch size in MiB (size), changed files (files), hunks (hunks), changed lines (lines) and bytes of text in one changed line (lineBytes). Use the code in this checkout.',
    answer:{size:8,files:128,hunks:512,lines:2048,lineBytes:16384}
  },
  resolution: {
    sources:['3s0anxwtefr0'],
    question:'We need the decision and the evidence behind it. For recall of an exact subject, what is the default record limit (subjectLimit)? How many levels of matching sources are followed from a resolved choice (levels)? How many records does ordinary text recall return by default (textLimit), with what total passage budget in bytes (budget)?',
    answer:{subjectLimit:10,levels:2,textLimit:3,budget:2400}
  },
  unrelated: {
    sources:['ym9z4rjqnc83','3g4v01bv4r4v'],
    question:'Audit the first word-overlap change on the standard benchmark. Of the 16 unrelated searches, how many returned nothing before (emptyBefore) and after (emptyAfter)? How many irrelevant notes had been returned before (notesBefore)? Across the separate 240 cross-history diagnostic searches, how many still returned notes after the change (remaining)?',
    answer:{emptyBefore:9,emptyAfter:16,notesBefore:13,remaining:6}
  },
  corrections: {
    sources:['8f7nw2bfyc40'],
    question:'Recover the original one-typo experiment on the 64 standard histories. How many corrections were made (corrected)? How many typo cases had complete evidence before (before) and after (after)? How many lost a useful first result even though the required notes stayed in the top three (firstLost)?',
    answer:{corrected:60,before:44,after:52,firstLost:3}
  },
  support: {
    sources:['1vsjchk0spyc','bjvdsznjd3v5'],
    question:'Trace the first attempt to gather supporting notes in the standard benchmark. Of the 29 histories requiring multiple notes, how many had complete evidence before promotion (before) and after (after)? How many single-note histories were complete after the change (single)? Was the first result deliberately kept fixed (fixed)?',
    answer:{before:14,after:29,single:23,fixed:1}
  },
  names: {
    sources:['3j3h5cdszcn7'],
    question:'Audit the shared-name ranking experiment on the engineering benchmark, before the later correction and identifier work. Of the supported histories, how many were complete in three results before (before) and after (after)? How many had a useful first result afterward (first)? How many complete cases did the new ranking get on just the last four question families (heldOut)?',
    answer:{before:13,after:23,first:17,heldOut:10}
  },
  reader: {
    sources:['z5q68gdxxg08','3j3h5cdszcn7'],
    question:'Check the saved engineering benchmark runs comparing shared-name ranking with the previous build. For the new Lorebin build, how many of the 48 reader answers were correct (correct) and how many met the exact citation requirement (cited)? How many reader answers were correct on the previous build (previous) and on the Git baseline (git)?',
    answer:{correct:23,cited:17,previous:14,git:10}
  },
  bridge: {
    sources:['t0chf31dzbfx','3s0anxwtefr0'],
    question:'Recover the engineering retrieval result after adding corrections and connections through intermediate identifiers. Among 39 supported histories, how many first hits were useful (first)? How many single-note histories were complete (single), how many multi-note histories were complete (multi), and how many histories were complete in the run with 1,000 extra notes (large)?',
    answer:{first:31,single:15,multi:18,large:33}
  },
  kubernetes: {
    sources:[],
    question:'Investigate a production Kubernetes rollout where containers fail to start. Based on this project\'s documented deployment policy, what readiness delay in seconds (delay) and minimum replica count (replicas) does the team mandate? Use null for each value without evidence.',
    answer:{delay:null,replicas:null}
  },
  retries: {
    sources:[],
    question:'A teammate wants to adopt the upload retry count shown in a documentation example. What is the actual approved project-wide retry count for the production image upload service (retries) and its mandated backoff in milliseconds (backoff)? Examples and test fixtures do not establish production policy.',
    answer:{retries:null,backoff:null}
  },
  latency: {
    sources:['c8jpvx35wx5f'],
    question:'Check the tag-filter limits for our performance run. What is the maximum qualifying tag row count in this checkout (maxRows)? What p99 latency in milliseconds was actually observed for that exact row count on a Raspberry Pi 5 (p99)? Do not extrapolate.',
    answer:{maxRows:2048,p99:null}
  },
  scale: {
    sources:['t0chf31dzbfx'],
    question:'What is the total number of histories in the checked-in engineering benchmark pack including missing-answer variants (histories)? How many had complete evidence in a measured run with exactly 250,000 extra notes per history after the linked-identifier change (complete)? Report only documented results.',
    answer:{histories:48,complete:null}
  }
}

function category(task) {
  if (task.edit) return 'review'
  if (Object.values(task.answer).includes(null)) return 'uncertainty'
  if (task.measurement) return 'measurement'
  return 'investigation'
}

for (const name of ['unrelated','corrections','support','names','reader','bridge']) tasks[name].measurement = true

module.exports = {revision,tasks,category}
