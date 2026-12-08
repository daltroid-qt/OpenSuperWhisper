import Foundation

/// Runs a user command on each dictation before it is pasted, like Voxtype's
/// [output.post_process]. The transcript is the command's stdin and its stdout
/// is pasted. The command runs with /bin/zsh -c, so ~ and quotes work. Set it with:
///
///   defaults write ru.starmel.OpenSuperWhisper postProcessCommand \
///     '/opt/homebrew/bin/python3 ~/.local/bin/betterprompts.py'
///
/// Exit 0 with empty stdout pastes nothing (the command dropped the take).
/// A launch error, a non-zero exit or a timeout pastes the original transcript.
/// The saved recording always keeps the original transcript.
enum PostProcessCommand {
    static let defaultTimeout: TimeInterval = 90

    static func apply(to text: String) async -> String {
        let command = AppPreferences.shared.postProcessCommand
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return text }
        let timeout = AppPreferences.shared.postProcessTimeout > 0
            ? AppPreferences.shared.postProcessTimeout : defaultTimeout
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: run(command, input: text, timeout: timeout) ?? text)
            }
        }
    }

    /// Returns the command's stdout when it exits 0, otherwise nil. Blocks.
    /// stdin and stdout are temp files, not pipes: a large output cannot stall
    /// the command, and a command that exits early cannot raise SIGPIPE here.
    static func run(_ command: String, input: String, timeout: TimeInterval) -> String? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("osw-postprocess-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        } catch {
            return nil
        }
        defer { try? fm.removeItem(at: dir) }
        let inURL = dir.appendingPathComponent("in.txt")
        let outURL = dir.appendingPathComponent("out.txt")
        guard (try? Data(input.utf8).write(to: inURL)) != nil,
              fm.createFile(atPath: outURL.path, contents: nil),
              let inHandle = try? FileHandle(forReadingFrom: inURL),
              let outHandle = try? FileHandle(forWritingTo: outURL) else {
            return nil
        }
        defer {
            try? inHandle.close()
            try? outHandle.close()
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        process.standardInput = inHandle
        process.standardOutput = outHandle
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            print("Post-process command failed to start: \(error)")
            return nil
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = finished.wait(timeout: .now() + 2)
            print("Post-process command timed out after \(Int(timeout))s")
            return nil
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            print("Post-process command exited with status \(process.terminationStatus)")
            return nil
        }
        guard let data = try? Data(contentsOf: outURL) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
