import SwiftUI

struct Studio: View {
    @EnvironmentObject var space: Workspace
    @State private var selected: Artwork?
    @FocusState private var writing: Bool
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if space.installed.contains(.studio) {
                        controls
                    } else {
                        VStack(spacing: 14) {
                            Emblem(warm: true).padding(.top, 16)
                            Text("Студия").font(.largeTitle.bold())
                            Text("От описания до картинки прямо на iPhone.")
                                .foregroundStyle(Color.dim).multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity)
                        InstallCard(pack: .studio)
                    }
                    if !space.gallery.isEmpty {
                        HStack {
                            Text("Галерея").font(.title2.bold())
                            Spacer()
                            Text("\(space.gallery.count)").font(.subheadline).foregroundStyle(Color.dim)
                        }.id("gallery")
                        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
                            ForEach(space.gallery) { picture in
                                Button { selected = picture } label: {
                                    ArtworkImage(art: picture).clipShape(RoundedRectangle(cornerRadius: 19))
                                }.accessibilityLabel(picture.prompt)
                            }
                        }
                    }
                }.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: space.gallery.first?.id) { _, next in
                if next != nil { withAnimation { reader.scrollTo("gallery", anchor: .top) } }
            }
        }
        .sheet(item: $selected) { art in PictureDetail(art: art) }
    }

    private var controls: some View {
        let enabled = space.job == nil && !space.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .firstTextBaseline) {
                Text("Студия").font(.largeTitle.bold())
                Spacer()
                Text("512 × 512").font(.caption.monospacedDigit()).foregroundStyle(Color.dim)
            }
            PhotoInput()
                .disabled(space.job == .drawing)
            VStack(alignment: .leading, spacing: 18) {
                TextField(space.sourcePhoto == nil ? "Что нарисовать?" : "Опиши, как должно выглядеть фото", text: $space.descriptionText, axis: .vertical)
                    .focused($writing).lineLimit(3...7)
                if space.sourcePhoto == nil {
                    Button {
                        space.descriptionText = space.installed.contains(.chat)
                            ? "Пушистый кот бежит по пляжу на закате, пальмы, бирюзовое море"
                            : "Fluffy cat running on a tropical beach at sunset, palm trees, turquoise sea"
                    } label: {
                        Label("Пример с котом", systemImage: "wand.and.stars")
                            .foregroundStyle(Color.sand).font(.footnote.weight(.semibold))
                    }
                }
            }.padding(18).panel()
            Text(space.installed.contains(.chat) ? "Qwen переведёт русское описание на устройстве." :
                    "Опиши сцену по-английски или скачай Qwen для перевода с русского.")
                .font(.footnote).foregroundStyle(Color.dim)
            Text("Стиль").font(.headline)
            HStack(spacing: 6) {
                ForEach(Treatment.allCases) { style in
                    let active = space.treatment == style
                    Button { space.treatment = style } label: {
                        Text(style.rawValue).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                            .padding(.horizontal, 10).frame(minWidth: 42, minHeight: 40)
                            .foregroundStyle(active ? Color.deep : .white)
                            .background(active ? Color.sand : .slate, in: Capsule())
                    }.accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            Picker("Детализация", selection: $space.steps) {
                Text("Быстро · 12").tag(12)
                Text("Обычно · 18").tag(18)
                Text("Детали · 26").tag(26)
            }.pickerStyle(.segmented)
            if space.job == .drawing {
                Activity().padding(15).panel()
            } else {
                Button { writing = false; space.draw() } label: {
                    ActionLabel(title: space.sourcePhoto == nil ? "Создать изображение" : "Изменить фото", icon: "sparkles", color: .sand)
                }.disabled(!enabled).opacity(enabled ? 1 : 0.45)
                if space.job != nil {
                    Text("Дождись завершения текущей задачи").font(.footnote).foregroundStyle(Color.dim)
                }
            }
        }
    }
}

struct ArtworkImage: View {
    let art: Artwork
    @State private var preview: UIImage?
    var body: some View {
        Rectangle().fill(Color.slate).aspectRatio(1, contentMode: .fit)
            .overlay {
                if let preview { Image(uiImage: preview).resizable().scaledToFit() }
            }
            .task(id: art.id) {
                let file = art.file
                let data = await Task.detached(priority: .utility) { try? Data(contentsOf: file) }.value
                if let data { preview = UIImage(data: data) }
            }
    }
}

struct PictureDetail: View {
    @EnvironmentObject var space: Workspace
    @Environment(\.dismiss) private var dismiss
    let art: Artwork
    @State private var message: String?
    @State private var confirming = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    ArtworkImage(art: art).clipShape(RoundedRectangle(cornerRadius: 22))
                    Text(art.style).font(.headline).foregroundStyle(Color.sand)
                    Text(verbatim: art.prompt).textSelection(.enabled)
                    Button {
                        Task {
                            do {
                                try await space.saveToPhotos(art)
                                message = "Картинка сохранена в «Фото»."
                            } catch { message = error.localizedDescription }
                        }
                    } label: {
                        ActionLabel(title: "Сохранить в Фото", icon: "square.and.arrow.down")
                    }
                    Button {
                        space.descriptionText = art.prompt
                        space.treatment = Treatment(rawValue: art.style) ?? .photo
                        space.sourcePhoto = try? Data(contentsOf: art.file)
                        dismiss()
                    } label: {
                        Label("Взять за основу", systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                }.padding()
            }
            .navigationTitle("Галерея").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .destructive) { confirming = true } label: {
                        Image(systemName: "trash").foregroundStyle(.red)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
            .confirmationDialog("Удалить картинку из приложения?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { space.erase(art); dismiss() }
            }
            .alert("burmalda.ai", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        }
    }
}
