import AppKit

extension AppState {
    func checkForUpdates() async {
        guard !checkingUpdate else { return }
        let configured = preferences.githubRepository.trimmingCharacters(in: .whitespacesAndNewlines)
        let repository = configured.isEmpty ? Preferences.defaultGitHubRepository : configured
        let parts = repository.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) } }) else {
            updateStatus = "Enter the publisher's GitHub owner/repository first."
            return
        }
        checkingUpdate = true
        updateStatus = "Checking GitHub Releases…"
        updateURL = nil
        defer { checkingUpdate = false }
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Petbitty", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                updateStatus = "No published release found, or GitHub is unavailable. Try again later."
                return
            }
            struct Release: Decodable { var tag_name: String; var html_url: URL }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
            let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
            if version.compare(current, options: .numeric) == .orderedDescending {
                updateStatus = "Petbitty \(version) is available. Download the release to update."
                if release.html_url.scheme == "https", release.html_url.host == "github.com" { updateURL = release.html_url }
            } else { updateStatus = "You're up to date. Petbitty \(current)." }
        } catch { updateStatus = "Could not check for updates: \(error.localizedDescription)" }
    }
}
