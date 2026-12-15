<p align="center">
  <img src="docs/images/app-icon.png" alt="The Paraphrasely app icon" width="128">
</p>

<h1 align="center">Paraphrasely</h1>

<p align="center">Rewrite selected text in any Mac app, with a model that runs on your Mac.</p>

<p align="center">
  <a href="https://github.com/wrwrc/paraphrasely/actions/workflows/ci.yml"><img src="https://github.com/wrwrc/paraphrasely/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
</p>

Paraphrasely is a native macOS menu-bar app, written in Swift, that works like a small Grammarly for rewriting, with the model on your Mac. Select text in any app and press ⌃⌥P. A floating panel appears beside the selection and streams a rewrite. Press Return and the rewrite takes the place of your selection.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-dark.gif">
    <img src="docs/images/demo-light.gif" width="680" alt="A sentence in a document is selected and Control-Option-P is pressed; the Paraphrasely panel opens below it, streams a corrected rewrite, shows the changes, and Return puts the rewrite in place of the sentence.">
  </picture>
</p>

## Why try it

- **It works wherever you can select text.** It reads the selection through Accessibility, and in apps that don't expose it, falls back to ⌘C and ⌘V and restores your clipboard ([Known limits](docs/GUIDE.md#known-limits) has the exceptions).
- **It stays on your Mac.** The model is Apple's on-device model or a model server you run. There is no account and no analytics, and your text goes only to the model source you chose. Password fields are never read.
- **Seven modes out of the box:** Rephrase, Formal, Casual, Shorter, Longer, Fix grammar and Translate, which works between English and one of 22 languages.
- **Show changes** marks the rewrite as a word diff against your original.
- **The modes are yours.** Edit any mode's instruction, add your own, and put them in any order.
- **Nothing selected?** The panel opens a box to type or paste text into.
- **Free and open source,** under the MIT license.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-diff-dark.png">
    <img src="docs/images/panel-diff-light.png" alt="The same panel with Show changes on: removed words struck through in red and inserted words underlined in green" width="520">
  </picture>
</p>

## Try it

### What you need

- macOS 14 or later, on a Mac with Apple silicon or an Intel processor (the downloaded app is universal).
- One model source: Apple Intelligence (macOS 27 or later, on a Mac that supports it, turned on), or an OpenAI-compatible model server running on your Mac.
- Xcode 27.2 or later (Swift 6.4, tools version 6.4), only if you build from source. The Command Line Tools alone can't build it because they lack the SwiftUI macro plugin.

The [guide](docs/GUIDE.md#requirements) has the full requirements.

### Download the app

1. Download `Paraphrasely-<version>.zip` from the [latest release](https://github.com/wrwrc/paraphrasely/releases/latest).
2. Unzip it and move `Paraphrasely.app` to your Applications folder.
3. Open it. The app is not notarised, so the first time macOS blocks it. Allow it once under System Settings > Privacy & Security > Open Anyway; the [guide](docs/GUIDE.md#opening-it-the-first-time) has the full steps.

The download is signed ad hoc, so you grant Accessibility again after each update. Building from source with your own certificate avoids that; the [guide](docs/GUIDE.md#accessibility-after-each-update) explains.

### Or build it from source

```
git clone https://github.com/wrwrc/paraphrasely.git
cd paraphrasely
scripts/bundle.sh
open build/Paraphrasely.app
```

The script signs the app with the first code-signing identity in your keychain. With none, it signs ad hoc, and macOS forgets the Accessibility grant on every rebuild. The guide explains [how to avoid that](docs/GUIDE.md#ad-hoc-signing-and-the-grant). A build from source is for this Mac only.

Paraphrasely runs in the menu bar and has no Dock icon.

### Grant Accessibility

Paraphrasely needs Accessibility to read your selection and to put the rewrite back, and uses it for nothing else.

1. At first launch, an onboarding window explains what the permission is for.
2. Click its button. It shows the system prompt and opens System Settings > Privacy & Security > Accessibility.
3. Switch Paraphrasely on. You do not need to restart the app.

More in the [guide](docs/GUIDE.md#the-accessibility-permission).

### Pick a model source

Open Settings from the menu bar icon and choose a Model source.

- Apple Intelligence runs on your Mac and needs no server.
- Local server uses an OpenAI-compatible server: a program that serves a model over the same HTTP API as OpenAI's. Paraphrasely uses `GET /v1/models` and a streaming `POST /v1/chat/completions`. The default address is `http://127.0.0.1:8000`; enter your server's address in Settings if it differs. Paraphrasely does not start or manage the server.

Paraphrasely is developed and tested with [oMLX](https://github.com/jundot/omlx), a model server for Macs with Apple silicon. oMLX serves on port 8000 by default, so Paraphrasely's default address, `http://127.0.0.1:8000`, reaches it on the same Mac with nothing to change in Settings. Its README lists `GET /v1/models` and a streaming `POST /v1/chat/completions`.

Two other examples, which this project has not tested: [Ollama](https://docs.ollama.com/api/openai-compatibility) listens on `http://127.0.0.1:11434` by default, and llama.cpp's [`llama-server`](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) on `http://127.0.0.1:9931`. Both document `GET /v1/models` and a streaming `POST /v1/chat/completions` on the linked pages. Give the server a model to serve first; Settings then lists it under Model.

### Your first rewrite

1. Select some text in any app and press ⌃⌥P.
2. Wait for the rewrite to stream in, or choose another mode with the chips.
3. Press Return to Replace the selection, ⌘C to Copy, ⌘R to Try again, or Esc to close the panel.

## A quick tour

- The chips along the top of the panel are the modes. Choosing another one restarts the rewrite.
- Show changes shows the finished rewrite as a word diff. It is not offered for Translate, where nearly every word differs.
- Translate pairs English with one language, set in Settings: text mainly in that language goes into English, any other text into that language.
- Settings > Paraphrasing > Edit Modes… opens the modes editor, where you edit, add, delete and reorder modes.
- With nothing selected, the panel opens a compose box. Type or paste, press ⌘Return, then Copy.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/modes-editor-dark.png">
    <img src="docs/images/modes-editor-light.png" alt="The modes editor with a list of modes ending in a custom mode named Reply in French, add, remove and move buttons, and fields for its name, output language and instruction" width="360">
  </picture>
</p>

The [guide](docs/GUIDE.md) covers the rest.

## Privacy

- The selected text goes only to the model source you chose: the server address you configured (with the default address it never leaves the Mac), or Apple's on-device model, which runs on the Mac. It never uses Private Cloud Compute, and the server is not contacted when Apple's model is chosen.
- There are no analytics, no update checks, and no other network calls.
- The clipboard is touched only on the ⌘C and ⌘V fallback paths and by Copy, and it is restored after the fallbacks.
- Settings are stored in UserDefaults.
- Nothing is logged to disk.

## Documentation

- [Guide](docs/GUIDE.md): [Settings](docs/GUIDE.md#settings), [Modes](docs/GUIDE.md#modes), [Command-line tools](docs/GUIDE.md#command-line-tools) and [Known limits](docs/GUIDE.md#known-limits).
- [CONTRIBUTING.md](CONTRIBUTING.md): setting up, checks and tests.

## Contributing

Open an issue first for anything that changes what a user sees; small fixes can go straight to a pull request. [CONTRIBUTING.md](CONTRIBUTING.md) has the setup, the checks to run and what a pull request should hold. Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).

## License

MIT. See [LICENSE](LICENSE).
