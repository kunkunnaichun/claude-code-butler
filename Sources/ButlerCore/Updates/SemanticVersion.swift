import Foundation

/// Minimal Semantic Versioning parser/comparator supporting `v1.2.3` and pre-release tags.
public struct SemanticVersion: Sendable, Equatable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public var description: String {
        let core = "\(major).\(minor).\(patch)"
        return prerelease.isEmpty ? core : "\(core)-\(prerelease.joined(separator: "."))"
    }

    public init(major: Int, minor: Int, patch: Int, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }

        // Strip build metadata (+...)
        let withoutBuild = trimmed.split(separator: "+", maxSplits: 1).first.map(String.init) ?? trimmed
        let parts = withoutBuild.split(separator: "-", maxSplits: 1).map(String.init)
        let coreTokens = parts[0].split(separator: ".")
        guard (1...3).contains(coreTokens.count),
              let major = Int(coreTokens[0]), major >= 0 else {
            return nil
        }
        let minor = coreTokens.count >= 2 ? Int(coreTokens[1]) : 0
        let patch = coreTokens.count >= 3 ? Int(coreTokens[2]) : 0
        guard let minor, minor >= 0, let patch, patch >= 0 else {
            return nil
        }

        let prerelease: [String]
        if parts.count == 2 && !parts[1].isEmpty {
            prerelease = parts[1].split(separator: ".").map(String.init)
        } else {
            prerelease = []
        }
        self.init(major: major, minor: minor, patch: patch, prerelease: prerelease)
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }

        let count = min(lhs.prerelease.count, rhs.prerelease.count)
        for index in 0..<count {
            let a = lhs.prerelease[index]
            let b = rhs.prerelease[index]
            if a == b { continue }
            switch (Int(a), Int(b)) {
            case (let na?, let nb?): return na < nb
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a < b
            }
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}
