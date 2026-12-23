import Foundation
import Synchronization

nonisolated enum CommandRunner {
    enum Failure: Error {
        case untrustedExecutable
        case timedOut
        case outputTooLarge
        case exitStatus(Int32)
    }

    static func run(
        executable: URL,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        timeout: Duration,
        maximumOutputBytes: Int
    ) async throws -> Data {
        let resolved = executable.resolvingSymlinksInPath()
        guard isTrustedExecutable(resolved) else { throw Failure.untrustedExecutable }

        let process = Process()
        process.executableURL = resolved
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        let output = Pipe()
        process.standardOutput = output

        let (terminations, terminated) = AsyncStream<Int32>.makeStream(bufferingPolicy: .bufferingNewest(1))
        process.terminationHandler = { finished in
            terminated.yield(finished.terminationStatus)
            terminated.finish()
        }

        try process.run()
        try? output.fileHandleForWriting.close()

        let handle = SpawnedProcess(process)
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            handle.terminate(reason: .timedOut)
        }

        let (data, exceededLimit) = await withTaskCancellationHandler {
            await readToEnd(output.fileHandleForReading, maximumBytes: maximumOutputBytes)
        } onCancel: {
            handle.terminate(reason: .cancelled)
        }

        if exceededLimit {
            handle.terminate(reason: .outputTooLarge)
        }

        var status: Int32 = -1
        for await exitStatus in terminations {
            status = exitStatus
        }
        watchdog.cancel()

        switch handle.terminationReason {
        case .cancelled:
            throw CancellationError()
        case .timedOut:
            throw Failure.timedOut
        case .outputTooLarge:
            throw Failure.outputTooLarge
        case .none:
            break
        }
        guard !exceededLimit, data.count <= maximumOutputBytes else { throw Failure.outputTooLarge }
        guard status == 0 else { throw Failure.exitStatus(status) }
        return data
    }

    static func isTrustedExecutable(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path(percentEncoded: false)
        var info = stat()
        guard stat(path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == getuid() || info.st_uid == 0,
              info.st_mode & (S_IWGRP | S_IWOTH) == 0 else { return false }
        return access(path, X_OK) == 0
    }

    private static func readToEnd(_ handle: FileHandle, maximumBytes: Int) async -> (Data, Bool) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                var buffer = Data()
                let chunkLimit = 16 * 1024
                var exceeded = false
                while true {
                    let chunk = (try? handle.read(upToCount: chunkLimit)) ?? Data()
                    if chunk.isEmpty { break }
                    if buffer.count + chunk.count > maximumBytes {
                        exceeded = true
                        try? handle.close()
                        break
                    }
                    buffer.append(chunk)
                }
                continuation.resume(returning: (buffer, exceeded))
            }
        }
    }
}

nonisolated private final class SpawnedProcess: Sendable {
    enum TerminationReason: Sendable {
        case none
        case timedOut
        case cancelled
        case outputTooLarge
    }

    private let state: Mutex<(process: Process?, reason: TerminationReason)>

    init(_ process: Process) {
        state = Mutex((process: process, reason: .none))
    }

    var terminationReason: TerminationReason {
        state.withLock { $0.reason }
    }

    func terminate(reason: TerminationReason) {
        let pidToKill: pid_t? = state.withLock { current in
            guard let process = current.process, process.isRunning else { return nil }
            if current.reason == .none {
                current.reason = reason
            }
            process.terminate()
            return process.processIdentifier
        }
        if let pid = pidToKill, pid > 0 {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
                let stillRunning = self.state.withLock { $0.process?.isRunning ?? false }
                if stillRunning, kill(pid, 0) == 0 {
                    _ = kill(pid, SIGKILL)
                }
            }
        }
    }
}
