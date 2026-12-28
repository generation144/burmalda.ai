import SwiftUI
import PDFKit
import CoreText
import UniformTypeIdentifiers

struct InputDocument {
    static let types: [UTType] = [.pdf, .plainText, .rtf, .commaSeparatedText, .json,
                                  UTType(filenameExtension: "md") ?? .plainText]
    let name: String
    let parts: [String]
    var page = 0

    static func read(_ url: URL) async throws -> InputDocument {
        let accessible = url.startAccessingSecurityScopedResource()
        defer { if accessible { url.stopAccessingSecurityScopedResource() } }
        let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard length <= 25_000_000 else { throw AppProblem("Выбери документ до 25 МБ.") }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var value = ""
        switch url.pathExtension.lowercased() {
        case "pdf":
            guard let document = PDFDocument(data: data), !document.isLocked else {
                throw AppProblem("Не удалось открыть PDF. Проверь, что у него нет пароля.")
            }
            for index in 0..<document.pageCount {
                try Task.checkCancellation()
                if let page = document.page(at: index)?.string { value += page + "\n" }
                if value.utf8.count > 500_000 { break }
            }
        case "rtf":
            value = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                           documentAttributes: nil).string
        default:
            if data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) {
                value = String(data: data, encoding: .utf16) ?? ""
            } else {
                value = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1251) ?? ""
            }
        }
        guard value.utf8.count <= 500_000 else { throw AppProblem("Слишком много текста. Выбери часть документа.") }
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppProblem("Текст не найден. Для PDF нужен текстовый слой.")
        }
        var rest = value[...]
        var parts = [String]()
        while !rest.isEmpty {
            var end = rest.index(rest.startIndex, offsetBy: 1500, limitedBy: rest.endIndex) ?? rest.endIndex
            if end != rest.endIndex, let space = rest[..<end].suffix(240).lastIndex(where: { $0.isWhitespace }) {
                end = rest.index(after: space)
            }
            parts.append(String(rest[..<end]))
            rest = rest[end...]
        }
        return InputDocument(name: url.lastPathComponent, parts: parts)
    }
}

enum OutputFormat: String, Codable, CaseIterable, Identifiable {
    case pdf, rtf, txt, md
    var id: String { rawValue }
    var name: String { rawValue.uppercased() }
    var type: UTType {
        switch self {
        case .pdf: return .pdf
        case .rtf: return .rtf
        case .txt: return .plainText
        case .md: return UTType(filenameExtension: "md") ?? .plainText
        }
    }

    static func requested(in input: String) -> OutputFormat? {
        let s = input.lowercased()
        if s.contains("пдф") || s.contains("pdf") { return .pdf }
        if s.contains("rtf") || s.contains("ртф") { return .rtf }
        if s.contains("markdown") || s.contains(".md") { return .md }
        if s.contains("txt") || s.contains("текстовый файл") { return .txt }
        return nil
    }

    func generate(_ text: String) throws -> Data {
        guard self != .txt && self != .md else { return Data(text.utf8) }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 6
        let rich = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.black, .paragraphStyle: paragraph
        ])
        if self == .rtf {
            return try rich.data(from: NSRange(location: 0, length: rich.length),
                                 documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        }
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let area = CGPath(rect: bounds.insetBy(dx: 48, dy: 56), transform: nil)
        let setter = CTFramesetterCreateWithAttributedString(rich as CFAttributedString)
        var offset = 0
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { pdf in
            var page = 1
            while offset < rich.length {
                pdf.beginPage()
                let graphics = pdf.cgContext
                let frame = CTFramesetterCreateFrame(setter, CFRange(location: offset, length: 0), area, nil)
                let count = CTFrameGetVisibleStringRange(frame).length
                guard count > 0 else { break }
                graphics.saveGState()
                graphics.textMatrix = .identity
                graphics.translateBy(x: 0, y: bounds.height)
                graphics.scaleBy(x: 1, y: -1)
                CTFrameDraw(frame, graphics)
                graphics.restoreGState()
                ("\(page)" as NSString).draw(at: CGPoint(x: 48, y: 807),
                      withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
                                       .foregroundColor: UIColor.darkGray])
                offset += count
                page += 1
            }
        }
        guard offset == rich.length else { throw AppProblem("Не удалось разместить текст в PDF.") }
        return data
    }
}

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { OutputFormat.allCases.map(\.type) }
    let bytes: Data
    init(bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

extension Line {
    var exportDirectory: URL { URL.applicationSupportDirectory.appending(path: "Exports/\(id.uuidString)", directoryHint: .isDirectory) }
    var generatedURL: URL? {
        guard let format else { return nil }
        return exportDirectory.appending(path: "burmalda.\(format.rawValue)")
    }
    func createFile() throws {
        guard let format, let url = generatedURL else { return }
        let bytes = try format.generate(text)
        try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

struct ExportBar: View {
    let line: Line
    var body: some View {
        HStack(spacing: 18) {
            if let url = line.generatedURL, FileManager.default.fileExists(atPath: url.path) {
                ShareLink(item: url) {
                    Label(url.lastPathComponent, systemImage: "doc.fill")
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Color.lagoon.opacity(0.13), in: Capsule())
                }
            }
            SaveMenu(title: "В Файлы", filename: "burmalda") { line.text }
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(Color.lagoon)
    }
}

struct SaveMenu: View {
    @EnvironmentObject var space: Workspace
    let title: String
    let filename: String
    let content: () -> String
    @State private var document: ExportDocument?
    @State private var output = OutputFormat.pdf
    @State private var saving = false
    var body: some View {
        Menu {
            Section(title) {
                ForEach(OutputFormat.allCases) { choice in
                    Button("Сохранить \(choice.name)") {
                        do {
                            output = choice
                            document = try ExportDocument(bytes: choice.generate(content()))
                            saving = true
                        } catch { space.notice = error.localizedDescription }
                    }
                }
            }
        } label: { Label(title, systemImage: "square.and.arrow.down") }
        .font(.footnote.weight(.semibold)).foregroundStyle(Color.lagoon)
        .fileExporter(isPresented: $saving, document: document, contentType: output.type,
                      defaultFilename: "\(filename).\(output.rawValue)") { result in
            if case .failure(let error) = result { space.notice = error.localizedDescription }
            document = nil
        }
    }
}

struct AttachmentBar: View {
    @EnvironmentObject var space: Workspace
    let file: InputDocument
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.text.fill").foregroundStyle(Color.lagoon)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: file.name).font(.subheadline.bold()).lineLimit(1)
                Text(verbatim: file.parts[file.page]).font(.caption).lineLimit(1).foregroundStyle(Color.dim)
                SaveMenu(title: "Сохранить весь текст", filename: (file.name as NSString).deletingPathExtension + "-export") {
                    file.parts.joined()
                }
                if file.parts.count > 1 {
                    Menu {
                        ForEach(file.parts.indices, id: \.self) { i in
                            Button("\(i + 1) · \(file.parts[i].prefix(30))") { space.attachment?.page = i }
                        }
                    } label: {
                        Label("Только часть \(file.page + 1) из \(file.parts.count)", systemImage: "chevron.up.chevron.down")
                            .font(.caption.bold()).foregroundStyle(Color.sand)
                    }
                }
            }
            Spacer()
            Button { space.attachment = nil } label: { Image(systemName: "xmark.circle.fill").roundControl() }
                .accessibilityLabel("Убрать документ")
        }.padding(12).panel(17).padding(.horizontal, 18)
    }
}
