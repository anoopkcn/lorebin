# Measure whether agents look up rules before adding a feature

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-27T08:55:13.452Z
- UPDATED: 2026-12-27T08:55:19.010Z
- TAGS: agents
- FILES: src/interfaces/cli/skill.zig, skills/lorebin/guide.md
- ACTION: {"id":"zvwzekevf2rm","action":"create","statement":"25e63468ccc946123ef850f870a7cfa8f8c87fd3ed08a93a09b526b7d9949b15","created":{"at":"2026-12-27T08:55:13.452Z","actor":"akc"},"data":{}}
- SOURCE: y20kcjcfptxn
- ACTION: {"id":"smf0nyj46baj","action":"edit","statement":"bff64484fb4f3b0e77a2e919cb122d86a5b1d4bee764b1d149cf0439c04ca7d5","created":{"at":"2026-12-27T08:55:19.010Z","actor":"akc"},"data":{}}

On 2026-12-27 the guide and the session hook began asking agents to run `lorebin recall --type rule` with the area being changed before changing behavior. The earlier wording only asked for a search by reported symptom, and a feature request has no symptom. The skill tests check that the hook names the command and that the guide example returns a matching rule. No agent session has used the new wording, so its effect is unknown. Count the sessions that ran the lookup before the first edit, found the rule and followed it.

## Next step

Adapt warehouse.sh from 86bvg9jrrbz1 to a feature request that conflicts with a saved rule, then run three sessions with the current notice and three with the notice from f0f8b09.
