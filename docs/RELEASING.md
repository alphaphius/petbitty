# Publishing Petbitty for free

The public repository and tap are `alphaphius/petbitty` and `alphaphius/homebrew-petbitty`. Public builds generate the MIT-licensed Apricot and Mint packs. Keep `PETBITTY_USE_LOCAL_ARTWORK` unset when packaging a release.

1. Update the version and build in `Resources/Info.plist` and edit `CHANGELOG.md`.
2. Run the macOS build and package checks on Apple silicon with Xcode 26 or later. Install and open the app from the mounted image using an isolated data directory.
3. Calculate SHA-256 for the versioned DMG and attach it with the checksum file to a GitHub Release. The app uses the latest release tag for update checks. State that the DMG is ad-hoc signed and may prompt for macOS approval.
4. Update the version and checksum in the tap. Download the DMG again using Homebrew and verify installation in an isolated app directory.
5. Check live Mixer output changes on connected devices before claiming compatibility for those devices.

Example tap layout: `homebrew-petbitty/Casks/petbitty.rb`.

```ruby
cask "petbitty" do
  version "0.8.1"
  sha256 "REPLACE_WITH_REAL_SHA256"
  url "https://github.com/alphaphius/petbitty/releases/download/v#{version}/Petbitty-#{version}-arm64.dmg"
  name "Petbitty"
  desc "Tiny characters for your desktop"
  homepage "https://github.com/alphaphius/petbitty"
  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64 # Remove/change only when corresponding tested artifacts exist.
  app "Petbitty.app"
end
```

Use standard GitHub-hosted runners on the public repository, with short artifact retention; avoid larger paid runners. Free hosting remains subject to GitHub's current limits and terms.
