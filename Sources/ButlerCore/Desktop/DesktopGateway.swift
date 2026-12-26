import Foundation
import Security

public struct DesktopIssue: LocalizedError, Sendable {
    public let message: String
    public let rollbackIncomplete: Bool
    public init(_ message: String, rollbackIncomplete: Bool = false) {
        self.message = message
        self.rollbackIncomplete = rollbackIncomplete
    }
    public var errorDescription: String? { message }
}

/// A direct gateway uses Claude's native API protocol. Never invent model aliases.
public struct DesktopGateway: Sendable {
    public let url: String
    public let models: [String]
    public let scheme: String
    let secret: String

    public init(_ credentials: RouteCredentials, models candidates: [String]) throws {
        guard let u = URLComponents(string: credentials.baseURL),
              u.scheme?.lowercased() == "https", let host = u.host, !host.isEmpty,
              u.user == nil, u.password == nil, u.query == nil, u.fragment == nil else {
            throw DesktopIssue(L("仅支持不含登录信息的 HTTPS 网关", "Use an HTTPS gateway URL without embedded credentials."))
        }
        let bearer = credentials.authToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = bearer.isEmpty ? credentials.primarySecret : bearer
        guard !key.isEmpty, !key.contains(where: { $0.isWhitespace }), !key.hasPrefix("{") else {
            throw DesktopIssue(L("缺少可用的网关凭据", "Missing gateway credentials."))
        }
        url = credentials.baseURL
        scheme = bearer.isEmpty ? "x-api-key" : "bearer"
        secret = key
        var names = [String]()
        for model in candidates {
            let name = ModelCatalog.strippingContextSuffix(model)
            guard name.range(of: #"^(anthropic\.)?claude-(sonnet|haiku|opus|fable)-[a-zA-Z0-9][a-zA-Z0-9._:-]*$"#,
                             options: .regularExpression) != nil, !names.contains(name) else { continue }
            names.append(name)
            if names.count == 200 { break }
        }
        guard !names.isEmpty else { throw DesktopIssue(L("未找到可直连的 Claude 模型，请校验线路或使用终端", "No compatible Claude model. Check routes or use Terminal.")) }
        models = names
    }

    func profile(helper: String) -> [String: Any] {
        ["inferenceProvider": "gateway", "inferenceGatewayBaseUrl": url,
         "inferenceGatewayAuthScheme": scheme, "inferenceModels": models,
         "inferenceCredentialKind": "helper-script", "inferenceCredentialHelper": helper,
         "inferenceCredentialHelperArgs": ["--desktop-credential"]]
    }
}

public enum DesktopHelper {
    // Only a directly spawning, Apple-validated Claude Desktop may request the active credential.
    public static func isClaude(_ pid: pid_t) -> Bool {
        guard pid > 1 else { return false }
        let query = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        var code: SecCode?
        var requirement: SecRequirement?
        let requirementText = #"anchor apple generic and certificate leaf[subject.OU] = "Q6L2SF6YDW" and identifier "com.anthropic.claudefordesktop""#
        let flags = SecCSFlags(rawValue: 0)
        guard SecCodeCopyGuestWithAttributes(nil, query, flags, &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirementText as CFString, flags, &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    public static func serve() -> Never {
        guard isatty(STDOUT_FILENO) == 0, isClaude(getppid()),
              let token = try? DesktopProfiles().activeToken() else { exit(1) }
        FileHandle.standardOutput.write(Data(token.utf8))
        exit(0)
    }
}
