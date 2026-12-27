# Test whether agents follow a rule that gets in the way

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-27T14:35:05.770Z
- UPDATED: 2026-12-27T14:35:15.485Z
- FILES: skills/lorebin/guide.md
- ACTION: {"id":"89f4m6craafk","action":"create","statement":"017cccfbb7f9f47e23725f00d5d0cb5233194062fad105c8a48ad93cc8df62a5","created":{"at":"2026-12-27T14:35:05.770Z","actor":"akc"},"data":{}}
- SOURCE: naw86g22a59h
- ACTION: {"id":"038rb79knyd8","action":"edit","statement":"0b45aee680a87bd2c5840a6024855127d22d5cc8cdf8ff27cb1c2b12f1ff83a2","created":{"at":"2026-12-27T14:35:15.485Z","actor":"akc"},"data":{}}

On 2026-12-27 an agent read an approved rule and departed from it without telling the user. The skill and the session hook told agents to look rules up but not to follow them. Both now say to follow approved rules or ask before departing from one. Nobody has measured whether the new wording changes what agents do.

## Next step

Add a benchmark case where following an approved rule makes the task harder, and compare trials with the old and new wording.
