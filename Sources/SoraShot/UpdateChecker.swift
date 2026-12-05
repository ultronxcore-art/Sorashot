import AppKit
import Foundation

@MainActor
enum UpdateChecker {
    private static let repo = "ultronxcore-art/Sorashot"
    private static let lastCheckKey = "SoraShotLastUpdateCheck"
    private static let skippedVersionKey = "SoraShotSkippedVersion"
    private static let checkInterval: TimeInterval = 86_400

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
    }

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    nonisolated static func isNewerVersion(_ remote: String, than local: String) -> Bool {
        let parse: (String) -> [Int] = { raw in
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .drop(while: { $0 == "v" || $0 == "V" })
                .split(separator: "-", maxSplits: 1)
                .first
                .map(String.init) ?? ""
            return cleaned.split(separator: ".").map { Int($0) ?? 0 }
        }
        let r = parse(remote)
        let l = parse(local)
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    static func checkForUpdates(manual: Bool) async {
        let defaults = UserDefaults.standard
        if !manual {
            let last = defaults.double(forKey: lastCheckKey)
            if Date().timeIntervalSince1970 - last < checkInterval {
                return
            }
        }

        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SoraShot/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }

            if http.statusCode == 404 {
                defaults.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
                if manual {
                    showUpToDateAlert()
                }
                return
            }

            guard http.statusCode == 200 else {
                if manual {
                    showErrorAlert("HTTP \(http.statusCode)")
                }
                return
            }

            defaults.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)

            if isNewerVersion(release.tag_name, than: currentVersion) {
                if !manual && defaults.string(forKey: skippedVersionKey) == release.tag_name {
                    return
                }
                showUpdateAvailableAlert(release: release, manual: manual)
            } else if manual {
                showUpToDateAlert()
            }
        } catch {
            if manual {
                showErrorAlert(error.localizedDescription)
            }
        }
    }

    private static func showUpdateAvailableAlert(release: GitHubRelease, manual: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.updateAvailableTitle
        alert.informativeText = L10n.updateAvailableMessage(new: release.tag_name, current: currentVersion)
        alert.addButton(withTitle: L10n.downloadUpdate)
        alert.addButton(withTitle: L10n.later)
        if !manual {
            alert.addButton(withTitle: L10n.skipVersion)
        }

        let response = alert.runModal()
        if response == .alertFirstButtonReturn, let url = URL(string: release.html_url) {
            NSWorkspace.shared.open(url)
        } else if !manual && response == .alertThirdButtonReturn {
            UserDefaults.standard.set(release.tag_name, forKey: skippedVersionKey)
        }
    }

    private static func showUpToDateAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.upToDateTitle
        alert.informativeText = L10n.upToDateMessage(current: currentVersion)
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private static func showErrorAlert(_ detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.updateCheckFailedTitle
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
