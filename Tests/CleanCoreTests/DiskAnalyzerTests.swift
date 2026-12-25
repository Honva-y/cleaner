import Foundation
import Testing
@testable import CleanCore

@Suite struct DiskAnalyzerTests {
    @Test func countsSmallFilesWithoutFollowingLinks() throws {
        let box = try Sandbox()
        let big = try box.file("folder/nested/big", bytes: 2_000_000)
        let small = try box.file("folder/nested/small", bytes: 20_000)
        try FileManager.default.linkItem(at: big, to: big.deletingLastPathComponent().appendingPathComponent("copy"))
        try FileManager.default.createSymbolicLink(at: box.root.appendingPathComponent("link"), withDestinationURL: box.root)
        let report = try DiskAnalyzer.walk(root: box.root.path, home: box.root.path)
        let root = try #require(report.folders[box.root.path])
        #expect(root.map(\.name) == ["folder"])
        let nested = try #require(report.folders[big.deletingLastPathComponent().path])
        #expect(nested.count == 1)
        #expect(report.measured >= nested[0].bytes + SizeCalculator.measure(small).allocated)
        #expect(report.measured < 3_000_000)
        #expect(report.largeFiles.isEmpty)
    }

    @Test func aggregatesOnlyMatchingAppData() throws {
        let box = try Sandbox()
        let plist = try box.file("Applications/Example.app/Contents/Info.plist")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "org.example.app"],
            format: .xml, options: 0).write(to: plist)
        _ = try box.file("Users/test/Library/Containers/org.example.app/Data/file")
        _ = try box.file("Users/test/Library/Preferences/org.example.app.plist")
        _ = try box.file("Users/test/Library/Caches/org.example.app/entry")
        _ = try box.file("Users/test/Library/Application Support/Example/data")
        _ = try box.file("Users/test/Library/Application Support/ExampleOther/data")
        let report = try DiskAnalyzer.walk(root: box.root.path, home: box.root.path + "/Users/test")
        let app = try #require(report.applications.first)
        #expect(app.components.count == 4)
        #expect(app.bytes > app.bundle.bytes)
        #expect(!app.components.contains { $0.name == "ExampleOther" })
    }

    @Test func largeFilesRespectAllocatedSpace() throws {
        let box = try Sandbox()
        let file = try box.file("sparse")
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 500_000_000)
        try handle.close()
        let report = try DiskAnalyzer.walk(root: box.root.path, home: box.root.path)
        #expect(report.largeFiles.isEmpty)
    }

    @Test func missingRootFails() throws {
        let box = try Sandbox()
        #expect(throws: CocoaError.self) {
            try DiskAnalyzer.walk(root: box.root.path + "/missing", home: box.root.path)
        }
    }
}
