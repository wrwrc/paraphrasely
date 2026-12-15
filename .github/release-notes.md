## Installing

`Paraphrasely-<version>.zip` holds `Paraphrasely.app`, built from this tag's source by GitHub Actions. The `.sha256` file beside it lets you check the download: put both in one folder and run `shasum -a 256 -c Paraphrasely-<version>.zip.sha256`.

### What it needs

- macOS 14 or later.
- A Mac with Apple silicon or an Intel processor: the app is universal.
- One model source: an OpenAI-compatible model server running on your Mac, or Apple Intelligence (macOS 27 or later, on a Mac that supports it, turned on).

### Opening it the first time

This app is not notarised by Apple. It is signed ad hoc rather than with a Developer ID certificate, because a Developer ID and notarisation need a paid Apple Developer Program membership. So the first time you open it, macOS warns that it cannot check the app, and you have to allow it once:

1. Unzip the download and move `Paraphrasely.app` to your Applications folder.
2. Open it. macOS shows a warning and does not open it. Close the warning.
3. Choose Apple menu > System Settings, then click Privacy & Security in the sidebar. (You may need to scroll down.)
4. Go to Security, then click Open Anyway. The button is there for about an hour after you tried to open the app.
5. Enter your login password, then click OK.

From then on it opens like any other app. These steps come from Apple's guide, [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

### Accessibility after each update

Paraphrasely needs the Accessibility permission to read your selection and put the rewrite back; at first launch an onboarding window walks you through it. macOS ties that permission to the app's signature, and an ad hoc signature changes with every build. So after you install a new version, the old grant stops working even though Paraphrasely still appears switched on in the list. To grant it again:

1. Open System Settings > Privacy & Security > Accessibility.
2. Select Paraphrasely and remove it with the minus button.
3. Open the new Paraphrasely and use the onboarding button again.

Building Paraphrasely from source and signing it with a certificate of your own avoids this: the grant then survives updates. The guide's section [Building and signing](https://github.com/wrwrc/paraphrasely/blob/main/docs/GUIDE.md#building-and-signing) shows how.
