import Darwin
import Foundation
import Security

/// Use a verified Google binary and pass arguments directly, without shell interpolation.
enum AntigravityCLI {
    enum Failure: Error {
        case notInstalled, invalidSignature, timedOut, commandFailed, invalidOutput
    }

    static let session = "cli:" + UUID().uuidString

    static func executable() throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = [home.appending(path: ".local/bin/agy"), URL(fileURLWithPath: "/opt/homebrew/bin/agy"),
                     URL(fileURLWithPath: "/usr/local/bin/agy")]
        guard let url = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })?
            .resolvingSymlinksInPath() else { throw Failure.notInstalled }
        let rule = #"anchor apple generic and identifier "cli" and certificate leaf[subject.OU] = "EQHXZ8M8AV""#
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess else { throw Failure.invalidSignature }
        return url
    }

    static func run(_ arguments: [String], timeout: Duration = .seconds(20)) throws -> Data {
        let process = Process()
        let verified = try executable()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        let home = FileManager.default.homeDirectoryForCurrentUser
        // agy initializes workspace discovery even for "usage". It can block on a
        // Documents privacy prompt when launched from a menu extra. Deny these
        // folders to the child process, without changing any system permissions.
        let rules = #"(version 1)(allow default)(deny file-read* file-write* (subpath (param "DOC")) (subpath (param "DSK")) (subpath (param "DL")))"#
        process.arguments = ["-D", "DOC=" + home.appendingPathComponent("Documents").path,
                             "-D", "DSK=" + home.appendingPathComponent("Desktop").path,
                             "-D", "DL=" + home.appendingPathComponent("Downloads").path,
                             "-p", rules, verified.path] + arguments
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let stdout = Pipe()
        process.standardOutput = stdout
        try process.run()
        defer {
            if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        let descriptor = stdout.fileHandleForReading.fileDescriptor
        let deadline = ContinuousClock.now + timeout
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 16_384)
        while true {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timedOut }
            var item = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&item, 1, 200)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw Failure.commandFailed }
            let count = read(descriptor, &bytes, bytes.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw Failure.commandFailed }
            if count == 0 { break }
            guard data.count + count <= 1_048_576 else { throw Failure.invalidOutput }
            data.append(contentsOf: bytes.prefix(count))
        }
        while process.isRunning {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timedOut }
            usleep(10_000)
        }
        guard process.terminationStatus == 0 else { throw Failure.commandFailed }
        return data
    }
}
