# The skill guides agents to finish verified tasks before replying

- TYPE: note
- CREATED: 2027-01-02T10:24:13.873Z
- UPDATED: 2027-01-02T10:24:13.873Z
- FILES: skills/lorebin/SKILL.md, skills/lorebin/guide.md, src/interfaces/cli/skill.zig, tests/skill.sh
- COMMAND: zig build test --summary all
- CLAIM: c-bmra5d213eat
- PRODUCER: akc
- RUN: c-bmra5d213eat
- EVENT: 6z4ac0cj1b3b
- CHECK: passed
- SOURCE: n3pfqbav1gg2@0cfb97e107e34e1d82335331a6099bcd4200aab99b66edd3d9e26ebef21e171c
- ACTION: {"id":"6z4ac0cj1b3b","action":"create","statement":"fda55df0049eddab8531182b6653550ffea160a24fb5edcb0cb810be8140e50a","created":{"at":"2027-01-02T10:24:13.873Z","actor":"akc"},"data":{"command":"zig build test --summary all","producer":"akc","run":"c-bmra5d213eat","event":"6z4ac0cj1b3b"}}

The skill and session hook tell agents to finish their own matching claim once the full task is verified. The guide covers tasks found after implementation and checks the outcome on the original task ID. A pending review remains open.

All 35 build steps and 46 offline benchmark tests passed. The skill test exercised a failed check, a passing retry and submission for human review without closing a separate open task. The installed skill files for all five agents matched the repository copy. These checks exercised the CLI and guide examples. No live model benchmark ran.
