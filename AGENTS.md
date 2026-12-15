# Paraphrasely

A macOS menu-bar app: select text in any app, press a global shortcut, and a model server already running on the Mac, or Apple's on-device model, rewrites it in a floating panel; one click puts the rewrite back. `README.md` and `docs/GUIDE.md` describe the app to its users (building, running, settings, signing, known limits): read them before changing behaviour a user can see, and change them in the same commit when that behaviour changes. `CONTRIBUTING.md` holds the setup, checks and test instructions for contributors.

## Checking a change

1. `scripts/swift.sh build` at the root: no warnings from this repository's code. Plain `swift build` under the Command Line Tools fails for lack of the SwiftUI macro plugin.
2. `scripts/lint.sh`: exits 0. `scripts/lint.sh --fix` reformats in place; a finding it leaves behind needs a code change.
3. `scripts/test.sh`: exits 0 and prints a non-zero test count for each of the four packages. Always go through this script: it checks each package's count and fails a run with no summary, which a green plain `swift test` does not. Under the Command Line Tools, plain `swift test` runs a package's tests but cannot build the root. To run a subset: `scripts/swift.sh test --package-path <package> --filter <name>`.
4. A view changed: run `scripts/previews.sh`, then look at every PNG in `build/previews/`, light and dark. A new panel or settings state gets a fixture in `Sources/ParaphraselyPreviews` first. The panel's look changed: also run `scripts/readme-images.sh`, so the README's pictures and demo stay true, and look at them.
5. The icon changed: run `scripts/icon-previews.sh`, then look at every PNG in `build/icon-previews/`, every appearance.
6. Behaviour that needs a live session (the hotkey firing, capture and replace in real apps, key handling in the panel): report it as unverified. The owner tries it.

## Property tests

A rule that holds for any input is stated as a property, beside the example tests of the same code, and `scripts/test.sh` runs it on a fixed seed. `Packages/PropertyKit` holds the seeded generator, the input generators and the `forAll` runner; `CONTRIBUTING.md`'s section on property tests has the seed and case-count variables.

- Inside `forAll`, assert with `try ensure(...)` and `try ensureEqual(...)`. `#expect` there records a failure with no seed and no input.
- Generate a plain value that describes the scenario and build the fakes from it inside the body, so a failing input prints readably.
- Randomness in any test comes from `SeededGenerator`, so every failure can be run again.
- A red property has found a bug or an open question. Fix the code when the intended behaviour is written down; raise it with the owner when it is not. The property keeps its strength either way.
- A bug a property finds also gets an example test: the default 100 cases may not reach it again.
- After changing the output cleaner, the SSE parser or the diff, soak: `PARAPHRASELY_PROPERTY_CASES=3000 scripts/test.sh`.

## The live session is the owner's

This app reaches into other apps, and it is developed on the Mac it runs on. Exercise capture, replace, the pasteboard and the hotkey through fakes behind the protocols that exist for this: `AccessibilityClient`, `PasteboardClient`, `KeyEventPoster` and `ApplicationClient` in SelectionKit; `OnDeviceModel` in ParaphraseKit (the seam over FoundationModels); `ParaphraseService`, `OnDeviceService`, `SelectionProviding`, `PanelPresenting`, `ClipboardWriting` and `HotkeyRegistering` in the app. A pasteboard test uses `NSPasteboard(name:)` with a unique name. See the interface through the off-screen previews.

Hard guardrails on the live session. An agent never:

- posts a synthetic keyboard or mouse event, or presses the global shortcut;
- reads another app's content or selection, or writes an Accessibility value into it (so `selection-probe capture` and `replace` are the owner's to run; `selection-probe status` is safe);
- reads, writes or clears `NSPasteboard.general`;
- shows the Accessibility permission prompt, or takes a screenshot;
- changes the keychain or a system setting, or uses `sudo`. Hand the owner the exact command instead.

The owner may have the app running. Rebuilding under it is fine; quitting or relaunching it is theirs unless they ask.

## The model server and Apple's model are the owner's

The engine talks to an OpenAI-compatible server it does not own, by default `http://127.0.0.1:8000`. Unit tests stub HTTP with `URLProtocol`. Live requests go one at a time and stay few; the opt-in live test is `PARAPHRASELY_LIVE_TEST=1 scripts/test.sh`. Starting, stopping or configuring a server, or downloading a model, is outside this project.

