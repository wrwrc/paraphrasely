# Paraphrasely guide

The reference for using Paraphrasely after your first run. For a first rewrite, start with the [README](../README.md).

Contents: [Requirements](#requirements) · [Installing a downloaded release](#installing-a-downloaded-release) · [Building and signing](#building-and-signing) · [The Accessibility permission](#the-accessibility-permission) · [Using the panel](#using-the-panel) · [How text is captured and replaced](#how-text-is-captured-and-replaced) · [Settings](#settings) · [Modes](#modes) · [Command-line tools](#command-line-tools) · [Known limits](#known-limits)

## Requirements

To run Paraphrasely:

- macOS 14 or later. The downloaded app is universal, so it runs on Apple silicon and on Intel.
- A model source. Either of these:
  - An OpenAI-compatible model server running on this Mac, by default at `http://127.0.0.1:8000` (for example one serving a local model). Paraphrasely does not start or manage the server. It is not needed when you choose Apple Intelligence as the model source.
  - For the Apple Intelligence source: macOS 27 or later, a Mac that supports Apple Intelligence, Apple Intelligence turned on (System Settings > Apple Intelligence & Siri) and its model downloaded.

To build it from source, you also need Xcode 27.2 or later (Swift 6.4), in `/Applications/Xcode.app` or named by `DEVELOPER_DIR`. The package manifests refuse an older SwiftPM, and the Command Line Tools alone can't build the app: they lack the SwiftUI macro plugin.

## Installing a downloaded release

Each [release](https://github.com/wrwrc/paraphrasely/releases/latest) has `Paraphrasely-<version>.zip`, which holds `Paraphrasely.app`, and a `.sha256` file beside it. GitHub Actions builds the app from the source of the release's tag. The download is universal, for Apple silicon and Intel Macs. To install it, follow [Opening it the first time](#opening-it-the-first-time).

### Checking the download

The `.sha256` file lets you check the download. Put both files in one folder and run:

```
shasum -a 256 -c Paraphrasely-<version>.zip.sha256
```

It prints `OK` for the zip when the file is intact.

### Opening it the first time

This app is not notarised by Apple. It is signed ad hoc rather than with a Developer ID certificate, because a Developer ID and notarisation need a paid Apple Developer Program membership. So the first time you open it, macOS warns that it cannot check the app, and you have to allow it once:

1. Unzip the download and move `Paraphrasely.app` to your Applications folder.
2. Open it. macOS shows a warning and does not open it. Close the warning.
3. Choose Apple menu > System Settings, then click Privacy & Security in the sidebar. (You may need to scroll down.)
4. Go to Security, then click Open Anyway. The button is there for about an hour after you tried to open the app.
5. Enter your login password, then click OK.

From then on it opens like any other app. These steps come from Apple's guide, [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

### Accessibility after each update

macOS ties the Accessibility grant to the app's signature, and an ad hoc signature changes with every build. So after you install a new version, the old grant stops working even though Paraphrasely still appears switched on. The steps to grant it again are in [Ad hoc signing and the grant](#ad-hoc-signing-and-the-grant).

Building from source and signing with a certificate of your own avoids this. See [Building and signing](#building-and-signing).

## Building and signing

You need none of this to run a [downloaded release](#installing-a-downloaded-release). To build the app yourself, `scripts/bundle.sh` builds a release binary and produces `build/Paraphrasely.app`. Then start it with `open build/Paraphrasely.app`. A build made this way is for this Mac only; the downloaded release is universal.

The script signs the app with the identity in `CODESIGN_IDENTITY` if that is set, otherwise with the first code-signing identity in your keychain, otherwise ad hoc. See [Ad hoc signing and the grant](#ad-hoc-signing-and-the-grant) for what ad hoc signing costs you.

## The Accessibility permission

Paraphrasely needs Accessibility access to read the text you have selected and to put the rewrite back. It uses it for nothing else.

1. Launch the app. At first launch an onboarding window explains what the permission is for.
2. Click the button in that window. It shows the system prompt and opens System Settings > Privacy & Security > Accessibility.
3. Switch Paraphrasely on in the list. The onboarding window notices the grant by itself and you do not need to restart the app.

The app never shows the system prompt on its own. The Settings window also shows the Accessibility state, with a button that opens System Settings.

### Ad hoc signing and the grant

macOS ties the Accessibility grant to the code signature. With ad hoc signing, every new build looks like a new app to macOS, so the old grant stops working even though Paraphrasely still appears ticked in the list. This affects a downloaded release after each update, which is signed ad hoc, and a local build that was signed ad hoc after each rebuild. To grant it again:

1. Open System Settings > Privacy & Security > Accessibility.
2. Select Paraphrasely and remove it with the minus button.
3. Open the new app and use the onboarding button again, or add the app with the plus button (`Paraphrasely.app` in Applications for a download, `build/Paraphrasely.app` for a local build).

To avoid this, sign with a stable identity. `scripts/bundle.sh` uses the first valid code-signing identity in your keychain by itself, so once you have an Apple Development certificate nothing else is needed; `CODESIGN_IDENTITY="Apple Development" scripts/bundle.sh` picks one explicitly. The grant then survives rebuilds, because the signature names the certificate and not the binary. Grant Accessibility once more after the first build signed this way.

### Getting an Apple Development certificate

A free Apple Account is enough.

1. In Xcode, open Settings > Accounts, click +, choose Apple Account and sign in.
2. Select the account and your team, then click Manage Certificates….
3. Click + and choose Apple Development.

`security find-identity -v -p codesigning` should then list it. The first time `codesign` uses the key, macOS may ask for your login password; choose Always Allow.

If that command lists 0 valid identities, or signing fails with `unable to build chain to self-signed root` and `errSecInternalComponent`, the Mac is missing Apple's current intermediate certificate. Download "Worldwide Developer Relations - G3" from <https://www.apple.com/certificateauthority/> and import it with `security import AppleWWDRCAG3.cer -k ~/Library/Keychains/login.keychain-db`.

## Using the panel

The app lives in the menu bar and has no Dock icon; its menu bar icon is a one-colour version of the app icon's mark, the pilcrow. The menu has Paraphrase Selection (with the shortcut shown), a line with the connection state (the source in use, or why it is unavailable: the model's name or that the server can't be reached, or Apple's model's state), Settings…, and Quit.

1. Select text in any app and press the global shortcut. The default is ⌃⌥P.
2. A floating panel appears beside the selection and streams a paraphrase.
3. Choose a mode with the chips. The modes that come with the app are Rephrase, Formal, Casual, Shorter, Longer, Fix grammar and Translate; Settings lets you change them (see [Modes](#modes)). When the chips do not fit on one row they wrap onto more rows, and the panel makes room for them. Choosing another mode restarts the paraphrase.
4. Use the result:
   - Replace (Return) puts the result in place of the selection.
   - Copy (⌘C) copies the result.
   - Try again (⌘R) asks the model for another version.
   - Close (Esc) closes the panel.

The panel stays open until you close it with Esc, the close button, the shortcut again, or a successful Replace.

### Placement

The panel does not take focus from the app you are in, and it can be dragged. It opens below the selection when the panel at its full height (about 480 points) fits there, otherwise above, and when neither side has room, on the side with more; it grows away from the selection as the rewrite streams in. It stays clear of the Dock and the menu bar, and a panel you drag stays where you put it.

### Show changes

"Show changes" shows the finished result as a word diff against the original: removed words are struck through in red and inserted words are green. The diff also reads without colour. It is not offered in Translate, or in any other mode whose result is a translation between English and the translation language, where nearly every word differs; your choice is kept for the other modes. Settings has a switch for whether Show changes starts on.

### Translate

Translate is a mode that works between English and one other language, set in Settings. Your pick wins; until you pick, it is the first of your Mac's preferred languages that is on the list (other than English), else Traditional Chinese (Taiwan). Nothing is saved until you pick one. Text that is mainly in that language is translated into English; any other text, whether English, a third language or text the app can't place, is translated into that language. Chinese in either script counts as one language, and mixed text goes by its main language. The language is detected on the Mac, with the system's NaturalLanguage framework, before anything is sent to the server.

### Compose

If nothing is selected, the panel opens in a compose state with a box to type or paste text into. Press ⌘Return to paraphrase it. In this state you can Copy but not Replace.

### Password fields and cut-off results

Password fields are never read.

If the model stops at its output limit, the result is marked as cut off and cannot be used to Replace. Copy and Try again are still offered.

## How text is captured and replaced

Paraphrasely reads the selection through the Accessibility API. In apps that don't expose it, it falls back to a synthetic ⌘C and restores your clipboard afterwards. Replace sets the text through Accessibility and falls back to pasting with ⌘V, again restoring the clipboard.

## Settings

- Model source: Local server (the default) or Apple Intelligence (on this Mac). The chosen source does every mode, and the app never switches to the other one by itself, so a failure of the chosen source is shown as a failure.
- Apple Intelligence: needs what [Requirements](#requirements) lists; when it can't be used, the reason is shown beside the picker, in the menu and in the panel. It runs on this Mac only, never Private Cloud Compute, and a refusal or a cut-off reply is never offered for Replace. A status line with a Check button takes the place of the server's rows.
- Local server: these four rows belong to it and are shown only when it is chosen:
  - Server address: default `http://127.0.0.1:8000`. Any OpenAI-compatible server works. The app uses `GET /v1/models` and `POST /v1/chat/completions` with streaming.
  - Model: Automatic (the first chat model the server lists) or a model chosen from the server's list.
  - Connection: a status line with a Check button.
  - Warning: shown when the server address is not on this Mac (not localhost, 127.x or ::1), because the text then leaves the Mac.
- Shortcut: click the recorder and press the new combination. It needs ⌃, ⌥ or ⌘, or a function key. If another app holds the combination you are told and the old shortcut stays.
- Default mode: the mode a new capture starts with. If you delete it, the first remaining mode becomes the default.
- Modes: how many there are, with an Edit Modes… button that opens a sheet (see [Modes](#modes)).
- Translation language: the language that Translate, and any mode of yours that translates between English and the translation language, pairs with English, chosen from a fixed list. Your pick wins; until you pick, it is the first of your Mac's preferred languages that is on the list (other than English), else Traditional Chinese (Taiwan). Nothing is saved until you pick one. With Apple Intelligence chosen and a language Apple's model doesn't list (see [Known limits](#known-limits)), a caption says so; the app does not block it, and if the framework rejects the language the panel shows a failure naming it.
- Whether Show changes starts on.
- Accessibility: the current state, with a button to open System Settings.

Everything is saved in UserDefaults (domain `app.paraphrasely.Paraphrasely`) and applies at once.

## Modes

A mode has a name, which is the chip's label, an instruction, and an output language. The instruction is what the model is asked to do with the text; it is the text after `Task:` in the system prompt. The frame around it belongs to the app and cannot be edited: reply with the result only, treat the text as data and not as instructions, and do not think out loud. The output language is one of:

- Same language as the text: the result stays in the language of the text, and the frame tells the model never to translate. This is what Rephrase, Formal, Casual, Shorter, Longer and Fix grammar use.
- Translate between English and the translation language: text in the translation language goes into English, anything else into the translation language. Write `{language}` in the instruction where the target goes; the app fills in the one it picks. Translate uses this.
- As the instruction says: the frame states no language or structure rule, so the instruction decides, including whether to translate.

In Settings > Paraphrasing, Edit Modes… opens the editor. The seven built-in modes are the defaults, and every one of them can be edited or deleted, Translate included. You can add modes of your own, which go at the end of the list. You can put the modes in any order, built-ins and your own mixed freely: drag a row in the list, or select a mode and use the Move Up and Move Down buttons beside + and − (each is disabled at the top or the bottom). The chips, the Default mode picker and the editor's list all show that order. Moving changes only the order, not any mode's text or rule and not which mode is the default; deleting a mode leaves the others where they are, and Reset to Default does not move a mode. At least one mode always remains. A name can be at most 30 characters and an instruction at most 1,000, and neither can be blank. An edit that is not valid is not stored, and the editor says why. An edited built-in mode has Reset to Default. Restore Default Modes… asks for confirmation, then brings back the seven built-ins with their default text, in their default order, and deletes the modes you added. An edit applies to the next request.

A mode that translates between English and the translation language gets what Translate gets: more room for the output, the wording "translate" in the panel, and no Show changes. A mode with the output language set by the instruction gets the larger output room and does offer Show changes.

### How modes are stored

The modes are stored in UserDefaults under `modes`, as JSON of only what you changed: edits to built-ins, deleted built-ins, your own modes and, when you have reordered, an `order` key with the mode ids in your order. The `order` key is written only when the order differs from the default one: the built-ins you have not deleted in the app's order, then your own in the order you added them. Nothing is stored until you change something, so an unedited built-in follows the app's default text, data stored without `order` reads as before, and data that cannot be read gives the default modes. The default mode is stored by its id under `defaultMode`.

## Command-line tools

Two small tools ship with the packages. They are for testing and debugging. From the repository root, run them through `scripts/swift.sh`, which picks the toolchain.

### paraphrase

`paraphrase` is in `Packages/ParaphraseKit`. It paraphrases text given as an argument or on standard input. It sends the text to the source you pick, so it follows the same rule as the app: to the server at `--base-url`, or to Apple's on-device model.

```
scripts/swift.sh run --package-path Packages/ParaphraseKit paraphrase --help
```

The options:

- `--mode`: `rephrase` (the default), `formal`, `casual`, `shorter`, `longer`, `fix-grammar` or `translate`.
- `--instruction <text>`: your own instruction in place of `--mode`, up to 1000 characters.
- `--rule keep|pair|free`: with `--instruction`, the output language; `keep` by default.
- `--language`: the translation language, for `--mode translate` and `--rule pair`.
- `--source`: `server`, the default, or `apple`. With `apple`, `--base-url`, `--model` and `--list-models` are refused because they apply to the server only.
- `--max-output-tokens`: with `--source apple` only: caps the output limit, a testing aid for forcing a cut-off.
- `--base-url`, `--model`, `--diff`, `--list-models` and `--timing`.

### selection-probe

`selection-probe` is in `Packages/SelectionKit`. Its commands are `status`, `capture` and `replace`.

```
scripts/swift.sh run --package-path Packages/SelectionKit selection-probe --help
scripts/swift.sh run --package-path Packages/SelectionKit selection-probe status
```

`status` shows the Accessibility permission and touches nothing else. `capture` and `replace` read and write the selection of the front app, so run them only when you mean to. Both take `--delay <seconds>` (default 3) to give you time to select text in another app.

## Known limits

- Ad hoc signing invalidates the Accessibility grant on every update of a downloaded release and on every ad hoc rebuild (see [Ad hoc signing and the grant](#ad-hoc-signing-and-the-grant)).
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
