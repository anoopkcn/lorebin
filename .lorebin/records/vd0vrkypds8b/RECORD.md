# 0.12 - Verify the first session for a developer and a coding agent

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-15T22:04:53.608Z
- UPDATED: 2026-12-16T02:09:40.833Z
- SLUG: first-session
- TAGS: roadmap
- FILES: README.md, website/docs/index.html, skills/lorebin/SKILL.md, tests/smoke.sh, tests/skill.sh
- DEPENDS-ON: xg71yhdmd2t6
- SOURCE: s48vf2rq9zk0, c52v4ctw6b79, k35zp617errb
- TAGS: v0.12
- DEPENDS-ON: qrb0hy9qacp7

## Objective

Make it easy for a new user to experience the value of project history. Cover both an empty repository and a checkout that already contains records.

## Acceptance criteria

- Walk through installation, setup, saving a failed attempt, handing off the task and finding the evidence from a changed line. Keep the initial path short and link to advanced examples.
- Test a fresh session with no project-specific agent instructions and a developer session without a skill. Check that the agent can find the failed attempt with a brief search and a single record summary. Verify that read-only investigation leaves the records untouched.
- Run the documented commands in clean environments, including an offline checkout after installation. Check the Windows instructions separately and record which platforms were actually exercised.

## Next step

Follow the current README in a clean directory, then open a second checkout as a new contributor. Record the first point where finding prior evidence requires information the guide has not supplied.
