# Grabbit

macOS menu-bar screenshot and annotation app (Swift, AppKit). Build with `make`, run with `make run`, test with `make test`.

## Testing

- `make test` runs the app-logic tests (`Tests/GrabbitTests`, Swift Testing) and the release-script tests (`Tests/scripts`, Python `unittest`). Run it before committing; CI runs it on every push to `mine`, and `make release` refuses to release if it fails.
- The app is built by `build.sh` (swiftc); `Package.swift` is only for tests. A new file in `Sources/` is picked up by both.
- Put logic where tests can reach it: in `GrabbitDocument`, `LibraryManager` or a small type of its own (like `PastePlacement`), not inside `EditorWindowController`, which needs a window.
- A bug fix comes with a test that fails without the fix.
- Tests run on the main actor (`@MainActor` suites), build documents with `makeDocument()` and wrap edits in `action(doc) { … }` so undo works. Anything touching the library folder uses `withTemporaryLibrary`, never the real one.
- Interface behaviour (windows, menus, mouse) isn't covered: check it with `make run`.

## Branches

Work and release on `mine`. `main` mirrors upstream and stays untouched; `make release` refuses to run from any other branch.

## How the editor holds images

- **One window, many documents.** `EditorWindowController` shows one library image at a time; `grabbitDocument` is swapped when you click another thumbnail. Anything the controller remembers (copies, selections, tool state) must note which document it belongs to, or it leaks into the next one.
- **Coordinates are normalized** (0–1, y=0 at the bottom) relative to that document's image. They're meaningless on an image of another size or shape.
- **Every image is a library file** (`~/Library/Application Support/Grabbit/Library`) plus a `.grabbit` JSON sidecar for annotations and border/shadow. There's no separate "save" model for the user.
- **Saving is automatic.** Any change must go through `updateChangeCount(.changeDone)` (the model's mutating methods do this), which schedules an autosave a second later; switching, ⌘S, close and quit save immediately. A change that skips this won't be saved.
- **Never change a document's image to "clear" it** (e.g. loading a blank image to empty the editor): that counts as an edit, and the save overwrites the library PNG.
- **Disk writes go through `LibraryManager.shared.io`**, one serial queue, so saves and deletes land in order.

## Commit messages are the release notes

`make release` builds the download page's "What's new" from the commit subjects since the last `v*` tag (`scripts/release_page.py`), and picks the version from their types (`scripts/next_version.sh`). So the subject line is written for the team, not for developers.

- **Shown on the page:** `feat:` (under New), `fix:` (Fixes), `tweak:` / `perf:` (Improvements). The prefix is stripped and the first letter capitalised; the rest appears word for word.
- **Hidden:** `build:`, `chore:`, `ci:`, `docs:`, `test:`, `refactor:`, `style:`. Use these for anything a user wouldn't notice.
- **Version:** any `feat:` → minor; otherwise patch; `feat!:` / `fix!:` or `BREAKING CHANGE` in a body → major.

Write shown subjects as one short, plain-English line about the effect, with no trailing period. Put the how and why in the body.

| Instead of | Write |
|---|---|
| `feat: autosave library images; no unsaved-changes prompts` | `feat: images now save automatically, no more unsaved-changes prompt` |
| `fix: track source document for lastRegionCopy` | `fix: pasting a selection into another image keeps its size and shape` |

## Releasing

README → Releasing has the steps. Things to keep in mind:

- `release.local.env` is git-ignored and holds the signing identity, AWS profile and bucket details. Never commit it.
- Downloads are served from `grabbit.evessio.net` (`DOWNLOAD_DOMAIN`), not the bare CloudFront hostname, which Chrome blocks as dangerous.
- Each build has its update-feed URL built in, so installed copies keep checking whatever address they shipped with. Don't remove an address a release has shipped with: 0.4.0 checks `d27ktmaw9vqpqb.cloudfront.net`.
- `make release-dry` builds, signs and notarizes without uploading, tagging or pushing.

## Remotes

`origin` is the fork (`agilezulu/grabbit`); releases tag and push there. `upstream` (`recursivecodes/grabbit`) is never pushed to.
