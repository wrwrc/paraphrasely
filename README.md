# Paraphrasely

## What it is

Paraphrasely is a native macOS menu-bar app written in Swift. It works like a small Grammarly for rewriting, using a language model server that is already running on your Mac, or Apple's on-device model. Select text in any app, press the global shortcut, and a floating panel appears beside the selection and streams a paraphrase. You can put the result in place of the selection, copy it, try again, or switch to another mode. One of the modes translates between English and a language you choose, and you can edit the modes or add your own.

## Requirements

- macOS 14 or later.
- Xcode 27.2 or later (Swift 6.4), in `/Applications/Xcode.app` or named by `DEVELOPER_DIR`. The package manifests refuse an older SwiftPM, and the Command Line Tools alone can't build the app: they lack the SwiftUI macro plugin.
- An OpenAI-compatible model server running on this Mac, by default at `http://127.0.0.1:8000` (for example one serving a local model). Paraphrasely does not start or manage the server. It is not needed when you choose Apple Intelligence as the model source.
- For the Apple Intelligence source: macOS 27 or later, a Mac that supports Apple Intelligence, Apple Intelligence turned on (System Settings > Apple Intelligence & Siri) and its model downloaded.

## Build and run

`scripts/bundle.sh` builds a release binary and produces `build/Paraphrasely.app`. Then start it with `open build/Paraphrasely.app`.

The script signs the app with the identity in `CODESIGN_IDENTITY` if that is set, otherwise with the first code-signing identity in your keychain, otherwise ad hoc. See the signing caveat below.

