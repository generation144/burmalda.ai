import SwiftUI
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

struct PhotoInput: View {
    @EnvironmentObject var space: Workspace
    @State private var picked: PhotosPickerItem?
    @State private var showFiles = false
    @State private var loading = false
    var body: some View {
        let pickerTitle = space.sourcePhoto == nil ? "Добавить фото" : "Заменить фото"
        VStack(spacing: 13) {
            if let png = space.sourcePhoto, let photo = UIImage(data: png) {
                HStack(spacing: 15) {
                    Image(uiImage: photo).resizable().scaledToFit()
                        .frame(width: 104, height: 104).clipShape(RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Исходный кадр").font(.headline)
                        Text("Модель перерисует весь квадрат. Оригинал сохранится.")
                            .foregroundStyle(Color.dim).font(.footnote)
                    }
                    Spacer(minLength: 0)
                    Button { space.sourcePhoto = nil } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                        .accessibilityLabel("Убрать фото")
                }
                VStack(spacing: 4) {
                    HStack {
                        Text("Сила изменений")
                        Spacer()
                        Text(space.strength, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    }.font(.subheadline.bold())
                    Slider(value: $space.strength, in: 0.15...0.9, step: 0.01).tint(.sand)
                    HStack { Text("Ближе к фото"); Spacer(); Text("Больше свободы") }
                        .font(.caption).foregroundStyle(Color.dim)
                }
            }
            if loading {
                ProgressView("Подготовка фото…").font(.subheadline)
            } else {
                HStack {
                    PhotosPicker(selection: $picked, matching: .images) {
                        Label(pickerTitle, systemImage: "photo.badge.plus")
                    }
                    Spacer()
                    Button { showFiles = true } label: { Label("Файлы", systemImage: "folder") }
                }
                .foregroundStyle(Color.sand).font(.subheadline.bold())
            }
        }
        .padding(17).panel()
        .onChange(of: picked) { _, item in
            guard let item else { return }
            loading = true
            Task {
                defer { loading = false; picked = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw AppProblem("Не получилось получить фото.")
                    }
                    space.sourcePhoto = try await PhotoSource.prepare(data)
                } catch { space.notice = error.localizedDescription }
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
            do {
                let url = try result.get()
                loading = true
                Task {
                    defer { loading = false }
                    do { space.sourcePhoto = try await PhotoSource.read(url) }
                    catch { space.notice = error.localizedDescription }
                }
            } catch { space.notice = error.localizedDescription }
        }
    }
}

private enum PhotoSource {
    static func read(_ url: URL) async throws -> Data {
        let accessible = url.startAccessingSecurityScopedResource()
        defer { if accessible { url.stopAccessingSecurityScopedResource() } }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 60_000_000 {
            throw AppProblem("Выбери фото до 60 МБ.")
        }
        return try await prepare(Data(contentsOf: url, options: .mappedIfSafe))
    }

    // Decode at reduced size, honor EXIF orientation, and match the encoder's square RGB input.
    static func prepare(_ data: Data) async throws -> Data {
        let error = AppProblem("Этот формат изображения не удалось открыть.")
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1536
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let input = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw error }
        let scale = 512 / CGFloat(min(input.width, input.height))
        let w = CGFloat(input.width) * scale
        let h = CGFloat(input.height) * scale
        context.interpolationQuality = .high
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
        context.draw(input, in: CGRect(x: (512 - w) / 2, y: (512 - h) / 2, width: w, height: h))
        guard let result = context.makeImage(), let png = UIImage(cgImage: result).pngData() else { throw error }
        return png
    }
}
