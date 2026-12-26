import Foundation
import CryptoKit

public struct DesktopStatus: Sendable {
    public let usesGateway: Bool
    public let title: String
    public let canRestore: Bool
    public let routeID: String?
    public let needsRepair: Bool
}

public enum DesktopAction: Sendable {
    case route(DesktopGateway, id: String, name: String)
    case official
    case restore
}

/// Only back up the fields we own. Other profiles, MCP, and preferences stay in place.
public struct DesktopProfiles: Sendable {
    typealias Object = [String: Any]
    struct State: Codable {
        var id: String
        var normal: String?
        var third: String?
        var selected: String?
        var hadEntries: Bool = false
        var hadMeta: Bool = false
        var hadNormal: Bool = false
        var hadThird: Bool = false
        var route: String?
        var account: String?
        var profileHash: String?
    }
    private let support: URL
    private let secrets: any SecretStore
    private let helper: String
    private var normal: URL { support.appendingPathComponent("Claude/claude_desktop_config.json") }
    private var third: URL { support.appendingPathComponent("Claude-3p/claude_desktop_config.json") }
    private var library: URL { support.appendingPathComponent("Claude-3p/configLibrary") }
    private var meta: URL { library.appendingPathComponent("_meta.json") }
    var stateURL: URL { support.appendingPathComponent(AppConfig.current.bundleIdentifier + "/desktop-state.json") }
    private func profile(_ id: String) -> URL { library.appendingPathComponent(id + ".json") }

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                secrets: any SecretStore = KeychainSecretStore(service: AppConfig.current.bundleIdentifier + ".desktop"),
                helper: String = Bundle.main.executableURL?.path ?? "") {
        support = home.appendingPathComponent("Library/Application Support")
        self.secrets = secrets
        self.helper = helper
    }

    private func read(_ file: URL) throws -> Data? {
        let fm = FileManager.default
        var node = file
        while node.path != support.path && node.path != "/" {
            if (try? fm.destinationOfSymbolicLink(atPath: node.path)) != nil {
                throw DesktopIssue(L("配置使用了符号链接，请先检查目录", "Check the configuration directory for symbolic links."))
            }
            node.deleteLastPathComponent()
        }
        guard fm.fileExists(atPath: file.path) else { return nil }
        return try Data(contentsOf: file)
    }

    private func json(_ data: Data?) throws -> Object {
        guard let data else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: data) as? Object else {
            throw DesktopIssue(L("配置格式异常，已停止写入", "Invalid configuration. Nothing was written."))
        }
        return object
    }

    private func encode(_ object: Object) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
    }

    private func digest(_ object: Object) throws -> String {
        // Desktop can add non-connection preferences after the first launch.
        let connection = object.filter { $0.key.hasPrefix("inference") }
        return Data(SHA256.hash(data: try encode(connection))).base64EncodedString()
    }

    private func load(_ data: Data?) throws -> State? {
        guard let data else { return nil }
        let state = try JSONDecoder().decode(State.self, from: data)
        guard UUID(uuidString: state.id) != nil,
              state.account.map({ UUID(uuidString: $0) != nil }) ?? true else {
            throw DesktopIssue(L("备份记录异常", "Invalid backup record."))
        }
        return state
    }

    public func status() throws -> DesktopStatus {
        let state = try load(read(stateURL))
        let mode = try json(read(normal))["deploymentMode"] as? String
        let metadata = try json(read(meta))
        let selected = metadata["appliedId"] as? String
        let entries = metadata["entries"] as? [Object] ?? []
        let name = entries.first { $0["id"] as? String == selected }?["name"] as? String
        let ours = mode == "3p" && state != nil && state?.id == selected
        let repair = ours && (try? validatedProfile()) == nil
        return DesktopStatus(usesGateway: mode == "3p", title: mode == "3p" ? (name ?? L("第三方配置", "Third-party profile")) : L("官方登录", "Official account"),
                             canRestore: state != nil, routeID: ours ? state?.route : nil, needsRepair: repair)
    }

    private func validatedProfile() throws -> State {
        guard let state = try load(read(stateURL)), state.account != nil,
              try json(read(normal))["deploymentMode"] as? String == "3p",
              try json(read(third))["deploymentMode"] as? String == "3p",
              try json(read(meta))["appliedId"] as? String == state.id else {
            throw DesktopIssue(L("管家线路未启用", "Butler route inactive"))
        }
        let object = try json(read(profile(state.id)))
        guard object["inferenceCredentialHelper"] as? String == helper,
              try digest(object) == state.profileHash else { throw DesktopIssue(L("配置有变化，请重新应用", "Configuration changed. Apply it again.")) }
        return state
    }

    func activeToken() throws -> String? {
        let state = try validatedProfile()
        guard let account = state.account, let hash = state.profileHash,
              let value = try secrets.secret(forAccount: account), value.hasPrefix(hash + ":") else { return nil }
        return String(value.dropFirst(hash.count + 1))
    }

    private func write(_ data: Data?, to url: URL) throws {
        let fm = FileManager.default
        guard let data else {
            if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            return
        }
        let dir = url.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = dir.appendingPathComponent(".butler-" + UUID().uuidString)
        guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw DesktopIssue(L("无法创建临时配置", "Could not create temporary configuration."))
        }
        defer { try? fm.removeItem(at: temp) }
        guard rename(temp.path, url.path) == 0 else { throw DesktopIssue(L("无法保存配置", "Could not save configuration.")) }
    }

    public func apply(_ action: DesktopAction) throws {
        let lock = open(support.path, O_RDONLY | O_CLOEXEC)
        guard lock >= 0 else { throw DesktopIssue(L("无法访问应用支持目录", "Cannot access Application Support.")) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw DesktopIssue(L("配置正在更新", "Updating configuration")) }
        let oldNormal = try read(normal), oldThird = try read(third), oldMeta = try read(meta)
        let oldState = try read(stateURL)
        var first = try json(oldNormal), second = try json(oldThird), index = try json(oldMeta)
        guard index["entries"] == nil || index["entries"] is [Object],
              index["appliedId"] == nil || index["appliedId"] is String,
              [first,second].allSatisfy({ $0["deploymentMode"] == nil || ["1p","3p"].contains($0["deploymentMode"] as? String ?? "") })
        else { throw DesktopIssue(L("当前桌面配置格式不兼容，未作修改", "Incompatible desktop configuration. No changes made.")) }
        let original = try load(oldState)
        var state = original ?? State(id: UUID().uuidString.lowercased(),
            normal: first["deploymentMode"] as? String, third: second["deploymentMode"] as? String,
            selected: index["appliedId"] as? String, hadEntries: index["entries"] != nil,
            hadMeta: oldMeta != nil, hadNormal: oldNormal != nil, hadThird: oldThird != nil)
        let file = profile(state.id)
        let oldProfile = try read(file)
        let priorDoc = try json(oldProfile)
        let custom = priorDoc.filter { !$0.key.hasPrefix("inference") }
        var preserveProfile = false
        if oldProfile != nil && (original?.profileHash != nil || custom.count != priorDoc.count) {
            if try digest(priorDoc) != original?.profileHash {
                guard case .restore = action else { throw DesktopIssue(L("管家配置已被外部修改，已停止覆盖", "External changes detected. Overwrite stopped.")) }
                preserveProfile = true
            }
        }
        var entries = index["entries"] as? [Object] ?? []
        entries.removeAll { $0["id"] as? String == state.id }
        var outProfile: Data? = custom.isEmpty ? nil : try encode(custom)
        var credential: String?
        var restore = false
        state.account = nil
        state.route = nil
        state.profileHash = nil
        switch action {
        case let .route(gateway, id, name):
            guard helper.hasPrefix("/"), !helper.contains("/AppTranslocation/") else {
                throw DesktopIssue(L("请先将管家安装到固定目录", "Install Butler in a permanent location first."))
            }
            let document = custom.merging(gateway.profile(helper: helper)) { _, new in new }
            let hash = try digest(document)
            state.profileHash = hash
            state.account = UUID().uuidString
            state.route = id
            credential = hash + ":" + gateway.secret
            outProfile = try encode(document)
            first["deploymentMode"] = "3p"
            second["deploymentMode"] = "3p"
            entries.append(["id": state.id, "name": "管家 · " + name])
            index["appliedId"] = state.id
        case .official, .restore:
            if case .restore = action {
                guard original != nil else { throw DesktopIssue(L("没有原配置可恢复", "No previous profile to restore.")) }
                restore = true
            }
            first["deploymentMode"] = restore ? state.normal : "1p"
            second["deploymentMode"] = restore ? state.third : "1p"
            if restore || index["appliedId"] as? String == state.id {
                if let previous = state.selected, !entries.contains(where: { $0["id"] as? String == previous }) {
                    throw DesktopIssue(L("原桌面配置已被移除，请在 Claude 中重新选择", "Original profile removed. Select another in Claude."))
                }
                index["appliedId"] = state.selected
            }
        }
        if !entries.isEmpty || state.hadEntries { index["entries"] = entries }
        else { index.removeValue(forKey: "entries") }
        typealias Change = (file: URL, before: Data?, after: Data?)
        let changes: [Change] = [
            (stateURL, oldState, restore ? nil : try JSONEncoder().encode(state)),
            (file, oldProfile, preserveProfile ? oldProfile : outProfile),
            (meta, oldMeta, index.isEmpty && !state.hadMeta ? nil : try encode(index)),
            (third, oldThird, second.isEmpty && !state.hadThird ? nil : try encode(second)),
            (normal, oldNormal, first.isEmpty && !state.hadNormal ? nil : try encode(first))
        ]
        var done = [Change]()
        if let account = state.account, let credential { try secrets.setSecret(credential, forAccount: account) }
        do {
            for change in changes where change.before != change.after {
                guard try read(change.file) == change.before else { throw DesktopIssue(L("配置已变化，请刷新后重试", "Configuration changed. Refresh and retry.")) }
                try write(change.after, to: change.file)
                done.append(change)
            }
        } catch {
            var failed = false
            for change in done.reversed() {
                do { try write(change.before, to: change.file) } catch { failed = true }
            }
            if let account = state.account { try? secrets.deleteSecret(forAccount: account) }
            if failed { throw DesktopIssue(L("回滚未完成，请保持 Claude 关闭并检查配置", "Rollback incomplete. Keep Claude closed and check your configuration."), rollbackIncomplete: true) }
            throw error
        }
        if let account = original?.account {
            do { try secrets.deleteSecret(forAccount: account) }
            catch { throw DesktopIssue(L("已切换配置，但未能清理旧的桌面钥匙串条目", "Switched profiles but could not remove old Keychain entries.")) }
        }
    }
}
