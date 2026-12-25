# Check visual website changes in the light and dark themes

- TYPE: rule
- CREATED: 2026-12-22T01:20:16.712Z
- UPDATED: 2026-12-22T01:20:16.712Z
- FILES: website/style.css
- SUBJECT: website.themes
- ACTION: {"id":"bsmy0ya46wsz","action":"create","statement":"b229ba0609ef106aa950870c8d1ce7162e6e06ed16b242e7064e5d8b0eb38ed8","created":{"at":"2026-12-22T01:20:16.712Z","actor":"akc"},"data":{}}

Check a visual change in both themes with the switch in the header. Colors in `website/style.css` are `light-dark()` pairs.

## Rationale

Each color has a separate value for each theme, so a change can look right in one and wrong in the other.
