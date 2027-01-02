# agents should close the done tasks automatically

- TYPE: task
- STATUS: CLOSED
- CREATED: 2027-01-02T09:21:02.919Z
- UPDATED: 2027-01-02T10:24:26.043Z
- ACTION: {"id":"n3pfqbav1gg2","action":"create","statement":"87c81eb5cb47be3e5f65414b17fa250112ca06600a7ceb493fdab2646182c863","created":{"at":"2027-01-02T09:21:02.919Z","actor":"akc"},"data":{}}
- ACTION: {"id":"8gnc9dz6xynn","action":"edit","statement":"c9e5feb8b2d86bb05b17a37caff71a3a9a3d144e9a770419812c7edd8067783a","created":{"at":"2027-01-02T10:24:26.042Z","actor":"akc"},"data":{}}
- ACTION: {"id":"v6xc76psnmtp","action":"close","statement":"c9e5feb8b2d86bb05b17a37caff71a3a9a3d144e9a770419812c7edd8067783a","created":{"at":"2027-01-02T10:24:26.042Z","actor":"akc"},"data":{"claim":"c-bmra5d213eat","result":"completed"}}

right now a new prompt is needed asking agents to close the doen tasks

## Resolution

Updated the skill, guide and session hook to finish verified tasks without a reminder and report pending reviews. Installed and verified all five agents. The skill and workflow checks passed.
