import Foundation

/// Read release metadata through an existing GitHub CLI session only for this app's repository.
/// Authentication stays in gh. No token is read by the app or passed in command arguments.
public struct GitHubReleaseClient: HTTPClient {
    public init() {}

    public func send(_ request: URLRequest) async throws -> HTTPResponseData {
        let response = try await URLSessionHTTPClient().send(request)
        guard [404, 403].contains(response.statusCode),
              let repo = AppConfig.current.update.githubRepository,
              request.url?.absoluteString == "https://api.github.com/repos/\(repo)/releases/latest",
              let executable = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]
                .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { return response }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let output = Pipe()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = ["api", "--hostname", "github.com", "repos/\(repo)/releases/latest"]
                process.standardInput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                process.standardOutput = output
                do {
                    try process.run()
                    DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
                        if process.isRunning { process.terminate() }
                    }
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    continuation.resume(returning: process.terminationStatus == 0
                        ? HTTPResponseData(statusCode: 200, body: data) : response)
                } catch {
                    continuation.resume(returning: response)
                }
            }
        }
    }
}
