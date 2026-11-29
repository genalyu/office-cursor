import Foundation

enum StructuredCLI {
    static func complete(executable: URL, request: String, schema: URL, currentPage: Data? = nil, images: [Data] = [], run: PredictionRun) throws -> Data {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let result = dir.appendingPathComponent("response.json")
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = dir
        process.arguments = ["exec", "--ephemeral", "--skip-git-repo-check", "--sandbox", "read-only",
                             "--output-schema", schema.path, "--output-last-message", result.path, "-"]
        var attachments: [String] = []
        if let currentPage {
            let pageURL = dir.appendingPathComponent("current-page.png")
            try currentPage.write(to: pageURL)
            attachments += ["--image", pageURL.path]
        }
        for (index, image) in images.enumerated() {
            let url = dir.appendingPathComponent("reference-\(index).png")
            try image.write(to: url)
            attachments += ["--image", url.path]
        }
        process.arguments?.insert(contentsOf: attachments, at: 1)
        let input = dir.appendingPathComponent("input")
        try Data(request.utf8).write(to: input)
        let handle = try FileHandle(forReadingFrom: input)
        defer { try? handle.close() }
        process.standardInput = handle
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try run.execute(process)
        guard process.terminationStatus == 0 else { throw PredictionError.cliFailed(process.terminationStatus) }
        guard fm.fileExists(atPath: result.path) else { throw PredictionError.missingResult }
        return try Data(contentsOf: result)
    }
}
