import Foundation

struct CLIResult {
    let stdout: Data
    let stderr: String
    let exitCode: Int32
}

enum QianwenCLI {
    /// Common install locations, checked when the app was launched by launchd
    /// without the user's shell PATH.
    private static let fallbackDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/opt/local/bin",
        "/usr/bin",
        "/bin"
    ]

    static func locate() -> String? {
        let fileManager = FileManager.default
        let environment = ProcessInfo.processInfo.environment

        if let override = environment["QIANWEN_CLI"], !override.isEmpty,
           fileManager.isExecutableFile(atPath: override) {
            return override
        }

        var directories: [String] = []
        if let path = environment["PATH"] {
            directories += path.split(separator: ":").map(String.init)
        }
        directories += fallbackDirectories

        let home = fileManager.homeDirectoryForCurrentUser
        directories += [
            home.appendingPathComponent(".local/bin").path,
            home.appendingPathComponent(".npm-global/bin").path,
            home.appendingPathComponent(".volta/bin").path,
            home.appendingPathComponent(".asdf/shims").path,
            home.appendingPathComponent(".local/share/mise/shims").path,
            home.appendingPathComponent("Library/Application Support/fnm/aliases/default/bin").path
        ]

        // nvm installs each Node version under its own directory.
        let nvmVersions = home.appendingPathComponent(".nvm/versions/node")
        if let versions = try? fileManager.contentsOfDirectory(at: nvmVersions, includingPropertiesForKeys: nil) {
            directories += versions.map { $0.appendingPathComponent("bin").path }
        }

        for directory in directories {
            let candidate = (directory as NSString).appendingPathComponent("qianwen")
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    static func run(_ arguments: [String], timeout: TimeInterval = 45) async throws -> CLIResult {
        guard let executable = locate() else { throw FetchError.cliNotFound }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CLIResult, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                var environment = ProcessInfo.processInfo.environment
                let basePath = fallbackDirectories.joined(separator: ":")
                environment["PATH"] = basePath + ":" + (environment["PATH"] ?? "")
                process.environment = environment

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice

                let timedOut = LockedFlag()
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: FetchError.cliFailed(error.localizedDescription))
                    return
                }

                let timer = DispatchWorkItem {
                    if process.isRunning {
                        timedOut.set()
                        process.terminate()
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timer)

                var stdoutData = Data()
                var stderrData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                group.wait()
                process.waitUntilExit()
                timer.cancel()

                if timedOut.isSet {
                    continuation.resume(throwing: FetchError.timeout)
                    return
                }

                continuation.resume(returning: CLIResult(
                    stdout: stdoutData,
                    stderr: String(decoding: stderrData, as: UTF8.self),
                    exitCode: process.terminationStatus
                ))
            }
        }
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

extension FetchError {
    static func from(result: CLIResult) -> FetchError {
        if result.exitCode == 2 { return .notLoggedIn }

        if let object = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any] {
            if let error = object["error"] as? [String: Any], let message = error["message"] as? String {
                return .cliFailed(message)
            }
            if let message = object["message"] as? String {
                return .cliFailed(message)
            }
        }

        let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !stderr.isEmpty { return .cliFailed(stderr) }
        return .cliFailed("命令退出码 \(result.exitCode)")
    }
}
