import Foundation
import UIKit
import CoreML
import StableDiffusion
import llama

enum Treatment: String, CaseIterable, Identifiable {
    case photo = "Фото", cinema = "Кино", paint = "Акварель", toy = "3D"
    var id: String { rawValue }
    var prompt: String {
        switch self {
        case .photo: return "photograph, natural light, 35mm, sharp focus, detailed"
        case .cinema: return "cinematic film still, dramatic lighting, rich colors, anamorphic"
        case .paint: return "watercolor illustration, vibrant washes, textured paper"
        case .toy: return "miniature clay diorama, 3D render, soft studio lighting"
        }
    }
}

struct Line: Codable, Identifiable {
    var id = UUID()
    let user: Bool
    var text: String
    var fileLabel: String?
    var format: OutputFormat?
}

// A single serial actor owns inference. Each job frees its weights before the next begins.
actor Engine {
    private static let backend: Void = { llama_backend_init() }()

    func answer(_ lines: [Line], translate: Bool = false, output: OutputFormat? = nil,
                stream: @Sendable (String) -> Void) throws -> String {
        _ = Self.backend
        try Task.checkCancellation()
        var params = llama_model_default_params()
        params.n_gpu_layers = 0
        params.load_mode = LLAMA_LOAD_MODE_MMAP
        guard let file = Pack.chat.files.first,
              let model = llama_model_load_from_file(Pack.chat.folder.appending(path: file.path).path, params)
        else { throw AppProblem("Qwen не открывается. Удали модель и скачай её ещё раз.") }
        defer { llama_model_free(model) }
        guard let vocab = llama_model_get_vocab(model) else { throw AppProblem("Не найден словарь Qwen.") }

        var system = translate ?
            "Translate the user's image description into a short English image prompt. Return only the prompt, no quotes or notes, at most 50 words." :
            "Ты burmalda.ai, локальный помощник на iPhone. Отвечай на языке пользователя, по умолчанию по-русски. Пиши понятно и по существу."
        if let output {
            system += " Приложение само создаст файл \(output.name) из ответа. Напиши только его готовое содержимое, без вступления, ссылок на загрузку и инструкций по созданию."
            if output != .md { system += " Используй обычный текст без разметки Markdown." }
        }
        var messages = Array(lines.suffix(15))
        while messages.first?.user == false { messages.removeFirst() }
        var tokens = [llama_token](repeating: 0, count: 2048)
        let limit = translate ? 110 : 512
        var length = 0
        while true {
            var prompt = "<|im_start|>system\n\(system)<|im_end|>\n"
            for message in messages {
                let role = message.user ? "user" : "assistant"
                let plain = message.text.replacingOccurrences(of: "<|", with: "< |")
                prompt += "<|im_start|>\(role)\n\(plain)<|im_end|>\n"
            }
            prompt += "<|im_start|>assistant\n<think>\n\n</think>\n\n"
            length = Int(llama_tokenize(vocab, prompt, Int32(prompt.utf8.count), &tokens, 2048, false, true))
            if length > 0 && length <= 2048 - limit { break }
            guard messages.count > 1 else { throw AppProblem("Слишком длинное сообщение. Раздели его на части.") }
            messages.removeFirst()
            while messages.first?.user == false { messages.removeFirst() }
        }

        var cfg = llama_context_default_params()
        cfg.n_ctx = 2048
        cfg.n_batch = 128
        cfg.n_ubatch = 128
        cfg.n_threads = 4
        cfg.n_threads_batch = 4
        guard let context = llama_init_from_model(model, cfg) else {
            throw AppProblem("Не хватает памяти для Qwen. Закрой другие приложения и повтори.")
        }
        defer { llama_free(context) }
        let failure = AppProblem("Не удалось получить ответ от Qwen.")
        guard let batch = llama_batch_ext_init(context) else { throw failure }
        defer { llama_batch_ext_free(batch) }
        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { throw failure }
        defer { llama_sampler_free(sampler) }
        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20))
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.85, 1))
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(translate ? 0.25 : 0.65))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0..<UInt32.max)))

        func decode(_ slice: ArraySlice<llama_token>, at start: Int) throws {
            try Task.checkCancellation()
            llama_batch_ext_clear(batch)
            for (offset, token) in slice.enumerated() {
                let index = llama_batch_ext_add_token(batch, 0, token)
                var pos = llama_pos(start + offset)
                guard index >= 0, llama_batch_ext_set_pos(batch, index, &pos),
                      llama_batch_ext_set_output_logits(batch, index, offset == slice.count - 1)
                else { throw failure }
            }
            guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else { throw failure }
        }
        for start in stride(from: 0, to: length, by: 128) {
            try decode(tokens[start..<min(length, start + 128)], at: start)
        }
        var bytes = Data()
        var piece = [CChar](repeating: 0, count: 1024)
        for index in 0..<limit {
            try Task.checkCancellation()
            let token = llama_sampler_sample(sampler, context, -1)
            guard token >= 0 else { throw failure }
            if llama_vocab_is_eog(vocab, token) { break }
            let count = llama_token_to_piece(vocab, token, &piece, 1024, 0, false)
            guard count >= 0 else { throw failure }
            bytes.append(contentsOf: piece.prefix(Int(count)).map { UInt8(bitPattern: $0) })
            if !translate, let partial = String(data: bytes, encoding: .utf8) { stream(partial) }
            try decode([token][...], at: length + index)
        }
        let result = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw failure }
        return result
    }

    func draw(_ text: String, style: Treatment, steps: Int, source: Data?, strength: Float,
              progress: @Sendable (String, Double) -> Void) throws -> Data {
        var prompt = text
        if Pack.chat.ready, text.range(of: #"\p{Cyrillic}"#, options: .regularExpression) != nil {
            progress("Перевожу описание", 0)
            prompt = try answer([Line(user: true, text: text)], translate: true) { _ in }
        }
        try Task.checkCancellation()
        progress("Открываю модель", 0)
        let settings = MLModelConfiguration()
        settings.computeUnits = .cpuAndNeuralEngine
        let pipeline = try StableDiffusionPipeline(resourcesAt: Pack.studio.folder, controlNet: [],
                                                   configuration: settings, reduceMemory: true)
        defer { pipeline.unloadResources() }
        var config = PipelineConfiguration(prompt: "\(prompt), \(style.prompt)")
        if let source {
            guard let input = UIImage(data: source)?.cgImage, input.width == 512, input.height == 512 else {
                throw AppProblem("Не получилось открыть фото. Выбери другое изображение.")
            }
            config.startingImage = input
            config.strength = min(0.9, max(0.15, strength))
        }
        config.negativePrompt = "blurry, distorted, watermark, signature, text, low quality"
        config.seed = UInt32.random(in: 1..<UInt32.max)
        config.stepCount = steps
        config.schedulerType = .dpmSolverMultistepScheduler
        let images = try pipeline.generateImages(configuration: config) { step in
            progress("Шаг \(step.step + 1) из \(step.stepCount)", Double(step.step + 1) / Double(step.stepCount))
            return !Task.isCancelled
        }
        try Task.checkCancellation()
        guard let cg = images.first ?? nil, let png = UIImage(cgImage: cg).pngData() else {
            throw AppProblem("Не удалось создать картинку. Попробуй другое описание.")
        }
        return png
    }
}
