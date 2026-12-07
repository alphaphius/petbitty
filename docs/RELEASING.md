# Publishing Petbitty for free

No release is published by the local build scripts. Before publishing:

1. Confirm the code license and rights to distribute every character asset.
2. Create a public `petbitty` GitHub repository and a public `homebrew-petbitty` repository under the chosen account. Replace all `OWNER` examples with the real account.
3. Run the core checks and build on macOS 14+ for each architecture to be supported. Label the release architecture correctly. Do not advertise Intel support until tested on Intel.
4. Create `.app` and `.dmg`, verify their local signatures, calculate SHA-256, and attach versioned artifacts to a GitHub Release with release notes. Document that ad-hoc signing is not notarization.
5. Publish the custom tap cask below using the actual version, architecture-specific URL and checksum. Keep macOS security checks enabled.
6. Set the app's default GitHub update repository to the real public repository before publishing. The initial checker opens the release page; unattended installation is not shipped.
7. Host an optional website/appcast on GitHub Pages using the free github.io address. No custom domain or paid server is required.

Example tap layout: `homebrew-petbitty/Casks/petbitty.rb`.

```ruby
cask "petbitty" do
  version "0.1.0"
  sha256 "REPLACE_WITH_REAL_SHA256"
  url "https://github.com/OWNER/petbitty/releases/download/v#{version}/Petbitty-arm64.dmg"
  name "Petbitty"
  desc "Tiny characters for your desktop"
  homepage "https://github.com/OWNER/petbitty"
  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64 # Remove/change only when corresponding tested artifacts exist.
  app "Petbitty.app"
end
```

Use standard GitHub-hosted runners on the public repository, with short artifact retention; avoid larger paid runners. Free hosting remains subject to GitHub's current limits and terms.
