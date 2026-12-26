import Foundation
import ButlerCore

enum ReleaseChecks {
    @MainActor static func run(_ args: [String]) throws -> Bool {
        switch args.dropFirst().first {
        case "--record-quota":
            let input = FileHandle.standardInput.readDataToEndOfFile()
            try QuotaSnapshot.record(input, paths: StoragePaths())
        case "--check-first-run":
            let fm = FileManager.default
            let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: home, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: home) }
            let paths = StoragePaths(homeDirectory: home)
            try paths.ensureDirectories()
            let vm = ButlerViewModel(storagePaths: paths)
            guard let url = Bundle.main.url(forResource: "default-models", withExtension: "json"),
                  vm.modelCatalog == (try ModelCatalog.load(from: url)),
                  !vm.modelCatalog.families.isEmpty,
                  vm.routeDiscovery.loadRoutes().isEmpty,
                  vm.preferences.selectedFamily == "auto",
                  vm.preferences.panelAppearance == .liquid,
                  !fm.fileExists(atPath: paths.routesFileURL.path),
                  Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String == vm.config.shortVersion,
                  Bundle.main.infoDictionary?["CFBundleVersion"] as? String == vm.config.buildNumber
            else { exit(1) }
            print("Clean home OK: bundled models, automatic selection, no routes")
        case "--verify-release":
            guard args.count == 3, let key = AppConfig.current.update.ed25519PublicKeyBase64 else { exit(64) }
            let zip = URL(fileURLWithPath: args[2])
            do {
                let data = try Data(contentsOf: zip)
                let text = try String(contentsOf: zip.appendingPathExtension("sha256"), encoding: .utf8)
                guard let hash = ReleaseVerifier.parseChecksum(in: text, matchingFileName: zip.lastPathComponent)
                else { throw ReleaseVerificationError.checksumMismatch }
                try ReleaseVerifier.verifySHA256(archiveData: data, expectedHex: hash)
                try ReleaseVerifier.verifyEd25519(archiveData: data,
                    signatureData: Data(contentsOf: zip.appendingPathExtension("sig")), publicKeyBase64: key)
                print("SHA-256 + Ed25519 OK")
            } catch {
                print("Verification failed: \(error)")
                exit(1)
            }
        default: return false
        }
        return true
    }
}