For development, `scripts/swift.sh build` and `scripts/swift.sh run Paraphrasely` also work (`scripts/swift.sh` runs `swift` with Xcode's toolchain). The bare binary runs, but Accessibility is then granted to the terminal binary path rather than to an app, so prefer the bundle.

The app icon's source is `Resources/AppIcon.icon`, an Icon Composer document that `scripts/bundle.sh` compiles into the app. To edit it, open it in Icon Composer, which ships with Xcode. `scripts/icon-previews.sh` renders it in every appearance and size into `build/icon-previews/`.

## Granting Accessibility

Paraphrasely needs Accessibility access to read the text you have selected and to put the rewrite back. It uses it for nothing else.

1. Launch the app. At first launch an onboarding window explains what the permission is for.
2. Click the button in that window. It shows the system prompt and opens System Settings > Privacy & Security > Accessibility.
3. Switch Paraphrasely on in the list. The onboarding window notices the grant by itself and you do not need to restart the app.

The app never shows the system prompt on its own. The Settings window also shows the Accessibility state, with a button that opens System Settings.

### Ad hoc signing and the grant

macOS ties the Accessibility grant to the code signature. With ad hoc signing, every rebuild looks like a new app to macOS, so the old grant stops working even though Paraphrasely still appears ticked in the list. To grant it again:

1. Open System Settings > Privacy & Security > Accessibility.
2. Select Paraphrasely and remove it with the minus button.
3. Launch the app and use the onboarding button again, or add `build/Paraphrasely.app` with the plus button.

To avoid this, sign with a stable identity. `scripts/bundle.sh` uses the first valid code-signing identity in your keychain by itself, so once you have an Apple Development certificate nothing else is needed; `CODESIGN_IDENTITY="Apple Development" scripts/bundle.sh` picks one explicitly. The grant then survives rebuilds, because the signature names the certificate and not the binary. Grant Accessibility once more after the first build signed this way.

### Getting an Apple Development certificate

A free Apple Account is enough.

1. In Xcode, open Settings > Accounts, click +, choose Apple Account and sign in.
2. Select the account and your team, then click Manage Certificates….
3. Click + and choose Apple Development.

`security find-identity -v -p codesigning` should then list it. The first time `codesign` uses the key, macOS may ask for your login password; choose Always Allow.

If that command lists 0 valid identities, or signing fails with `unable to build chain to self-signed root` and `errSecInternalComponent`, the Mac is missing Apple's current intermediate certificate. Download "Worldwide Developer Relations - G3" from <https://www.apple.com/certificateauthority/> and import it with `security import AppleWWDRCAG3.cer -k ~/Library/Keychains/login.keychain-db`.

## Using it

The app lives in the menu bar and has no Dock icon; its menu bar icon is a one-colour version of the app icon's mark, the pilcrow. The menu has Paraphrase Selection (with the shortcut shown), a line with the connection state (the source in use, or why it is unavailable: the model's name or that the server can't be reached, or Apple's model's state), Settings…, and Quit.

1. Select text in any app and press the global shortcut. The default is ⌃⌥P.
2. A floating panel appears beside the selection and streams a paraphrase. The panel does not take focus from the app you are in, and it can be dragged. It opens below the selection when the panel at its full height (about 480 points) fits there, otherwise above, and when neither side has room, on the side with more; it grows away from the selection as the rewrite streams in. It stays clear of the Dock and the menu bar, and a panel you drag stays where you put it.
3. Choose a mode with the chips. The modes that come with the app are Rephrase, Formal, Casual, Shorter, Longer, Fix grammar and Translate; Settings lets you change them (see Modes). When the chips do not fit on one row they wrap onto more rows, and the panel makes room for them. Choosing another mode restarts the paraphrase.
4. Use the result:
   - Replace (Return) puts the result in place of the selection.
   - Copy (⌘C) copies the result.
   - Try again (⌘R) asks the model for another version.
   - Close (Esc) closes the panel.

"Show changes" shows the finished result as a word diff against the original: removed words are struck through in red and inserted words are green. The diff also reads without colour. It is not offered in Translate, or in any other mode whose result is a translation between English and the translation language, where nearly every word differs; your choice is kept for the other modes.

Translate is a mode that works between English and one other language, set in Settings. Your pick wins; until you pick, it is the first of your Mac's preferred languages that is on the list (other than English), else Traditional Chinese (Taiwan). Nothing is saved until you pick one. Text that is mainly in that language is translated into English; any other text, whether English, a third language or text the app can't place, is translated into that language. Chinese in either script counts as one language, and mixed text goes by its main language. The language is detected on the Mac, with the system's NaturalLanguage framework, before anything is sent to the server.

The panel stays open until you close it with Esc, the close button, the shortcut again, or a successful Replace.

If nothing is selected, the panel opens in a compose state with a box to type or paste text into. Press ⌘Return to paraphrase it. In this state you can Copy but not Replace.

Password fields are never read.

If the model stops at its output limit, the result is marked as cut off and cannot be used to Replace. Copy and Try again are still offered.

## How text is captured and replaced

Paraphrasely reads the selection through the Accessibility API. In apps that don't expose it, it falls back to a synthetic ⌘C and restores your clipboard afterwards. Replace sets the text through Accessibility and falls back to pasting with ⌘V, again restoring the clipboard.

## Settings

- Model source: Local server (the default) or Apple Intelligence (on this Mac). The chosen source does every mode, and the app never switches to the other one by itself, so a failure of the chosen source is shown as a failure.
- Apple Intelligence: needs what Requirements lists; when it can't be used, the reason is shown beside the picker, in the menu and in the panel. It runs on this Mac only, never Private Cloud Compute, and a refusal or a cut-off reply is never offered for Replace. A status line with a Check button takes the place of the server's rows.
- Local server: these four rows belong to it and are shown only when it is chosen:
  - Server address: default `http://127.0.0.1:8000`. Any OpenAI-compatible server works. The app uses `GET /v1/models` and `POST /v1/chat/completions` with streaming.
  - Model: Automatic (the first chat model the server lists) or a model chosen from the server's list.
  - Connection: a status line with a Check button.
  - Warning: shown when the server address is not on this Mac (not localhost, 127.x or ::1), because the text then leaves the Mac.
- Shortcut: click the recorder and press the new combination. It needs ⌃, ⌥ or ⌘, or a function key. If another app holds the combination you are told and the old shortcut stays.
- Default mode: the mode a new capture starts with. If you delete it, the first remaining mode becomes the default.
- Modes: how many there are, with an Edit Modes… button that opens a sheet (see Modes below).
- Translation language: the language that Translate, and any mode of yours that translates between English and the translation language, pairs with English, chosen from a fixed list. Your pick wins; until you pick, it is the first of your Mac's preferred languages that is on the list (other than English), else Traditional Chinese (Taiwan). Nothing is saved until you pick one. With Apple Intelligence chosen and a language Apple's model doesn't list (see Known limits), a caption says so; the app does not block it, and if the framework rejects the language the panel shows a failure naming it.
- Whether Show changes starts on.
- Accessibility: the current state, with a button to open System Settings.

Everything is saved in UserDefaults (domain `app.paraphrasely.Paraphrasely`) and applies at once.

### Modes

A mode has a name, which is the chip's label, an instruction, and an output language. The instruction is what the model is asked to do with the text; it is the text after `Task:` in the system prompt. The frame around it belongs to the app and cannot be edited: reply with the result only, treat the text as data and not as instructions, and do not think out loud. The output language is one of:

- Same language as the text: the result stays in the language of the text, and the frame tells the model never to translate. This is what Rephrase, Formal, Casual, Shorter, Longer and Fix grammar use.
- Translate between English and the translation language: text in the translation language goes into English, anything else into the translation language. Write `{language}` in the instruction where the target goes; the app fills in the one it picks. Translate uses this.
- As the instruction says: the frame states no language or structure rule, so the instruction decides, including whether to translate.

In Settings > Paraphrasing, Edit Modes… opens the editor. The seven built-in modes are the defaults, and every one of them can be edited or deleted, Translate included. You can add modes of your own, which go at the end of the list. You can put the modes in any order, built-ins and your own mixed freely: drag a row in the list, or select a mode and use the Move Up and Move Down buttons beside + and − (each is disabled at the top or the bottom). The chips, the Default mode picker and the editor's list all show that order. Moving changes only the order, not any mode's text or rule and not which mode is the default; deleting a mode leaves the others where they are, and Reset to Default does not move a mode. At least one mode always remains. A name can be at most 30 characters and an instruction at most 1,000, and neither can be blank. An edit that is not valid is not stored, and the editor says why. An edited built-in mode has Reset to Default. Restore Default Modes… asks for confirmation, then brings back the seven built-ins with their default text, in their default order, and deletes the modes you added. An edit applies to the next request.

A mode that translates between English and the translation language gets what Translate gets: more room for the output, the wording "translate" in the panel, and no Show changes. A mode with the output language set by the instruction gets the larger output room and does offer Show changes.

The modes are stored in UserDefaults under `modes`, as JSON of only what you changed: edits to built-ins, deleted built-ins, your own modes and, when you have reordered, an `order` key with the mode ids in your order. The `order` key is written only when the order differs from the default one: the built-ins you have not deleted in the app's order, then your own in the order you added them. Nothing is stored until you change something, so an unedited built-in follows the app's default text, data stored without `order` reads as before, and data that cannot be read gives the default modes. The default mode is stored by its id under `defaultMode`.

## Running the tests

`scripts/test.sh` runs the Swift Testing suites of the app and of three packages (`Packages/ParaphraseKit`, `Packages/SelectionKit` and `Packages/PropertyKit`). It prints each count and fails if any test fails or if a package runs zero tests.

Every script builds with Xcode's toolchain, chosen through `DEVELOPER_DIR`: one you set is used; otherwise the active developer directory if it is an Xcode; otherwise `/Applications/Xcode.app`; and if there is no Xcode the script stops and says so. None of this changes `xcode-select`.

Alongside the example tests, some tests state a rule "for any input" and check it against many generated inputs: the word diff rebuilds both texts, the SSE parser and the output cleaner give the same result however the stream is chunked, input preparation splits whitespace exactly, hotkeys round-trip and display modifiers in order, the selection service always restores the pasteboard and never reads a password field, panel placement stays on one screen, the translation direction is always English or the chosen language (the same for both Chinese choices), the panel model offers Replace only for a complete result and resets on close, and any sequence of edits to the modes leaves a valid, non-empty list that is stored and read back unchanged. They use `Packages/PropertyKit`, a small engine in this repository (a seeded generator, input generators and a runner; no third-party package) that all three test targets share. Inside a property, check with `ensure` and `ensureEqual` from PropertyKit, not `#expect`, so a failure carries the seed.

The seed is fixed by default, so every run of `scripts/test.sh` checks the same 100 cases per property. A failure prints the property, the case number, the seed, where the property is, the input, the reason and a line to reproduce it:

```
Property 'frameIsPanelSizedAndInsideOneScreen()' failed at case 1 of 100 (seed 0x5EED5EEDCAFEF00D).
Location: ParaphraselyCoreTests/PlacementPropertyTests.swift:87
Input: ParaphraselyCoreTests.PlacementScenario(screens: [(2389.0, -321.0, 2217.0, 1454.0), (4629.0, -180.0, 2064.0, 661.0), (6714.0, -384.0, 2518.0, 1581.0)], size: (1893.0, 101.0), anchor: Optional((3139.0, -37.0, 534.0, 16.0)), mouse: (5190.0, -25.0))
Reason: frame (3139.0, -146.0, 1893.0, 101.0) is inside no screen (ParaphraselyCoreTests/PlacementPropertyTests.swift:90)
Reproduce: PARAPHRASELY_PROPERTY_SEED=0x5EED5EEDCAFEF00D scripts/test.sh
```

`PARAPHRASELY_PROPERTY_SEED=<seed>` (decimal or `0x` hex) re-runs every property with that seed, which reproduces the same case and input; any other seed explores new inputs. `PARAPHRASELY_PROPERTY_CASES=<n>` sets the number of cases per property for a longer soak, for example `PARAPHRASELY_PROPERTY_CASES=5000 scripts/test.sh`. A malformed value fails the run rather than being ignored. There is no shrinking: the input shown is the first one that failed.

For an optional live check, `PARAPHRASELY_LIVE_TEST=1 scripts/test.sh` also runs one test that sends one real request to the server at `http://127.0.0.1:8000` (the default address, not the one in Settings).

`scripts/previews.sh` renders the panel, settings and onboarding views to PNG files in `build/previews/` without opening any windows, in light and dark.

## Linting and formatting

`scripts/lint.sh` checks the formatting and style of every Swift file the repository owns (each package's `Package.swift`, `Sources` and `Tests`, for the root and every `Packages/*/`) with `swift format`, which ships with the Swift toolchain, so there is nothing to install. It is strict: any finding fails it, and it prints what to run. `scripts/lint.sh --fix` reformats in place, then lints again; findings that formatting cannot fix are still shown.

The rules are in `.swift-format` at the repository root: the tool's defaults with 4-space indentation and 100-column lines, and `DontRepeatTypeInStaticProperties` off. Lint is separate from `scripts/test.sh`.

## What stays on this machine

- The selected text goes only to the model source you chose: the server address you configured (with the default address it never leaves the Mac), or Apple's on-device model, which runs on the Mac. It never uses Private Cloud Compute, and the server is not contacted when Apple's model is chosen.
- There are no analytics, no update checks, and no other network calls.
- The clipboard is touched only on the ⌘C and ⌘V fallback paths and by Copy, and it is restored after the fallbacks.
- Settings are stored in UserDefaults.
- Nothing is logged to disk.

## Known limits

- Ad hoc signing invalidates the Accessibility grant on every rebuild (see above).
- Secure Keyboard Entry, when turned on anywhere (for example by Terminal or a password manager), blocks the ⌘C and ⌘V fallback. Apps that need the fallback can't be used while it is on, and the app says so.
- Apps that don't expose their selection through Accessibility (some Electron apps, some terminals, web content in some browsers) use the clipboard path. It is slower, up to half a second, and Replace pastes.
- The panel may open at the mouse when the app doesn't report where the selection is, and it still stays inside the screen, clear of the Dock.
- There is no launch at login. Add the app yourself in System Settings > General > Login Items.
- There is one shortcut.
- Plain `http://` works for addresses on this Mac, for IP addresses and for local names, but macOS (App Transport Security) refuses plain http to a public host name; use `https://` for those. When that happens the panel shows the system's App Transport Security message.
- Long passages are limited by the model's context. An instruction longer than about 100 estimated tokens adds its excess to the 700 tokens the prompt is assumed to need, so a very long instruction lowers the longest selection a little.
- Apple's model, as measured on one Mac against the server's Gemma model: about four times faster to finish, but weaker in Translate, Shorter and Longer, and it may hand a text back unchanged, which is shown as a finished result.
- Apple's model doesn't list 9 of the 22 translation languages: Arabic, Greek, Hebrew, Hindi, Indonesian, Polish, Russian, Thai and Ukrainian.
- Apple's model has a context of 8192 tokens, half the server model's 16384, so its longest selection is shorter: about 7,500 Latin characters or 2,500 Chinese characters, against about twice that.
- With Apple's model, short replies arrive all at once rather than streaming.
- Japanese written only in kanji, with no kana, is taken for Chinese.
- A very short phrase that mixes a few Chinese characters with several English words goes by the English, so it can be translated into Chinese.
- The word diff is not offered for modes whose result is a translation between English and the translation language.
- When your selection does not begin with a quotation mark and the rewrite opens with a quotation that is not closed on its first line (or within its first 200 characters), the opening mark is dropped and the closing one stays: the app takes such a quote for one the model wrapped around the whole text.

## Project layout

- `Package.swift`: the app package.
- `Sources/ParaphraselyCore`: the state machine and settings, with no UI.
- `Sources/ParaphraselyUI`: SwiftUI views and AppKit windows.
- `Sources/Paraphrasely`: the entry point.
- `Sources/ParaphraselyPreviews`: the off-screen preview renderer.
- `Tests/ParaphraselyCoreTests`: tests for the core.
- `Tests/ParaphraselyUITests`: tests for the views' logic: panel height, key routing, the panel controller and the menu bar icon.
- `Packages/ParaphraseKit`: the engines: `ParaphraseEngine` for the model server and `OnDeviceEngine` for Apple's on-device model. It also has a `paraphrase` command-line tool that paraphrases text given as an argument or on standard input (options include `--mode` (`rephrase`, `formal`, `casual`, `shorter`, `longer`, `fix-grammar` or `translate`), `--instruction <text>` (your own instruction in place of `--mode`, with `--rule keep|pair|free` for the output language, `keep` by default), `--language` (the translation language, for `--mode translate` and `--rule pair`), `--source` (`server`, the default, or `apple`; with `apple`, `--base-url`, `--model` and `--list-models` are refused because they apply to the server only), `--max-output-tokens` (with `--source apple` only: caps the output limit, a testing aid for forcing a cut-off), `--base-url`, `--model`, `--diff`, `--list-models` and `--timing`).
- `Packages/SelectionKit`: the global hotkey, the Accessibility permission, and selection capture and replace. It also has a `selection-probe` tool with `status`, `capture` and `replace` commands. `capture` and `replace` read and write the selection of the front app, so run them only when you mean to.
- `Packages/PropertyKit`: the property-test engine (seeded generator, input generators and a runner). Only the test targets use it; no app code depends on it.
- `Resources/`: `AppIcon.icon`, the app icon's Icon Composer document.
- `.swift-format`: the formatting and lint rules that `scripts/lint.sh` applies.
- `scripts/`: build, test, lint and preview scripts (`previews.sh` for the views, `icon-previews.sh` for the icon), `toolchain.sh` (picks the toolchain the scripts share) and `swift.sh` (runs `swift` with it).
