import Foundation

public struct TerminalSessionInfo: Identifiable, Sendable, Equatable {
    public let id: String
    public let loginPID: Int32
    public let ttyDevice: String
    public let toolTitle: String
    public let workingDirectory: String?

    public init(
        id: String? = nil,
        loginPID: Int32,
        ttyDevice: String,
        toolTitle: String,
        workingDirectory: String?
    ) {
        self.id = id ?? "\(loginPID):\(ttyDevice)"
        self.loginPID = loginPID
        self.ttyDevice = ttyDevice
        self.toolTitle = toolTitle
        self.workingDirectory = workingDirectory
    }
}

public struct TerminalLaunchRequest: Sendable, Equatable {
    public let executablePath: String
    public let environment: [String: String]
    public let arguments: [String]
    public let workingDirectory: String?

    public init(
        executablePath: String,
        environment: [String: String] = [:],
        arguments: [String] = [],
        workingDirectory: String? = nil
    ) {
        self.executablePath = executablePath
        self.environment = environment
        self.arguments = arguments
        self.workingDirectory = workingDirectory
    }
}

/// Decouples business views from specific terminals (Terminal.app first, iTerm2/Ghostty later).
public protocol TerminalAdapter: Sendable {
    var adapterID: String { get }
    var displayName: String { get }

    func isInstalled() -> Bool
    func discoverSessions() async -> [TerminalSessionInfo]
    func focusSession(_ session: TerminalSessionInfo) async -> Bool
    func launch(_ request: TerminalLaunchRequest) async -> Bool
}
