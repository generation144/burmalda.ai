import Foundation
import CryptoKit

struct AppProblem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Pack: String, CaseIterable, Identifiable {
    case chat, studio
    var id: String { rawValue }
    var name: String { self == .chat ? "Qwen3.5 · 2B" : "Stable Diffusion 2.1" }
    var size: String { self == .chat ? "1,28 ГБ" : "1,14 ГБ" }
    var icon: String { self == .chat ? "bubble.left.and.text.bubble.right" : "photo.on.rectangle.angled" }
    var info: String {
        self == .chat ? "Диалоги, идеи и перевод описаний для студии." :
            "Рисунки по описанию и обработка фото в размере 512 × 512."
    }
    var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Models/\(rawValue)", directoryHint: .isDirectory)
    }
    private static let catalog: [String: [ModelFile]] = {
        guard let url = Bundle.main.url(forResource: "Models", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: [ModelFile]].self, from: data)
        else { return [:] }
        return entries
    }()
    var files: [ModelFile] { Self.catalog[rawValue] ?? [] }
    var ready: Bool { !files.isEmpty && files.allSatisfy { $0.exists(in: folder) } }
    var hasFiles: Bool { FileManager.default.fileExists(atPath: folder.path) }

    func install(update: @escaping @Sendable (Double) -> Void) async throws {
        guard !files.isEmpty else { throw AppProblem("Не удалось открыть список моделей.") }
        let manager = FileManager.default
        var root = folder
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try root.setResourceValues(flags)
        let total = files.reduce(Int64.zero) { $0 + $1.bytes }
        var done: Int64 = 0
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 7200
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        for item in files {
            try Task.checkCancellation()
            let target = root.appending(path: item.path)
            if !item.exists(in: root) {
                try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let before = done
                let listener = DownloadProgress { count in
                    update(min(1, Double(before + count) / Double(total)))
                }
                let (temp, response) = try await session.download(from: item.url, delegate: listener)
                defer { try? manager.removeItem(at: temp) }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw AppProblem("Не удалось скачать \(item.path). Проверь подключение к Hugging Face и повтори.")
                }
                try item.verify(temp)
                try Task.checkCancellation()
                if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
                try manager.moveItem(at: temp, to: target)
            }
            done += item.bytes
            update(Double(done) / Double(total))
        }
    }

    func remove() throws {
        if hasFiles { try FileManager.default.removeItem(at: folder) }
    }
}

struct ModelFile: Decodable {
    let path: String
    let url: URL
    let bytes: Int64
    let sha256: String?

    private func rightSize(_ file: URL) -> Bool {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return false }
        return Int64(size) == bytes
    }
    func exists(in directory: URL) -> Bool { rightSize(directory.appending(path: path)) }

    func verify(_ file: URL) throws {
        let failed = AppProblem("Файл \(path) загрузился с ошибкой. Повтори загрузку.")
        guard rightSize(file) else { throw failed }
        guard let sha256 else { return }
        var hasher = SHA256()
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        while let block = try input.read(upToCount: 1 << 20), !block.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: block)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == sha256 else { throw failed }
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let update: @Sendable (Int64) -> Void
    init(_ update: @escaping @Sendable (Int64) -> Void) { self.update = update }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten / 1_000_000 != (totalBytesWritten - bytesWritten) / 1_000_000 {
            update(totalBytesWritten)
        }
    }
}
