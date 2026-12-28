import SwiftUI
import Photos

struct Conversation: Identifiable, Codable {
    var id = UUID()
    var lines: [Line] = []
    var title: String { lines.first?.text ?? "Новый чат" }
    var modified = Date()
}

struct Artwork: Codable, Identifiable {
    var id = UUID()
    var prompt: String
    var style: String
    var file: URL { URL.documentsDirectory.appending(path: "\(id).png") }
}

private struct Archive: Codable {
    var conversations: [Conversation] = []
    var gallery: [Artwork] = []
    static var file: URL { URL.documentsDirectory.appending(path: "archive.json") }
}

enum SectionID: String, CaseIterable {
    case chat = "Чат", studio = "Студия", models = "Модели"
    var symbol: String {
        switch self {
        case .chat: return "bubble.left.fill"
        case .studio: return "photo.fill"
        case .models: return "square.stack.3d.up.fill"
        }
    }
}

enum Job: Equatable {
    case chat, drawing, download(Pack)
}

@MainActor
final class Workspace: ObservableObject {
    @Published var page = SectionID.chat
    @Published var installed = Set(Pack.allCases.filter { $0.ready })
    @Published var chats: [Conversation]
    @Published var gallery: [Artwork]
    @Published var current: Conversation
    @Published var draft = ""
    @Published var descriptionText = ""
    @Published var treatment = Treatment.photo
    @Published var steps = 18
    @Published var job: Job?
    @Published var stopping = false
    @Published var partial = ""
    @Published var stage = ""
    @Published var fraction = 0.0
    @Published var notice: String?
    private let engine = Engine()
    private var running: Task<Void, Never>?
    private var token = UUID()

    init() {
        let archive = (try? JSONDecoder().decode(Archive.self, from: Data(contentsOf: Archive.file))) ?? Archive()
        chats = archive.conversations
        current = archive.conversations.first ?? Conversation()
        gallery = archive.gallery.filter { FileManager.default.fileExists(atPath: $0.file.path) }
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(Archive(conversations: chats, gallery: gallery))
            try data.write(to: Archive.file, options: [.atomic, .completeFileProtection])
        } catch { notice = "Не удалось записать историю. \(error.localizedDescription)" }
    }

    private func saveConversation() {
        current.modified = Date()
        chats.removeAll { $0.id == current.id }
        chats.insert(current, at: 0)
        persist()
    }

    func open(_ conversation: Conversation = Conversation()) {
        guard job != .chat else { return }
        current = conversation
        draft = ""
        page = .chat
    }

    func erase(_ conversation: Conversation) {
        guard job != .chat else { return }
        chats.removeAll { $0.id == conversation.id }
        if current.id == conversation.id { open() }
        persist()
    }

    func erase(_ picture: Artwork) {
        do {
            try FileManager.default.removeItem(at: picture.file)
            gallery.removeAll { $0.id == picture.id }
            persist()
        } catch { notice = error.localizedDescription }
    }

    func remove(_ pack: Pack) {
        guard job == nil else { return }
        do {
            try pack.remove()
            installed.remove(pack)
        } catch { notice = error.localizedDescription }
    }

    private func launch(_ next: Job, work: @escaping @MainActor (UUID) async throws -> Void) {
        guard job == nil else { return }
        job = next
        partial = ""
        stage = ""
        fraction = 0
        token = UUID()
        let id = token
        UIApplication.shared.isIdleTimerDisabled = true
        running = Task {
            defer {
                job = nil
                stopping = false
                partial = ""
                running = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do { try await work(id) }
            catch {
                if !Task.isCancelled { notice = error.localizedDescription }
            }
        }
    }

    func stop() {
        stopping = true
        running?.cancel()
    }

    func download(_ pack: Pack) {
        launch(.download(pack)) { [self] id in
            try await pack.install { [weak self] value in
                Task { @MainActor in
                    guard let self, self.token == id, self.job == .download(pack) else { return }
                    self.fraction = max(self.fraction, value)
                }
            }
            guard pack.ready else { throw AppProblem("Загружены не все файлы. Повтори загрузку.") }
            installed.insert(pack)
        }
    }

    func send() {
        let input = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, installed.contains(.chat), job == nil else { return }
        draft = ""
        current.lines.append(Line(user: true, text: input))
        saveConversation()
        launch(.chat) { [self] id in
            do {
                let output = try await engine.answer(current.lines) { [weak self] value in
                    Task { @MainActor in
                        guard let self, self.token == id, self.job == .chat else { return }
                        self.partial = value
                    }
                }
                current.lines.append(Line(user: false, text: output))
            } catch {
                if Task.isCancelled && !partial.isEmpty {
                    current.lines.append(Line(user: false, text: partial))
                } else {
                    current.lines.removeLast()
                    if draft.isEmpty { draft = input }
                }
                if current.lines.isEmpty {
                    chats.removeAll { $0.id == current.id }
                    persist()
                } else { saveConversation() }
                throw error
            }
            saveConversation()
        }
    }

    func draw() {
        let input = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let style = treatment
        let count = steps
        guard !input.isEmpty, installed.contains(.studio), job == nil else { return }
        launch(.drawing) { [self] id in
            let data = try await engine.draw(input, style: style, steps: count) { [weak self] label, value in
                Task { @MainActor in
                    guard let self, self.token == id, self.job == .drawing else { return }
                    self.stage = label
                    self.fraction = value
                }
            }
            try Task.checkCancellation()
            let art = Artwork(prompt: input, style: style.rawValue)
            try data.write(to: art.file, options: [.atomic, .completeFileProtection])
            gallery.insert(art, at: 0)
            persist()
        }
    }

    func saveToPhotos(_ picture: Artwork) async throws {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else {
            throw AppProblem("Разреши добавление снимков в настройках iPhone.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: picture.file, options: nil)
        }
    }
}
