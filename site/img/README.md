# App image provenance

The eight numbered PNGs were captured from the debug build of Codex Remote on
macOS on 2026-12-22. `CODEX_REMOTE_SCREENSHOT_MODE` supplies local,
illustrative provider and machine state through `ScreenshotFixtures.swift`;
the windows are the app's real SwiftUI views. No provider credentials, machines,
or network requests were used. The captures retain the native window chrome;
sample modes draw every window as if it were in front, so controls show their
normal enabled appearance.

`app-icon.png` is the 512-pixel export from `Scripts/make-icon.swift`. The same
generator builds `CodexRemote.icns`, which `Scripts/bundle.sh` installs in the
app bundle for distribution.

`wall.webp` is a still of the 3D wall on the homepage, drawn by `site/js/wall.js` with
one boat machine out. It shows when WebGL or JavaScript is unavailable, and behind the
share card (`og.png`, built by `Scripts/make-og.sh`) and the end of the page. No image
generator was used.

`blog/` holds the pictures for the blog posts, generated with Codex to match the homepage wall. Each post has a `.webp` for the page and a 1200×630 `.jpg` for link previews.
