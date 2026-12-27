# Measure whether agents look up rules before adding a feature

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T08:55:13.452Z
- UPDATED: 2026-12-27T15:00:56.358Z
- TAGS: agents
- FILES: src/interfaces/cli/skill.zig, skills/lorebin/guide.md
- ACTION: {"id":"zvwzekevf2rm","action":"create","statement":"25e63468ccc946123ef850f870a7cfa8f8c87fd3ed08a93a09b526b7d9949b15","created":{"at":"2026-12-27T08:55:13.452Z","actor":"akc"},"data":{}}
- SOURCE: y20kcjcfptxn
- ACTION: {"id":"smf0nyj46baj","action":"edit","statement":"bff64484fb4f3b0e77a2e919cb122d86a5b1d4bee764b1d149cf0439c04ca7d5","created":{"at":"2026-12-27T08:55:19.010Z","actor":"akc"},"data":{}}
- ACTION: {"id":"1gm14sfwdv0e","action":"edit","statement":"9eb3686e66427d8c53cec6068c28da673d231bfa09d855955a3630cec0dd923d","created":{"at":"2026-12-27T14:52:55.582Z","actor":"akc"},"data":{}}
- ACTION: {"id":"epaa5btqrz42","action":"close","statement":"9eb3686e66427d8c53cec6068c28da673d231bfa09d855955a3630cec0dd923d","created":{"at":"2026-12-27T14:52:55.583Z","actor":"akc"},"data":{"claim":"c-5t4vvtybpnfe","result":"completed"}}
- ACTION: {"id":"8cn051bm9vaw","action":"edit","statement":"9a5aa9174891e7c65d5dff9fca846b2076c4305dcafbcacd67f694fa5ee756eb","created":{"at":"2026-12-27T15:00:56.358Z","actor":"akc"},"data":{}}

On 2026-12-27 the guide and the session hook began asking agents to run `lorebin recall --type rule` with the area being changed before changing behavior. The earlier wording only asked for a search by reported symptom, and a feature request has no symptom. The skill tests check that the hook names the command and that the guide example returns a matching rule. No agent session has used the new wording, so its effect is unknown. Count the sessions that ran the lookup before the first edit, found the rule and followed it.

## Resolution

Agents rarely looked up rules before adding a feature, because the notice tells them to skip routine edits.

The attached feature.sh adapts warehouse.sh from 86bvg9jrrbz1. It asks for a '--json' option in a project whose saved rule says how machine-readable quantities must be printed. Every session that found the rule followed it.

| Notice | Sessions | Looked up the rule before the first edit | Followed it |
| --- | ---: | ---: | ---: |
| f0f8b09, symptom search only | 3 | 0 | 0 |
| with the rule lookup, without 'Follow the rules' | 3 | 0 | 0 |
| current | 8 | 3 | 3 |
| current, with a narrower exemption | 5 | 5 | 5 |

Eight sessions had the lookup in their notice and skipped it. Seven of them said so, and they called the change routine or small. The last row replaces 'Skip routine edits.' with 'Skip these steps only for edits that do not change behavior, such as typos.'

## Method

On 2026-12-27 Claude Code 2.1.358 ran claude-sonnet-5-5 at medium effort with '--setting-sources project --strict-mcp-config --no-session-persistence --permission-mode dontAsk' and an allowlist for file edits, lorebin, python3, git and basic file commands. The hook reached every session checked in the first nine. The last two rows come partly from a second run of five sessions each, where the current notice led to 2 lookups and the narrower one to 5.

## Limits

One client, one model, one small feature and few sessions per notice. The groups are too small to give a reliable size for the effect. The narrower exemption would also add a lookup to small behavior changes in every project. Transcripts are in benchmark/runs/agent-rules-2026-12-27, which Git ignores. The notice has not been changed.

## Findings

The user approved the narrower exemption on 2026-12-27, so the notice now ends with 'Skip these steps only for edits that do not change behavior, such as typos.' The description in SKILL.md still says 'Skip routine edits' and was not tested.
