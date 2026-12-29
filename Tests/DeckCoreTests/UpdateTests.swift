import Foundation
import Testing
@testable import DeckCore

@Test func readsTheBuildAndTheZipFromARelease() throws {
    func release(tag: String, asset: String) throws -> AppUpdate? {
        try AppUpdate.decode(Data("""
            {"tag_name":"\(tag)","assets":[{"name":"\(asset)","url":"https://api.github.com/x/assets/1"}]}
            """.utf8))
    }
    let update = try release(tag: "build-12", asset: "DeckBuilder.zip")
    #expect(update == AppUpdate(build: 12, asset: URL(string: "https://api.github.com/x/assets/1")!))
    #expect(try release(tag: "v1.0", asset: "DeckBuilder.zip") == nil)
    #expect(try release(tag: "build-12", asset: "DeckBuilder.dmg") == nil)
}

@Test func updatesComeOnlyFromGitHubWithoutCredentials() throws {
    let source = UpdateSource()
    let request = try source.request(URL(string: "https://api.github.com/a")!, accept: "application/json")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(throws: UpdateError.self) { try source.request(URL(string: "https://example.com/a")!, accept: "*/*") }
    #expect(throws: UpdateError.self) { try source.request(URL(string: "http://api.github.com/a")!, accept: "*/*") }

    #expect(SecureRedirect.allowed(URLRequest(url: URL(string: "https://objects.example.com/file?firma=1")!)) != nil)
    #expect(SecureRedirect.allowed(URLRequest(url: URL(string: "http://objects.example.com/file")!)) == nil)
}

@Test func failedChecksAreReportedOnlyAfterDays() {
    let day: TimeInterval = 86_400
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var watch = UpdateWatch()
    var answers = [watch.failed(at: start), watch.failed(at: start + 6 * day), watch.failed(at: start + 7 * day)]
    #expect(answers == [nil, nil, 7])
    // Non a ogni avvio: di nuovo solo dopo altri sette giorni.
    answers = [watch.failed(at: start + 8 * day), watch.failed(at: start + 14 * day)]
    #expect(answers == [nil, 14])
    watch.succeeded(at: start + 15 * day)
    answers = [watch.failed(at: start + 16 * day), watch.failed(at: start + 22 * day)]
    #expect(answers == [nil, 7])
}

#if os(macOS)
@Test func installsOnlyANewerCopyOfTheSameApp() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: root) }

    func makeApp(in folder: String, build: Int, bundleID: String = "local.test") throws -> URL {
        let app = root.appending(path: "\(folder)/DeckBuilder.app")
        let macOS = app.appending(path: "Contents/MacOS")
        try files.createDirectory(at: macOS, withIntermediateDirectories: true)
        try files.copyItem(at: URL(filePath: "/usr/bin/true"), to: macOS.appending(path: "DeckBuilder"))
        let info = ["CFBundleIdentifier": bundleID, "CFBundleVersion": "\(build)", "CFBundleExecutable": "DeckBuilder",
            "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        return app
    }
    func zip(_ app: URL) throws -> URL {
        let zip = app.deletingLastPathComponent().appending(path: "DeckBuilder.zip")
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])
        return zip
    }
    func run(_ tool: String, _ arguments: [String]) throws {
        let process = try Process.run(URL(filePath: tool), arguments: arguments)
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }
    func installedBuild(_ app: URL) throws -> String? {
        let data = try Data(contentsOf: app.appending(path: "Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return info?["CFBundleVersion"] as? String
    }

    let installed = try makeApp(in: "installata", build: 5)
    let older = try zip(makeApp(in: "vecchia", build: 4))
    let other = try zip(makeApp(in: "altra", build: 9, bundleID: "local.altro"))
    for package in [older, other] {
        #expect(throws: UpdateError.self) {
            try UpdateInstaller.install(zip: package, over: installed, bundleID: "local.test", newerThan: 5)
        }
    }
    #expect(try installedBuild(installed) == "5")

    let newer = try zip(makeApp(in: "nuova", build: 6))
    try UpdateInstaller.install(zip: newer, over: installed, bundleID: "local.test", newerThan: 5)
    #expect(try installedBuild(installed) == "6")
}
#endif

#if os(macOS)
@Test func anUpdateMustComeFromTheSameTeam() {
    let requirement = UpdateInstaller.requirement(bundleID: "local.test", team: "ABCDE12345")
    #expect(requirement.contains(#"identifier "local.test""#) && requirement.contains(#"subject.OU] = "ABCDE12345""#))
    // Un eseguibile di sistema è di Apple ma non del team richiesto.
    let binary = URL(filePath: "/usr/bin/true")
    #expect(UpdateInstaller.satisfies(binary, requirement: "anchor apple"))
    #expect(!UpdateInstaller.satisfies(binary, requirement: requirement))
    #expect(UpdateInstaller.teamIdentifier(of: binary) == nil)
}
#endif
