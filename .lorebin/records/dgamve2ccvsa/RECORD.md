# Keep shared styles and elements the same on the homepage and docs

- TYPE: rule
- CREATED: 2026-12-26T07:48:37.124Z
- UPDATED: 2026-12-26T07:48:37.124Z
- FILES: website/index.html, website/docs/index.html, website/style.css, website/site.js, website/home.css, website/docs/style.css
- SUBJECT: website.shared
- ACTION: {"id":"dgamve2ccvsa","action":"create","statement":"f2bdd40f6ea29d468fb01ff3636be4449b98c7a0cf6563293d2c8f2b7c6f9326","created":{"at":"2026-12-26T07:48:37.124Z","actor":"akc"},"data":{}}

When you change something the homepage and docs page share, such as colors, fonts, the header, navigation, footer, logo, favicon or theme switch, apply it to both pages and check them together. Put shared styles in `website/style.css` and shared behavior in `website/site.js`. Use `website/home.css` and `website/docs/style.css` only for what appears on one page. Relative link paths and the current page marker can differ.

## Rationale

People move between the two pages and should see one site. The header, footer and favicon markup is written separately in each HTML file, so changing one page does not update the other.
