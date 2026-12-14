// The log and standard error: where a message that ends the run goes, whichever view it ends in.

import Foundation
import Testing
@testable import towercollect

extension SharedStateTests {
@Suite struct OutputTests {
    /// The file standard error writes to, by device and inode.
    private func standardErrorFile() -> (dev: Int32, ino: UInt64) {
        var info = stat()
        fstat(STDERR_FILENO, &info)
        return (info.st_dev, info.st_ino)
    }

    /// Under the dashboard, standard error goes to capture.log. A run that turns to the plain log
    /// (no dashboard program, or one that stopped) has it back: a failure was written to the log
    /// alone, and the terminal said nothing.
    @Test func thePlainLogHasStandardErrorBack() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let was = outputView
        defer { outputView = was; restoreStandardError() }
        let before = standardErrorFile()

        outputView = .dashboard
        openLog(in: folder)
        let during = standardErrorFile()
        var log = stat()
        stat("\(folder)/capture.log", &log)
        #expect(during.dev == log.st_dev && during.ino == log.st_ino)

        outputView = .plain
        openLog(in: folder)
        let after = standardErrorFile()
        #expect(after.dev == before.dev && after.ino == before.ino)
    }
}
}
