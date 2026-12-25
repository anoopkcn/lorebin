# Align website copy controls and verify the homepage and documentation

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T11:11:22.761Z
- UPDATED: 2026-12-16T11:46:06.367Z
- FILES: website/index.html, website/docs/index.html, website/style.css, website/copy.js
- VERIFIED: 2026-12-16
- ACTION: {"id":"v7n32ftdef2c","action":"create","statement":"5313ae87bb875f6a111ac55769abecfa712f7b1c3a405d3df8e29ccb74734f1f","created":{"at":"2026-12-16T11:11:22.761Z"},"data":{}}
- ACTION: {"id":"import-v7n32ftdef2c","action":"close","statement":"5313ae87bb875f6a111ac55769abecfa712f7b1c3a405d3df8e29ccb74734f1f","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

Review the rendered homepage and docs for content and layout inconsistencies. Center each Copy button and check responsive widths, keyboard navigation, the tour, links and the commands people copy.

## Resolution

The homepage and docs now center Copy beside each shell example and put a full-width button below the commands on small screens. Copy feedback stays on the last button used. Both pages show the same install, PATH and version commands. The Windows link opens the download and PowerShell steps together. The tour uses the sample record's title, and the docs identify the revision to use when accepting a suggestion into an existing record.

Shared code typography, link styling and narrower table padding keep examples and reference tables readable across screen sizes.

The homepage now explains how agents can share an investigation and search connected projects. The headline and introduction are centered beside each other, with a consistent gap above the buttons. The homepage ends the installation section after skill setup. Both footers keep the license link without an arrow. Links in the text keep their color and underline at normal weight.

## Verification

Chrome, Firefox and WebKit showed centered controls and no horizontal page overflow at 22 widths from 320 to 1440 pixels. All local links resolved. At 390 and 1440 pixels, all 38 buttons copied the command text with a simulated clipboard and selected it when access failed. The contents menu, keyboard controls, all 12 tour views, replay, reduced motion and PowerShell link passed. The automated accessibility scan found no violations at those two widths.

The install snippet matched the README. I ran the other 33 documentation command blocks with the local CLI, using temporary projects for writes and the repository for the Git and sample search examples. I did not run the live installer or Windows PowerShell. All 12 build test steps passed and the Git whitespace check was clean.

After the final layout edits, I checked both pages in Chrome at 30 widths from 320 to 1600 pixels. All 38 Copy buttons stayed centered, the homepage buttons stayed on one line and neither page scrolled horizontally. All 185 local links resolved. Copying and manual selection returned the exact commands.

## Verification conditions (2026-12-16T11:28:06.695Z)

- Observed platform: aarch64-macos
- Observed commit: 98d958591d83783a06db0124c2ba79300a48acb6
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: playwright=1.66.0
- Supplied tool: axe-core=4.14.1
- Supplied input: website/index.html
- Supplied input: website/docs/index.html
- Supplied input: website/style.css
- Supplied input: website/copy.js

## Verification conditions (2026-12-16T11:46:06.367Z)

- Observed platform: aarch64-macos
- Observed commit: 4237d5d6ec712dbf49be0350c0eafc778512434a
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied input: website/index.html
- Supplied input: website/docs/index.html
- Supplied input: website/style.css
- Supplied input: website/copy.js
