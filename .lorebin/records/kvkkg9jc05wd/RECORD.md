# Check Quick tour playback in WebKit

- TYPE: finding
- CREATED: 2026-12-14T23:28:48.036Z
- FILES: website/demo.js, website/index.html

After changing the Quick tour, open the home page in WebKit with reduced motion off. Seek to the start of "Find a past fix" in the Agent view. Only the PyTorch prompt should appear. Check that the command appears as playback advances and that Replay returns to the prompt.

On a fresh load in Playwright WebKit 27.2, the old `getClientRects()` check selected the hidden You transcript for "Search across projects". The timer ran for that example while the terminal showed the entire answer for "Find a past fix" at 0:00. Chrome selected the correct transcript. Reading the checked radio buttons directly fixed the mismatch.

Playback, replay and seeking passed in WebKit and Chrome. Both browsers showed the full transcript with reduced motion enabled.
