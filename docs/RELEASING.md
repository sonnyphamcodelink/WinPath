# Releasing WinPath (Direct / Homebrew Cask & Mac App Store)

This guide covers building signed, Apple-notarized Direct releases for GitHub Releases and Homebrew Cask, as well as local Mac App Store archiving.

## 1. One-Time Local Setup

### A. Mac App Store Local Signing (Optional)
Public builds default to ad-hoc signing so anyone can fork and build without an Apple Developer account. To enable automatic signing for `make archive-appstore` and `make export-appstore` on your own Mac:

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
cp Sources/Resources/ExportOptions-AppStore.plist.example Sources/Resources/ExportOptions-AppStore.plist
cp Sources/Resources/ExportOptions-AppStore-Upload.plist.example Sources/Resources/ExportOptions-AppStore-Upload.plist
```

Edit those gitignored files and replace `YOUR_TEAM_ID` with your Apple Developer Team ID.

### B. Developer ID Application + Apple Notarization (for GitHub Releases & Homebrew)
1. Ensure a **Developer ID Application** certificate is installed in your login Keychain:
   ```bash
   security find-identity -v -p codesigning
   ```
2. Store an App Store Connect notary profile in your Keychain (using an Apple ID + App-Specific Password, or an App Store Connect API Key):
   ```bash
   xcrun notarytool store-credentials "winpath-notary" \
     --apple-id "your@email.com" \
     --team-id "YOUR_TEAM_ID" \
     --password "xxxx-xxxx-xxxx-xxxx"
   ```
3. Create a gitignored `.env.release.local` file in the repository root:
   ```bash
   DEVELOPER_ID_IDENTITY="Developer ID Application: Your Name (YOUR_TEAM_ID)"
   NOTARY_PROFILE="winpath-notary"
   # Optional: local clone of https://github.com/sonnyphamcodelink/homebrew-tap
   HOMEBREW_TAP_DIR="../homebrew-tap"
   ```

### C. Create the Homebrew Tap Repository (One-Time)
Create a public GitHub repository named **`homebrew-tap`** under your GitHub account (`sonnyphamcodelink/homebrew-tap`) containing a `Casks/` directory:

```bash
gh repo create sonnyphamcodelink/homebrew-tap --public --clone
```

Once `Casks/winpath.rb` is pushed to that repository, users can install WinPath with:

```bash
brew tap sonnyphamcodelink/tap
brew install --cask winpath
# or in one command:
brew install --cask sonnyphamcodelink/tap/winpath
```

## 2. Cutting a Direct Release

1. Update `MARKETING_VERSION` (and `CURRENT_PROJECT_VERSION`) in `project.yml`, commit, and push to `main`.
2. Build, Developer ID sign, package `.dmg`, notarize, staple, compute `sha256`, and render `Casks/winpath.rb`:
   ```bash
   make release-direct
   ```
   To also upload the `.dmg` to GitHub Releases in the same command:
   ```bash
   make release-direct RELEASE_ARGS="--publish"
   ```
3. Push the updated `Casks/winpath.rb` to `sonnyphamcodelink/homebrew-tap`:
   ```bash
   cp .build/release/Casks/winpath.rb ../homebrew-tap/Casks/winpath.rb
   cd ../homebrew-tap
   git add Casks/winpath.rb
   git commit -m "winpath <version>"
   git push origin main
   ```

## 3. Cutting a Mac App Store Build

With `Config/Local.xcconfig` and `Sources/Resources/ExportOptions-AppStore.plist` configured locally:

```bash
make archive-appstore
make export-appstore
```
