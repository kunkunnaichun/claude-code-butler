import Foundation

/// Thin seam for storing sensitive values (API keys) outside plain JSON files.
/// M2 will provide the macOS Keychain implementation.
public protocol SecretStore: Sendable {
    func secret(forAccount account: String) throws -> String?
    func setSecret(_ secret: String, forAccount account: String) throws
    func deleteSecret(forAccount account: String) throws
}
