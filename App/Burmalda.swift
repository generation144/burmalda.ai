import SwiftUI

@main
struct Burmalda: App {
    @StateObject private var space = Workspace()
    var body: some Scene {
        WindowGroup {
            Home()
                .environmentObject(space)
                .fontDesign(.rounded)
                .preferredColorScheme(.dark)
                .tint(.lagoon)
        }
    }
}

extension Color {
    static let lagoon = Color(red: 0.39, green: 0.94, blue: 0.84)
    static let sand = Color(red: 1, green: 0.76, blue: 0.49)
    static let deep = Color(red: 0.039, green: 0.058, blue: 0.086)
    static let slate = Color(red: 0.087, green: 0.114, blue: 0.146)
    static let dim = Color(red: 0.64, green: 0.7, blue: 0.76)
}

extension View {
    func panel(_ radius: CGFloat = 23) -> some View {
        background(Color.slate.opacity(0.9), in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(.white.opacity(0.075)))
    }

    func roundControl() -> some View {
        font(.system(size: 17, weight: .medium))
            .foregroundStyle(.white).frame(width: 42, height: 42)
            .background(.white.opacity(0.07), in: Circle())
    }
}

struct ActionLabel: View {
    let title: String
    let icon: String
    var color: Color = .lagoon
    var body: some View {
        Label(title, systemImage: icon)
            .font(.headline).foregroundStyle(Color.deep)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 17))
    }
}

struct Emblem: View {
    var warm = false
    var body: some View {
        let color = warm ? Color.sand : .lagoon
        ZStack {
            Circle().fill(color.opacity(0.15)).blur(radius: 28)
            ForEach(0..<9, id: \.self) { i in
                Ellipse()
                    .stroke(LinearGradient(colors: [color, color.opacity(0.08), .white.opacity(0.55)],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 1.6)
                    .frame(width: 52, height: 106)
                    .rotationEffect(.degrees(Double(i) * 20))
            }
            Image(systemName: warm ? "photo.fill" : "sparkles")
                .font(.title3.bold()).foregroundStyle(color)
        }.frame(width: 114, height: 114).accessibilityHidden(true)
    }
}

struct Home: View {
    @EnvironmentObject var space: Workspace
    @State private var history = false
    var body: some View {
        ZStack {
            Color.deep.ignoresSafeArea()
            RadialGradient(colors: [(space.page == .studio ? Color.sand : .lagoon).opacity(0.105), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 430).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 11) {
                    Image("Portrait").resizable().scaledToFit().frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 2) {
                        (Text("burmalda").foregroundColor(.white) + Text(".ai").foregroundColor(.lagoon))
                            .font(.system(size: 22, weight: .heavy, design: .rounded)).tracking(-0.7)
                        HStack(spacing: 5) {
                            Circle().fill(Color.lagoon).frame(width: 6, height: 6)
                            Text("На этом iPhone").font(.caption).foregroundStyle(Color.dim)
                        }
                    }
                    Spacer()
                    if space.page == .chat {
                        Button { history = true } label: { Image(systemName: "clock.arrow.circlepath").roundControl() }
                            .accessibilityLabel("История чатов")
                        Button { space.open() } label: { Image(systemName: "square.and.pencil").roundControl() }
                            .accessibilityLabel("Новый чат")
                            .disabled(space.job == .chat)
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12)
                Group {
                    switch space.page {
                    case .chat: Chat()
                    case .studio: Studio()
                    case .models: Models()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    ForEach(SectionID.allCases, id: \.self) { page in
                        let selected = page == space.page
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { space.page = page }
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: page.symbol).font(.system(size: 19))
                                Text(page.rawValue).font(.caption.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(selected ? Color.lagoon : .dim)
                            .background(selected ? Color.lagoon.opacity(0.10) : .clear,
                                        in: RoundedRectangle(cornerRadius: 17))
                        }.accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(5).panel(22).padding(.horizontal, 18).padding(.vertical, 7)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $history) { History() }
        .alert("burmalda.ai", isPresented: Binding(get: { space.notice != nil },
                                                  set: { if !$0 { space.notice = nil } })) {
            Button("Понятно", role: .cancel) {}
        } message: { Text(space.notice ?? "") }
    }
}

struct InstallCard: View {
    @EnvironmentObject var space: Workspace
    let pack: Pack
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                Image(systemName: pack.icon).font(.title2).foregroundStyle(pack == .chat ? Color.lagoon : .sand)
                Text(pack.name).font(.headline)
                Spacer()
                Text(pack.size).font(.subheadline.monospacedDigit()).foregroundStyle(Color.dim)
            }
            Text(pack.info).font(.subheadline).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            if space.installed.contains(pack) {
                Label("Установлено", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.lagoon)
            } else if space.job == .download(pack) {
                Activity()
            } else {
                Button { space.download(pack) } label: {
                    ActionLabel(title: "Скачать модель", icon: "arrow.down.circle.fill",
                                color: pack == .chat ? .lagoon : .sand)
                }.disabled(space.job != nil).opacity(space.job == nil ? 1 : 0.4)
            }
        }.padding(19).panel()
    }
}

struct Activity: View {
    @EnvironmentObject var space: Workspace
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(space.stopping ? "Останавливаю…" : space.stage.isEmpty ? "Загрузка…" : space.stage)
                    Spacer()
                    Text(space.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }.font(.subheadline.weight(.medium))
                ProgressView(value: space.fraction).tint(.lagoon)
            }
            Button { space.stop() } label: {
                Image(systemName: "stop.fill").roundControl()
            }.disabled(space.stopping).accessibilityLabel("Остановить")
        }
    }
}

struct Models: View {
    @EnvironmentObject var space: Workspace
    @State private var pending: Pack?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Модели").font(.largeTitle.bold())
                Text("Скачай по Wi-Fi и оставь приложение открытым. Дальше можно работать без интернета.")
                    .foregroundStyle(Color.dim)
                ForEach(Pack.allCases) { pack in
                    VStack(spacing: 12) {
                        InstallCard(pack: pack)
                        if pack.hasFiles && space.job == nil {
                            Button(role: .destructive) { pending = pack } label: {
                                Text(space.installed.contains(pack) ? "Удалить модель" : "Очистить загрузку")
                                    .font(.footnote.weight(.medium)).foregroundStyle(Color.red)
                            }
                        }
                    }
                }
                Label("Тексты и фото обрабатываются на iPhone. Модели загружаются с Hugging Face.",
                      systemImage: "lock.shield").font(.footnote).foregroundStyle(Color.dim)
                HStack {
                    Link("Qwen3.5", destination: URL(string: "https://huggingface.co/unsloth/Qwen3.5-2B-GGUF")!)
                    Text("·")
                    Link("Stable Diffusion", destination: URL(string: "https://huggingface.co/apple/coreml-stable-diffusion-2-1-base-palettized")!)
                }.font(.caption).foregroundStyle(Color.lagoon)
            }.padding(20)
        }
        .confirmationDialog("Удалить \(pending?.name ?? "модель") с iPhone?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { item in
            Button("Удалить", role: .destructive) { space.remove(item) }
        } message: { _ in Text("Чаты и рисунки сохранятся.") }
    }
}
