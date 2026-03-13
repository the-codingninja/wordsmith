// Sources/Wordsmith/Utilities/DebugLog.swift
import Foundation

enum DebugLog {
    private static let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("wordsmith-debug.log")

    static func log(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let line = "[\(timestamp)] \(message)\n"
        print(line, terminator: "")
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logURL.path) {
                if let handle = try? FileHandle(forWritingTo: logURL) {
                    handle.seekToEndOfFile()
                    handle.write(data)
                    handle.closeFile()
                }
            } else {
                try? data.write(to: logURL)
            }
        }
    }

    static var logPath: String { logURL.path }
}
