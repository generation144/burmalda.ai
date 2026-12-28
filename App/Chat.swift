import SwiftUI

struct Chat: View {
    @EnvironmentObject var space: Workspace
    @FocusState private var writing: Bool
    @State private var pickingFile = false
    private var ready: Bool { space.installed.contains(.chat) }
    private var canSend: Bool {
        !space.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && space.job == nil && !space.readingFile
    }
    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if space.current.lines.isEmpty {
                            intro
                        } else {
                            ForEach(space.current.lines) { line in
                                VStack(alignment: .leading, spacing: 10) {
                                    if let label = line.fileLabel {
                                        Label(label, systemImage: "doc.text").font(.caption)
                                            .lineLimit(1).foregroundStyle(Color.dim)
                                    }
                                    Bubble(user: line.user, text: line.text)
                                    if !line.user { ExportBar(line: line) }
                                }
                            }
                            if space.job == .chat {
                                if space.partial.isEmpty {
                                    HStack(spacing: 12) {
                                        ProgressView().tint(.lagoon)
                                        Text("Думаю…").font(.subheadline).foregroundStyle(Color.dim)
                                    }
                                } else {
                                    Bubble(user: false, text: space.partial)
                                }
                            }
                            if !ready { InstallCard(pack: .chat) }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.padding(.horizontal, 20).padding(.top, 14)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(space.current.lines.isEmpty ? .top : .bottom)
                .onChange(of: space.partial) { _, _ in reader.scrollTo("end", anchor: .bottom) }
                .onChange(of: space.current.lines.count) { _, _ in reader.scrollTo("end", anchor: .bottom) }
                .onChange(of: space.current.id) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            }
            if ready {
                if space.readingFile {
                    ProgressView("Читаю файл…").font(.footnote)
                } else if let file = space.attachment {
                    AttachmentBar(file: file)
                }
                if let format = space.preferredFormat {
                    Button { space.preferredFormat = nil } label: {
                        Label("Создать \(format.name)", systemImage: "xmark.circle")
                            .font(.footnote.bold()).foregroundStyle(Color.lagoon).padding(.vertical, 8)
                    }
                }
                if let job = space.job, job != .chat {
                    Text("Дождись завершения текущей задачи").font(.footnote).foregroundStyle(Color.dim)
                }
                HStack(alignment: .bottom, spacing: 10) {
                    Menu {
                        Button { pickingFile = true } label: {
                            Label("Прикрепить документ", systemImage: "paperclip")
                        }
                        Section("Создать файл из ответа") {
                            ForEach(OutputFormat.allCases) { type in
                                Button(type.name) { space.preferredFormat = type; writing = true }
                            }
                        }
                    } label: { Image(systemName: "plus").roundControl() }
                        .disabled(space.readingFile || space.job == .chat)
                        .accessibilityLabel("Работа с файлами")
                    TextField("Напиши сообщение", text: $space.draft, axis: .vertical)
                        .focused($writing).lineLimit(1...5)
                        .padding(.vertical, 11)
                    if space.job == .chat {
                        Button { space.stop() } label: {
                            Image(systemName: "stop.fill").foregroundStyle(Color.deep)
                                .frame(width: 44, height: 44).background(Color.sand, in: Circle())
                        }.disabled(space.stopping).accessibilityLabel("Остановить ответ")
                    } else {
                        Button { writing = false; space.send() } label: {
                            Image(systemName: "arrow.up").font(.title3.bold()).foregroundStyle(Color.deep)
                                .frame(width: 44, height: 44)
                                .background(Color.lagoon.opacity(canSend ? 1 : 0.4), in: Circle())
                        }.accessibilityLabel("Отправить").disabled(!canSend)
                    }
                }.padding(9).panel(25).padding(.horizontal, 18).padding(.vertical, 5)
            }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: InputDocument.types) { result in
            do {
                let url = try result.get()
                let id = space.current.id
                space.readingFile = true
                Task {
                    defer { space.readingFile = false }
                    do {
                        let file = try await InputDocument.read(url)
                        if id == space.current.id { space.attachment = file }
                    } catch { space.notice = error.localizedDescription }
                }
            } catch { space.notice = error.localizedDescription }
        }
    }

    private var intro: some View {
        VStack(spacing: 14) {
            Emblem().padding(.top, 19).padding(.bottom, 8)
            Text(ready ? "Что придумаем?" : "Привет, я burmalda")
                .font(.system(size: 30, weight: .bold, design: .rounded)).tracking(-0.7)
            Text(ready ? "Задай вопрос или выбери идею" :
                    "Для первого диалога скачай Qwen.\nПотом чат работает даже в авиарежиме.")
                .font(.subheadline).foregroundStyle(Color.dim).multilineTextAlignment(.center)
                .padding(.bottom, 14)
            if ready {
                idea("lightbulb", "Придумай три идеи для короткого видео")
                idea("doc.richtext", "Создай PDF с планом поездки на выходные")
                idea("sparkles", "Объясни простыми словами, как работает ИИ")
            } else {
                InstallCard(pack: .chat)
                Button { space.page = .studio } label: {
                    Label("Перейти в студию", systemImage: "photo").font(.subheadline.bold())
                        .foregroundStyle(Color.sand).padding(.top, 8)
                }
            }
        }.frame(maxWidth: .infinity)
    }

    private func idea(_ symbol: String, _ text: String) -> some View {
        Button { space.draft = text; writing = true } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).frame(width: 22).foregroundStyle(Color.lagoon)
                Text(text).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(Color.dim)
            }.padding(16).panel(18)
        }
    }
}

struct Bubble: View {
    let user: Bool
    let text: String
    var body: some View {
        HStack {
            if user { Spacer(minLength: 28) }
            VStack(alignment: .leading, spacing: 9) {
                if !user {
                    Label("burmalda.ai", systemImage: "sparkles")
                        .font(.caption.bold()).foregroundStyle(Color.lagoon)
                }
                Text(verbatim: text).textSelection(.enabled).lineSpacing(3)
                    .padding(user ? 15 : 0)
                    .background(user ? Color.lagoon.opacity(0.13) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 19))
            }
            if !user { Spacer(minLength: 8) }
        }.contextMenu {
            Button { UIPasteboard.general.string = text } label: {
                Label("Скопировать", systemImage: "doc.on.doc")
            }
        }
    }
}

struct History: View {
    @EnvironmentObject var space: Workspace
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(space.chats) { chat in
                    Button { space.open(chat); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: chat.title).lineLimit(2).foregroundStyle(.white)
                            Text(chat.modified, format: .dateTime.day().month().hour().minute())
                                .font(.caption).foregroundStyle(Color.dim)
                        }
                    }.swipeActions {
                        Button("Удалить", role: .destructive) { space.erase(chat) }
                    }
                }
            }.disabled(space.job == .chat)
            .overlay {
                if space.chats.isEmpty { ContentUnavailableView("Чатов пока нет", systemImage: "bubble.left") }
            }
            .navigationTitle("История")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
    }
}
