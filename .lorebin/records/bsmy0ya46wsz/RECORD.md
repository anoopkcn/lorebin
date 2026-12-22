# Check visual website changes in the light and dark themes

- TYPE: rule
- CREATED: 2026-12-22T01:20:16.712Z
- UPDATED: 2026-12-22T01:20:16.712Z
- FILES: website/style.css
- SUBJECT: website.themes
- ACTION: {"id":"create","action":"create","revision":"73c74001f4907dd471bea2d7952538bd3a08a40ae1c12c943a1636eff96366b0","created":{"at":"2026-12-22T01:20:16.712Z","actor":"akc"},"data":{}}

Check a visual change in both themes with the switch in the header. Colors in `website/style.css` are `light-dark()` pairs.

## Rationale

Each color has a separate value for each theme, so a change can look right in one and wrong in the other.