Requests to Apple's on-device model do not touch the owner's server. Unit tests use a fake `OnDeviceModel` and never the real model. Live requests to it stay few, one at a time, on made-up text, through the CLI (`paraphrase --source apple`). Turning Apple Intelligence on or downloading its model is the owner's, since it is a system setting.

## Where a change goes

- `Packages/ParaphraseKit`: everything about getting rewritten text out of a model: the OpenAI-compatible server (`ParaphraseEngine`) or Apple's on-device model (`OnDeviceEngine`), with the client, prompts, output cleaning and diff. A mode (`ParaphraseMode` in `Types.swift`: name, instruction, output language `keep`, `pair` or `free`) becomes a system prompt in one place, `PromptBuilder.systemPrompt`; the frame around the instruction is the app's. Foundation, NaturalLanguage and FoundationModels only; FoundationModels sits behind `#available(macOS 27, *)` and is weak-linked, because the app's minimum stays macOS 14.
- `Packages/SelectionKit`: the hotkey, the Accessibility permission, reading and replacing the selection. AppKit and Carbon, no views.
- `Sources/ParaphraselyCore`: the panel's state machine, settings, the person's mode list (`ModeList`, `ModesEditorModel`) and the wording of every failure and status message (`Messages.swift`). No AppKit or SwiftUI, so all of it is tested without a window. Behaviour goes here.
- `Sources/ParaphraselyUI`: SwiftUI views and AppKit windows, kept thin over Core; the modes editor sheet is `ModesEditorView`.
- `Resources/AppIcon.icon`: the app icon, an Icon Composer document that `scripts/bundle.sh` compiles. Edited by hand, three things cannot be guessed: every layer SVG is authored at 1024 × 1024 with a 1024 viewBox, because the image's own size sets its placement; unknown keys and missing image files are ignored silently, so a typo shows only in the render; a plain key beats its `-specializations` form. The menu-bar glyph is drawn separately, in code, in `Sources/ParaphraselyUI/MenuBarIcon.swift`, so a change to the mark is made in both places.
- `Packages/PropertyKit`: the property-test engine. Test targets only depend on it, and it builds without the test flags, so it stays free of `import Testing`.

## Conventions

- Swift 6 language mode stays on, tools version 6.4. Contain a C API that fights strict concurrency narrowly rather than lowering the mode.
- System frameworks only. A third-party package is the owner's decision.
- The Apple source needs macOS 27: the cut-off rule needs the output token count and the typed errors, which are macOS 27 in the SDK.
- Tests use Swift Testing (`import Testing`): `scripts/test.sh` counts tests from its summary line, so an XCTest case would go uncounted.
- `swift format` owns the style, through `.swift-format` at the root: 100 columns, four-space indentation. It leaves comments and string literals unwrapped, so bring those inside 100 columns by hand.
- Product rules pinned by tests: password fields are never read; text goes only to the chosen source: the configured server, or Apple's on-device model; the system permission prompt appears only from the onboarding button; a cut-off result is never offered for Replace; a selection captured by ⌘C is replaced by ⌘V; a rewrite that changes nothing gives the selection back exactly; the seven default modes build the same prompts byte for byte (`DefaultPromptsCharacterizationTests`); `modes` in `UserDefaults` holds only what the person changed, and data that cannot be read gives the defaults; the cleaned result is the same however the stream is cut into chunks. A change that needs one of those tests rewritten is a product decision: raise it with the owner.

## Building the app the owner runs

`scripts/bundle.sh` produces `build/Paraphrasely.app`, signed with the first valid code-signing identity in the keychain. macOS ties the Accessibility grant to that signature, so keep signing with it: an ad hoc build (`CODESIGN_IDENTITY=-`) of the app the owner runs loses the grant. When signing fails, `docs/GUIDE.md`'s section "Getting an Apple Development certificate" has the known cause.

The app is built with Xcode 27.2's toolchain (Swift 6.4.2). The Command Line Tools stay the active developer directory but lack the SwiftUI macro plugin, so `scripts/toolchain.sh` picks Xcode for every script through `DEVELOPER_DIR` and respects one already set; `scripts/swift.sh` runs any other swift command the same way. Leave `xcode-select` as it is: it is a system setting, and an agent does not change those.

The downloadable release is built by `.github/workflows/release.yml` on a tag push, signed ad hoc, on GitHub's runner. The version lives in `scripts/bundle.sh`. An agent builds no release locally.
