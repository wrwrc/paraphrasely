# Contributing to Paraphrasely

Thank you for looking at the code. This page tells you how to set up, what to run before you send a change, and what a pull request should hold. What the app does for a user is described in the [README](README.md) and the [guide](docs/GUIDE.md).

## Before you start

Open an issue first for anything that changes behaviour a user sees: a new setting, a new mode, a different key, a different message. Say what you want to change and why, and wait for an answer before you write it. When you open a new issue, GitHub offers a bug report form and a feature request form. Small fixes (a typo, a bug with one obvious cause, a test that was missing) can go straight to a pull request.

Looking for something to pick up? The guide's [Known limits](docs/GUIDE.md#known-limits) lists what the app does not do yet, or does only in part. Talk it over in an issue before you start on one.

## Code of conduct

Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md). How to report a problem is in it.

## Set up

You need Xcode 27.2 or later (Swift 6.4) and macOS 14 or later. The Command Line Tools alone are not enough: they lack the SwiftUI macro plugin, so plain `swift build` fails with them.

Every script in `scripts/` picks the toolchain through `scripts/toolchain.sh`. A `DEVELOPER_DIR` you set is used; otherwise the active developer directory if it is an Xcode; otherwise `/Applications/Xcode.app`; and if there is no Xcode the script stops and says so. None of this changes `xcode-select`, which is a system setting.

Build the app and its packages with:

```
scripts/swift.sh build
```

`scripts/swift.sh` runs any `swift` command under that toolchain. To run the app straight from the build, use `scripts/swift.sh run Paraphrasely`. The bare binary runs, but Accessibility is then granted to the terminal binary path rather than to an app, so prefer the bundle.

To build the app, use `scripts/bundle.sh`, which produces `build/Paraphrasely.app`. How it signs, and why signing matters for the Accessibility grant, is in the [guide](docs/GUIDE.md#building-and-signing).

## Checks to run

Run these before you open a pull request, in this order.

1. `scripts/swift.sh build` at the root: no warnings from this repository's code.
2. `scripts/lint.sh`: exits 0. `scripts/lint.sh --fix` reformats in place; a finding it leaves behind needs a code change.
3. `scripts/test.sh`: exits 0 and prints a non-zero test count for each of the four packages. It runs the Swift Testing suites of the app and of `Packages/ParaphraseKit`, `Packages/SelectionKit` and `Packages/PropertyKit`, prints each count, and fails if any test fails or if a package runs zero tests. Always go through this script rather than plain `swift test`, which can be green with no summary. A passing run ends like this (the counts change as tests are added):

   ```
   Package                  Result
   -----------------------  ----------------------
   root                     178 tests
   Packages/ParaphraseKit   239 tests
   Packages/SelectionKit    64 tests
   Packages/PropertyKit     27 tests

   All 508 tests passed in 4 packages.
   ```

   To run a subset: `scripts/swift.sh test --package-path <package> --filter <name>`.
4. A view changed: run `scripts/previews.sh`, then look at every PNG in `build/previews/`, light and dark. A new panel or settings state gets a fixture in `Sources/ParaphraselyPreviews` first.
5. The icon changed: run `scripts/icon-previews.sh`, then look at every PNG in `build/icon-previews/`, every appearance.

CI runs the first three (build, lint and test) on every push to `main` and every pull request, through `.github/workflows/ci.yml`, on GitHub's `xcode-27` runner image with Xcode 27.2.

Some behaviour needs a live session: the hotkey firing, capture and replace in real apps, key handling in the panel. The tests exercise these through fakes. If your change touches them, say in the pull request that you could not verify it live, or how you did.

## Tests

The tests use Swift Testing (`import Testing`). `scripts/test.sh` counts tests from its summary line, so an XCTest case would go uncounted. Test code that needs randomness takes it from `SeededGenerator`, so every failure can be run again. A pasteboard test uses `NSPasteboard(name:)` with a unique name, never `NSPasteboard.general`.

### Property tests

Alongside the example tests, some tests state a rule "for any input" and check it against many generated inputs: the word diff rebuilds both texts, the SSE parser and the output cleaner give the same result however the stream is chunked, input preparation splits whitespace exactly, hotkeys round-trip and display modifiers in order, the selection service always restores the pasteboard and never reads a password field, panel placement stays on one screen, the translation direction is always English or the chosen language (the same for both Chinese choices), the panel model offers Replace only for a complete result and resets on close, and any sequence of edits to the modes leaves a valid, non-empty list that is stored and read back unchanged. They use `Packages/PropertyKit`, a small engine in this repository (a seeded generator, input generators and a runner; no third-party package) that all three test targets share. Inside a property, check with `ensure` and `ensureEqual` from PropertyKit, not `#expect`, so a failure carries the seed.

Generate a plain value that describes the scenario and build the fakes from it inside the body, so a failing input prints readably.

The seed is fixed by default, so every run of `scripts/test.sh` checks the same 100 cases per property. A failure prints the property, the case number, the seed, where the property is, the input, the reason and a line to reproduce it:

```
Property 'frameIsPanelSizedAndInsideOneScreen()' failed at case 1 of 100 (seed 0x5EED5EEDCAFEF00D).
Location: ParaphraselyCoreTests/PlacementPropertyTests.swift:87
Input: ParaphraselyCoreTests.PlacementScenario(screens: [(2389.0, -321.0, 2217.0, 1454.0), (4629.0, -180.0, 2064.0, 661.0), (6714.0, -384.0, 2518.0, 1581.0)], size: (1893.0, 101.0), anchor: Optional((3139.0, -37.0, 534.0, 16.0)), mouse: (5190.0, -25.0))
Reason: frame (3139.0, -146.0, 1893.0, 101.0) is inside no screen (ParaphraselyCoreTests/PlacementPropertyTests.swift:90)
Reproduce: PARAPHRASELY_PROPERTY_SEED=0x5EED5EEDCAFEF00D scripts/test.sh
```

`PARAPHRASELY_PROPERTY_SEED=<seed>` (decimal or `0x` hex) re-runs every property with that seed, which reproduces the same case and input; any other seed explores new inputs. `PARAPHRASELY_PROPERTY_CASES=<n>` sets the number of cases per property for a longer soak, for example `PARAPHRASELY_PROPERTY_CASES=5000 scripts/test.sh`. A malformed value fails the run rather than being ignored. There is no shrinking: the input shown is the first one that failed.

A red property has found a bug or an open question. If the intended behaviour is written down, fix the code; if it is not, raise it in an issue. Either way the property keeps its strength. A bug a property finds also gets an example test, because the default 100 cases may not reach it again.

After you change the output cleaner, the SSE parser or the diff, soak:

```
PARAPHRASELY_PROPERTY_CASES=3000 scripts/test.sh
```

### The live test

For an optional live check, `PARAPHRASELY_LIVE_TEST=1 scripts/test.sh` also runs one test that sends one real request to the server at `http://127.0.0.1:8000` (the default address, not the one in Settings). It needs an OpenAI-compatible server there. Everything else stubs HTTP with `URLProtocol` and uses a fake `OnDeviceModel` in place of Apple's model.

## Lint and formatting

`scripts/lint.sh` checks the formatting and style of every Swift file the repository owns (each package's `Package.swift`, `Sources` and `Tests`, for the root and every `Packages/*/`) with `swift format`, which ships with the Swift toolchain, so there is nothing to install. It is strict: any finding fails it, and it prints what to run. `scripts/lint.sh --fix` reformats in place, then lints again; findings that formatting cannot fix are still shown.

The rules are in `.swift-format` at the repository root: the tool's defaults with 4-space indentation and 100-column lines, and `DontRepeatTypeInStaticProperties` off. `swift format` leaves comments and string literals unwrapped, so bring those inside 100 columns by hand. Lint is separate from `scripts/test.sh`.

## Previews and the README images

`scripts/previews.sh` renders the panel, settings and onboarding views to PNG files in `build/previews/` without opening any windows, in light and dark. Use it to see what a view change looks like.

The demo at the top of the README, `docs/images/demo-light.gif` and `docs/images/demo-dark.gif`, is rendered by `scripts/demo.sh`. Every frame is the app's own panel view drawn off-screen by `paraphrasely-previews --demo`, so nothing is recorded and no window is shown.

The other pictures are copies of preview renders and of the icon render. `scripts/readme-images.sh` refreshes all of them: it runs `scripts/previews.sh`, `scripts/demo.sh` and `scripts/icon-previews.sh`. Look at the pictures before you commit them.

## The app icon

The app icon's source is `Resources/AppIcon.icon`, an Icon Composer document that `scripts/bundle.sh` compiles into the app. To edit it, open it in Icon Composer, which ships with Xcode. `scripts/icon-previews.sh` renders it in every appearance and size into `build/icon-previews/`.

Edited by hand, three things cannot be guessed: every layer SVG is authored at 1024 × 1024 with a 1024 viewBox, because the image's own size sets its placement; unknown keys and missing image files are ignored silently, so a typo shows only in the render; a plain key beats its `-specializations` form.

The menu-bar glyph is drawn separately, in code, in `Sources/ParaphraselyUI/MenuBarIcon.swift`, so a change to the mark is made in both places.

## Project layout

- `Package.swift`: the app package.
- `Sources/ParaphraselyCore`: the state machine and settings, with no UI.
- `Sources/ParaphraselyUI`: SwiftUI views and AppKit windows.
- `Sources/Paraphrasely`: the entry point.
- `Sources/ParaphraselyPreviews`: the off-screen preview renderer.
- `Tests/ParaphraselyCoreTests`: tests for the core.
- `Tests/ParaphraselyUITests`: tests for the views' logic: panel height, key routing, the panel controller and the menu bar icon.
- `Packages/ParaphraseKit`: the engines: `ParaphraseEngine` for the model server and `OnDeviceEngine` for Apple's on-device model. It also has the `paraphrase` command-line tool (see [Command-line tools](docs/GUIDE.md#command-line-tools)).
- `Packages/SelectionKit`: the global hotkey, the Accessibility permission, and selection capture and replace. It also has the `selection-probe` tool (see [Command-line tools](docs/GUIDE.md#command-line-tools)).
- `Packages/PropertyKit`: the property-test engine (seeded generator, input generators and a runner). Only the test targets use it; no app code depends on it.
- `Resources/`: `AppIcon.icon`, the app icon's Icon Composer document.
- `.github/`: the CI and Release workflows, the issue forms and the release notes.
- `.swift-format`: the formatting and lint rules that `scripts/lint.sh` applies.
- `scripts/`: build, test, lint and preview scripts (`previews.sh` for the views, `icon-previews.sh` for the icon), `toolchain.sh` (picks the toolchain the scripts share), `swift.sh` (runs `swift` with it), `demo.sh` (renders the README demo) and `readme-images.sh` (refreshes the README pictures).

## Conventions

- Swift 6 language mode stays on, tools version 6.4. Contain a C API that fights strict concurrency narrowly rather than lowering the mode.
- System frameworks only. A third-party package is the maintainer's decision: ask in an issue first.
- Tests use Swift Testing, not XCTest.
- `swift format` owns the style (see [Lint and formatting](#lint-and-formatting)).
- Product rules are pinned by tests: password fields are never read; text goes only to the chosen source, the configured server or Apple's on-device model; the system permission prompt appears only from the onboarding button; a cut-off result is never offered for Replace; a selection captured by ⌘C is replaced by ⌘V; a rewrite that changes nothing gives the selection back exactly; the seven default modes build the same prompts byte for byte (`DefaultPromptsCharacterizationTests`); `modes` in `UserDefaults` holds only what you changed, and data that cannot be read gives the defaults; the cleaned result is the same however the stream is cut into chunks. A change that needs one of those tests rewritten is a product decision: raise it in an issue first.
- Apple's on-device model is called through FoundationModels behind `#available(macOS 27, *)` and is weak-linked, because the app's minimum stays macOS 14. The Apple source needs macOS 27: the cut-off rule needs the output token count and the typed errors, which are macOS 27 in the SDK.

Where a change goes:

- `Packages/ParaphraseKit`: everything about getting rewritten text out of a model: the OpenAI-compatible server (`ParaphraseEngine`) or Apple's on-device model (`OnDeviceEngine`), with the client, prompts, output cleaning and diff. Foundation, NaturalLanguage and FoundationModels only.
- `Packages/SelectionKit`: the hotkey, the Accessibility permission, reading and replacing the selection. AppKit and Carbon, no views.
- `Sources/ParaphraselyCore`: the panel's state machine, settings, and the wording of every failure and status message (`Messages.swift`). No AppKit or SwiftUI, so all of it is tested without a window. Behaviour goes here.
- `Sources/ParaphraselyUI`: SwiftUI views and AppKit windows, kept thin over Core.
- `Resources/AppIcon.icon`: the app icon (see [The app icon](#the-app-icon)).
- `Packages/PropertyKit`: the property-test engine. Test targets only depend on it, and it builds without the test flags, so it stays free of `import Testing`.

The seams for faking the outside world are `AccessibilityClient`, `PasteboardClient`, `KeyEventPoster` and `ApplicationClient` in SelectionKit; `OnDeviceModel` in ParaphraseKit (the seam over FoundationModels); and `ParaphraseService`, `OnDeviceService`, `SelectionProviding`, `PanelPresenting`, `ClipboardWriting` and `HotkeyRegistering` in the app.

## Pull requests

A pull request holds:

- One concern.
- The checks above passing.
- An update to the README or the guide in the same pull request, when it changes behaviour a user can see.
- A look at the previews, when it changes a view.
- A line on what you could not verify, for example behaviour that needs a live session.

## Cutting a release

This is for maintainers.

1. Set the version in `scripts/bundle.sh`, the `CFBundleShortVersionString` in the Info.plist heredoc, and commit to `main`.
2. Tag that commit `v<version>` and push the tag.
3. The Release workflow (`.github/workflows/release.yml`) then runs the tests; builds a universal app (arm64 and x86_64) signed ad hoc; fails if the tag and the app's version differ; zips the app with `ditto` and writes the zip's SHA-256; and publishes the release with the text of `.github/release-notes.md` above GitHub's generated notes.

`PARAPHRASELY_UNIVERSAL=1` is the opt-in the workflow sets; a local `scripts/bundle.sh` builds for this Mac only. The release notes tell users why the app is signed ad hoc and how to open it the first time; the guide's section [Installing a downloaded release](docs/GUIDE.md#installing-a-downloaded-release) says the same at more length.

## Working with a coding agent

[AGENTS.md](AGENTS.md) holds the instructions for coding agents, including the guardrails on the live session.

## License

By contributing you agree that your contribution is licensed under the MIT license, see [LICENSE](LICENSE).
