import Foundation
import AppKit
import CoreGraphics

/// 1.0.0-beta.32: estado do Editor de vídeo — lista de vídeos, opções, fila e prévia. Mesmo desenho do `StoryBatch`:
/// objeto único do app, então o lote continua rodando se você trocar de aba. Não usa IA e não gera custo.
@MainActor
final class VideoBatch: ObservableObject {
    static let shared = VideoBatch()

    static let maxItems = 50
    /// Vídeos processados ao mesmo tempo (cada um já usa vários núcleos).
    static let concurrency = 2

    private static let optionsKey = "videoEditor.options"
    private static let folderKey = "videoEditor.outputFolder"

    struct Item: Identifiable {
        let id = UUID()
        let url: URL
        var info: VideoInfo?
        var thumb: CGImage?
        /// Por que o arquivo não abre (aparece antes mesmo de processar).
        var problem: String?
        var status: StoryBatch.Status = .pending
        /// 0 a 1, somando as versões deste vídeo.
        var progress = 0.0
        var output: URL?
        var summary: String?
        var doneVersions = 0
    }

    @Published private(set) var items: [Item] = []
    @Published var selectedID: UUID? = nil { didSet { if selectedID != oldValue { refreshPreview() } } }
    @Published var options: VideoOptions {
        didSet {
            guard options != oldValue else { return }
            previewCover = min(previewCover, max(1, options.covers.count))
            if previewMoment == .cover, options.covers.isEmpty { previewMoment = .main }
            if previewMoment == .end, !options.usesEnd || options.endFile == nil { previewMoment = .main }
            if let data = try? JSONEncoder().encode(options) { UserDefaults.standard.set(data, forKey: Self.optionsKey) }
            refreshPreview()
        }
    }
    @Published var outputFolder: URL? = nil {
        didSet { UserDefaults.standard.set(outputFolder?.path, forKey: Self.folderKey) }
    }
    @Published private(set) var running = false
    @Published private(set) var cancelling = false
    @Published private(set) var lastRunFolder: URL? = nil
    @Published private(set) var zipping = false
    @Published private(set) var totalOutputs = 0
    @Published private(set) var processedOutputs = 0
    @Published private(set) var writtenOutputs = 0
    @Published var notice: String? = nil

    // prévia
    @Published private(set) var previewBefore: CGImage? = nil
    @Published private(set) var previewAfter: CGImage? = nil
    @Published private(set) var previewSummary = ""
    @Published private(set) var previewNotes: [String] = []
    @Published private(set) var previewError: String? = nil
    @Published private(set) var previewLoading = false
    /// Trecho mostrado no "Depois".
    @Published var previewMoment: VideoMoment = .main { didSet { if previewMoment != oldValue { refreshPreview() } } }
    /// Segundo do trecho principal mostrado na prévia.
    @Published var previewTime = 1.0 { didSet { if previewTime != oldValue { refreshPreview() } } }
    /// Capa mostrada na prévia (1…capas), quando cada vídeo sai com todas.
    @Published var previewCover = 1 { didSet { if previewCover != oldValue { refreshPreview() } } }

    // assistir prévia
    @Published private(set) var clipLoading = false
    @Published private(set) var clipProgress = 0.0
    /// Vídeo leve pronto para tocar.
    @Published private(set) var clipURL: URL? = nil
    @Published private(set) var clipError: String? = nil

    private var previewTask: Task<Void, Never>?
    private var clipTask: Task<Void, Never>?
    private var runTask: Task<Void, Never>?
    private var readQueue: [UUID] = []
    private var readers = 0

    private init() {
        var saved = VideoOptions()
        if let data = UserDefaults.standard.data(forKey: Self.optionsKey), let o = try? JSONDecoder().decode(VideoOptions.self, from: data) { saved = o }
        // capa, final, logo ou trilha que saíram do lugar desde a última vez não voltam
        func there(_ p: String?) -> String? { p.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil } }
        saved.coverFiles = saved.coverFiles.filter { there($0) != nil }
        saved.endFile = there(saved.endFile)
        saved.logoFile = there(saved.logoFile)
        saved.musicFile = there(saved.musicFile)
        options = saved
        if let path = UserDefaults.standard.string(forKey: Self.folderKey), FileManager.default.fileExists(atPath: path) {
            outputFolder = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            outputFolder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        }
    }

    // MARK: - Lista

    var selected: Item? { items.first { $0.id == selectedID } }
    var doneCount: Int { items.filter { $0.status == .done }.count }
    var failedCount: Int { items.filter { if case .failed = $0.status { return true } else { return false } }.count }
    var finishedCount: Int { items.filter { $0.status.isFinished }.count }
    /// Progresso do lote inteiro, contando a parte já gravada de cada vídeo.
    var overallProgress: Double {
        items.isEmpty ? 0 : items.reduce(0) { $0 + ($1.status.isFinished ? 1 : $1.progress) } / Double(items.count)
    }

    func add(_ urls: [URL]) {
        guard !running else { return }
        var candidates: [URL] = []
        var unsupported = 0, empty = 0
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let inside = Paths.listVideos(in: url)
                if inside.isEmpty { empty += 1 }
                candidates += inside
            } else if Paths.videoExtensions.contains(url.pathExtension.lowercased()) {
                candidates.append(url)
            } else {
                unsupported += 1
            }
        }
        var known = Set(items.map { $0.url.standardizedFileURL.path })
        var duplicated = 0, overLimit = 0
        var added: [UUID] = []
        for url in candidates {
            let key = url.standardizedFileURL.path
            if known.contains(key) { duplicated += 1; continue }
            if items.count >= Self.maxItems { overLimit += 1; continue }
            let item = Item(url: url)
            items.append(item)
            known.insert(key)
            added.append(item.id)
        }
        var parts: [String] = []
        if overLimit > 0 { parts.append("Limite de \(Self.maxItems) vídeos por lote: \(overLimit) ficaram de fora.") }
        if duplicated > 0 { parts.append("\(duplicated) já estavam na lista.") }
        if unsupported > 0 { parts.append("\(unsupported) arquivo(s) ignorado(s): o editor aceita MP4, MOV, M4V, WebM, MKV e AVI.") }
        if empty > 0 { parts.append("\(empty) pasta(s) sem vídeos.") }
        notice = parts.isEmpty ? nil : parts.joined(separator: " ")
        if !added.isEmpty { resetResults() }
        readQueue += added
        readNext()
        if selected == nil { selectedID = items.first?.id }
    }

    /// Lê os dados e a miniatura dos vídeos, três por vez.
    private func readNext() {
        while readers < 3, !readQueue.isEmpty {
            let id = readQueue.removeFirst()
            guard let url = items.first(where: { $0.id == id })?.url else { continue }
            readers += 1
            Task {
                var info: VideoInfo?, thumb: CGImage?, problem: String?
                do {
                    let found = try await VideoTools.probe(url.path)
                    info = found
                    problem = VideoPlan.problem(found, .clean)
                    if found.hasVideo {
                        let args = VideoPlan.sourceFrame(found, input: url.path, time: min(1, found.duration / 3), maxSide: 240)
                        thumb = (try? await VideoTools.run("ffmpeg", args)).flatMap(ImageTools.cgImage(from:))
                    }
                } catch {
                    problem = error.localizedDescription
                }
                if let i = items.firstIndex(where: { $0.id == id }) {
                    items[i].info = info
                    items[i].thumb = thumb
                    items[i].problem = problem
                    if selectedID == id { refreshPreview() }
                }
                readers -= 1
                readNext()
            }
        }
    }

    func remove(_ id: UUID) {
        guard !running else { return }
        items.removeAll { $0.id == id }
        if selectedID == id { selectedID = items.first?.id }
    }

    func clear() {
        guard !running else { return }
        items.removeAll()
        selectedID = nil
        lastRunFolder = nil
        notice = nil
        processedOutputs = 0
        writtenOutputs = 0
        totalOutputs = 0
    }

    private func resetResults() {
        for i in items.indices {
            items[i].status = .pending
            items[i].progress = 0
            items[i].output = nil
            items[i].summary = nil
            items[i].doneVersions = 0
        }
        processedOutputs = 0
        writtenOutputs = 0
        totalOutputs = 0
    }

    // MARK: - Arquivos de apoio (capa, final, logo)

    private struct Picture {
        let path: String
        let size: VideoSources.Size
    }
    private var pictures: [String: Picture] = [:]
    private var ends: [String: VideoInfo] = [:]

    static var tempFolder: URL {
        Paths.ensure(FileManager.default.temporaryDirectory.appendingPathComponent("IMP Criativos - vídeo", isDirectory: true))
    }

    private static func stamp(_ path: String) -> String {
        let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        return "\(path)|\(date?.timeIntervalSince1970 ?? 0)"
    }

    /// Imagem pronta para o FFmpeg: PNG com a rotação aplicada, até 4096 px. `opaque` tira a transparência.
    private func picture(_ path: String, opaque: Bool) async throws -> Picture {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { throw VideoFailure("Não encontrei a imagem \(url.lastPathComponent).") }
        let key = Self.stamp(path) + "|\(opaque)"
        if let hit = pictures[key], FileManager.default.fileExists(atPath: hit.path) { return hit }
        let target = Self.tempFolder.appendingPathComponent(UUID().uuidString + ".png")
        let made: Picture? = await Task.detached(priority: .userInitiated) { () -> Picture? in
            guard let loaded = ImageTools.loadCGImage(url, maxPixel: 4096) else { return nil }
            let image = opaque ? ImageTools.flattened(loaded) : loaded
            guard let png = ImageTools.encode(image, as: .png), (try? png.write(to: target)) != nil else { return nil }
            return Picture(path: target.path, size: VideoSources.Size(w: image.width, h: image.height))
        }.value
        guard let made else { throw VideoFailure("Não consegui abrir a imagem \(url.lastPathComponent).") }
        pictures[key] = made
        return made
    }

    static func isImage(_ path: String) -> Bool { Paths.imageExtensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased()) }

    /// Junta tudo o que um vídeo precisa para ser montado.
    private func sources(_ o: VideoOptions, _ url: URL, _ info: VideoInfo, cover: String?) async throws -> VideoSources {
        var s = VideoSources()
        s.main = url.path
        s.info = info
        if o.mode == .clean { return s }
        if let cover {
            let p = try await picture(cover, opaque: true)
            s.cover = p.path
            s.coverSize = p.size
        }
        if o.usesEnd, let end = o.endFile {
            if Self.isImage(end) {
                let p = try await picture(end, opaque: true)
                s.end = p.path
                s.endSize = p.size
            } else {
                let key = Self.stamp(end)
                let found: VideoInfo
                if let hit = ends[key] { found = hit } else { found = try await VideoTools.probe(end) }
                ends[key] = found
                if let p = VideoPlan.problem(found, .edit) { throw VideoFailure("Vídeo final: " + p) }
                s.end = end
                s.endInfo = found
            }
        }
        if o.usesLogo, let logo = o.logoFile { s.logo = try await picture(logo, opaque: false).path }
        if o.usesMusic, let music = o.musicFile {
            guard FileManager.default.fileExists(atPath: music) else { throw VideoFailure("A trilha não está mais no lugar.") }
            s.music = music
        }
        return s
    }

    /// Capa do vídeo na posição `index` (a partir de 0), versão `version` (a partir de 1).
    private static func cover(_ o: VideoOptions, index: Int, version: Int) -> String? {
        let covers = o.covers
        if covers.isEmpty { return nil }
        return o.coverUse == .all ? covers[min(max(version - 1, 0), covers.count - 1)] : covers[index % covers.count]
    }

    // MARK: - Fila

    /// Por que o lote não pode começar, ou nil.
    var blocker: String? {
        outputFolder == nil ? "Falta escolher a pasta de saída, na seção Saída." : options.missing
    }

    private struct Work: Sendable {
        let id: UUID
        let url: URL
        let cover: String?
        let name: String
    }

    func start() {
        guard !running, !items.isEmpty else { return }
        if let why = blocker { notice = why; return }
        guard VideoTools.available else { notice = "Não encontrei o FFmpeg junto do app. Instale o IMP Criativos de novo."; return }
        guard let base = outputFolder else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        let dest = base.appendingPathComponent("videos_\(f.string(from: Date()))", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        } catch {
            notice = "Não consegui criar a pasta de saída: \(error.localizedDescription)"
            return
        }

        clipTask?.cancel()
        resetResults()
        notice = nil
        lastRunFolder = dest
        running = true
        cancelling = false

        let o = options
        let versions = o.versions
        var used = Set<String>()
        var jobs: [Work] = []
        for (i, item) in items.enumerated() {
            for v in 1...versions {
                let name = VideoNames.base(index: i + 1, total: items.count, options: o, original: item.url.deletingPathExtension().lastPathComponent,
                                           cover: versions > 1 ? v : nil)
                jobs.append(Work(id: item.id, url: item.url, cover: Self.cover(o, index: i, version: v), name: VideoNames.unique(name, &used)))
            }
        }
        totalOutputs = jobs.count
        let cap = Self.concurrency
        let started = Date()
        AppLog.info(.exportacao, "Editor de vídeo: \(items.count) vídeo(s) → \(jobs.count) arquivo(s) em \(dest.lastPathComponent)", details: Self.summary(o))

        runTask = Task { [weak self] in
            await BoundedParallel.run(jobs, limit: { cap }, work: { job -> Void? in
                await self?.work(job, o, dest, versions)
                return nil
            }, followUp: { (_: Void) in })
            self?.finishRun(started: started)
        }
    }

    private func work(_ job: Work, _ o: VideoOptions, _ dest: URL, _ versions: Int) async {
        guard !Task.isCancelled else { return }
        update(job.id) { if $0.status == .pending { $0.status = .processing } }
        do {
            let (output, summary) = try await process(job, o, dest, versions)
            update(job.id, written: true) {
                $0.doneVersions += 1
                $0.progress = Double($0.doneVersions) / Double(versions)
                if $0.output == nil {
                    $0.output = output
                    $0.summary = summary
                }
                if $0.doneVersions >= versions, $0.status == .processing { $0.status = .done }
            }
        } catch is CancellationError {
            return
        } catch {
            let msg = error.localizedDescription
            update(job.id, written: false) { $0.status = .failed(msg) }
        }
    }

    private func process(_ job: Work, _ o: VideoOptions, _ dest: URL, _ versions: Int) async throws -> (URL, String) {
        let info: VideoInfo
        if let known = items.first(where: { $0.id == job.id })?.info { info = known } else { info = try await VideoTools.probe(job.url.path) }
        if let problem = VideoPlan.problem(info, o.mode) { throw VideoFailure(problem) }
        let s = try await sources(o, job.url, info, cover: job.cover)
        let clean = o.mode == .clean
        let output = dest.appendingPathComponent(job.name + "." + (clean ? VideoPlan.cleanContainer(info).ext : "mp4"))
        let duration = clean ? info.duration : try VideoPlan.plan(o, s).duration
        let id = job.id
        let throttle = Throttle()
        try await VideoTools.write(output, duration: duration, onProgress: { p in
            guard throttle.pass() else { return }
            Task { @MainActor [weak self] in self?.tick(id, p, versions) }
        }) { temp in
            try clean ? VideoPlan.clean(info, input: job.url.path, to: temp) : VideoPlan.render(o, s, to: temp)
        }
        if !clean, s.cover != nil, o.coverImage {
            let jpg = dest.appendingPathComponent(job.name + (versions > 1 ? ".jpg" : "_capa.jpg"))
            try await VideoTools.write(jpg, duration: 0) { VideoPlan.coverImage(o, s, to: $0) }
        }
        let bytes = ((try? FileManager.default.attributesOfItem(atPath: output.path))?[.size] as? NSNumber)?.int64Value ?? 0
        return (output, try VideoPlan.describe(o, s) + " · " + VideoPlan.megabytes(bytes))
    }

    /// Deixa passar no máximo 5 avisos de progresso por segundo.
    private final class Throttle: @unchecked Sendable {
        private let lock = NSLock()
        private var last = Date.distantPast
        func pass() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard Date().timeIntervalSince(last) >= 0.2 else { return false }
            last = Date()
            return true
        }
    }

    private func tick(_ id: UUID, _ p: Double, _ versions: Int) {
        guard running, let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].progress = max(items[i].progress, min(1, (Double(items[i].doneVersions) + p) / Double(versions)))
    }

    /// As opções em uma linha, para o Histórico.
    static func summary(_ o: VideoOptions) -> String {
        if o.mode == .clean { return "Só limpar: sem metadados, hash novo, sem recodificar" }
        var parts = ["Formato: \(o.format.label) (\(o.fit.label))"]
        if !o.covers.isEmpty { parts.append("Capas: \(o.covers.count) (\(o.coverTime.label))") }
        if o.usesEnd { parts.append("Final: \(URL(fileURLWithPath: o.endFile ?? "").lastPathComponent) (\(o.join.label))") }
        if o.limit != .none { parts.append("Limite: \(o.limit.label)") }
        if o.usesLogo { parts.append("Logo ou selo") }
        parts.append("Som: \(o.sound.label)")
        parts.append("Qualidade: \(o.quality.label)")
        parts.append(o.cleanMetadata ? "hash novo, sem metadados" : "metadados mantidos")
        return parts.joined(separator: " · ")
    }

    func cancel() {
        guard running else { return }
        cancelling = true
        runTask?.cancel()
    }

    private func update(_ id: UUID, written: Bool? = nil, _ change: (inout Item) -> Void) {
        if let written {
            processedOutputs += 1
            if written { writtenOutputs += 1 }
        }
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
    }

    private func finishRun(started: Date) {
        for i in items.indices where !items[i].status.isFinished { items[i].status = .cancelled }
        let wasCancelled = cancelling
        running = false
        cancelling = false
        runTask = nil
        let seconds = Int(Date().timeIntervalSince(started).rounded())
        let done = doneCount, failed = failedCount
        var text = totalOutputs > items.count
            ? "\(writtenOutputs) de \(totalOutputs) arquivos (\(done) de \(items.count) vídeos completos) em \(seconds)s"
            : "\(done) de \(items.count) vídeos prontos em \(seconds)s"
        if failed > 0 { text += " · \(failed) com erro" }
        if wasCancelled { text += " · lote cancelado" }
        notice = text + "."
        let failures = items.compactMap { item -> String? in
            if case let .failed(msg) = item.status { return "\(item.url.lastPathComponent): \(msg)" } else { return nil }
        }
        if failed > 0 || wasCancelled {
            AppLog.warning(.exportacao, "Editor de vídeo: \(text)", details: failures.isEmpty ? nil : failures.joined(separator: "\n"))
        } else {
            AppLog.success(.exportacao, "Editor de vídeo: \(text)", details: lastRunFolder?.path)
        }
        if !NSApp.isActive { Notifier.post(title: "Editor de vídeo", body: text) }
    }

    // MARK: - ZIP

    /// Junta a pasta do último lote num .zip com o `ditto` do macOS.
    func makeZip() {
        guard !running, !zipping, let folder = lastRunFolder else { return }
        guard let target = Pickers.saveFile(title: "Salvar ZIP dos vídeos", name: folder.lastPathComponent + ".zip") else { return }
        zipping = true
        Task {
            let failure: String? = await Task.detached(priority: .userInitiated) { () -> String? in
                try? FileManager.default.removeItem(at: target)
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                // vídeo já é comprimido: só junta, sem gastar tempo comprimindo de novo
                process.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--keepParent", "--zlibCompressionLevel", "0", folder.path, target.path]
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    process.waitUntilExit()
                } catch {
                    return error.localizedDescription
                }
                return process.terminationStatus == 0 ? nil : "código \(process.terminationStatus)"
            }.value
            zipping = false
            if let failure {
                notice = "Não consegui criar o ZIP: \(failure)"
                AppLog.error(.exportacao, "Editor de vídeo: falha ao criar o ZIP", details: failure)
            } else {
                notice = "ZIP salvo: \(target.lastPathComponent)"
                AppInfo.reveal(target)
            }
        }
    }

    // MARK: - Prévia

    /// Redesenha o antes/depois do vídeo selecionado com as opções atuais.
    func refreshPreview() {
        previewTask?.cancel()
        let position = items.firstIndex { $0.id == selectedID }
        guard let index = position, let info = items[index].info, items[index].problem == nil else {
            previewBefore = nil
            previewAfter = nil
            previewSummary = ""
            previewNotes = []
            previewError = position.flatMap { items[$0].problem }
            previewLoading = position != nil && previewError == nil
            return
        }
        let url = items[index].url
        let o = options
        let moment = previewMoment
        let time = previewTime
        let cover = Self.cover(o, index: index, version: previewCover)
        previewLoading = true
        previewTask = Task { [weak self] in
            // espera um instante: arrastar um controle não redesenha a cada passo
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, let self else { return }
            var before: CGImage?, after: CGImage?
            var summary = "", notes: [String] = [], failure: String?
            do {
                let at = o.mode == .clean ? time : o.trimStart + time * o.speed
                before = ImageTools.cgImage(from: try await VideoTools.run("ffmpeg", VideoPlan.sourceFrame(info, input: url.path, time: at, maxSide: 960)))
                if let problem = VideoPlan.problem(info, o.mode) { throw VideoFailure(problem) }
                let s = try await self.sources(o, url, info, cover: cover)
                summary = try VideoPlan.describe(o, s)
                notes = try VideoPlan.notes(o, s)
                if o.mode == .clean {
                    after = before
                } else {
                    let args = VideoPlan.resultFrame(moment, o, s, time: moment == .end ? 0.5 : time)
                    after = ImageTools.cgImage(from: try await VideoTools.run("ffmpeg", args))
                }
            } catch is CancellationError {
                return
            } catch {
                failure = error.localizedDescription
            }
            guard !Task.isCancelled else { return }
            self.previewBefore = before
            self.previewAfter = after
            self.previewSummary = summary
            self.previewNotes = notes
            self.previewError = failure
            self.previewLoading = false
        }
    }

    // MARK: - Assistir prévia

    /// Monta o vídeo selecionado em tamanho reduzido, com capa, final, som e tudo o mais.
    func makeClip() {
        dropClip()
        guard let index = items.firstIndex(where: { $0.id == selectedID }), let info = items[index].info else { return }
        let url = items[index].url
        let o = options
        let cover = Self.cover(o, index: index, version: previewCover)
        clipLoading = true
        clipProgress = 0
        clipTask = Task { [weak self] in
            guard let self else { return }
            do {
                if let problem = VideoPlan.problem(info, .edit) { throw VideoFailure(problem) }
                let s = try await self.sources(o, url, info, cover: cover)
                var plain = o
                if o.mode == .clean {
                    plain = VideoOptions()
                    plain.format = .original
                }
                let target = Self.tempFolder.appendingPathComponent("previa_\(UUID().uuidString).mp4")
                let ready = plain
                let throttle = Throttle()
                try await VideoTools.write(target, duration: try VideoPlan.plan(ready, s).duration, onProgress: { p in
                    guard throttle.pass() else { return }
                    Task { @MainActor [weak self] in self?.clipProgress = p }
                }) { try VideoPlan.render(ready, s, to: $0, preview: true) }
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: target)
                    return
                }
                self.clipURL = target
            } catch is CancellationError {
                return
            } catch {
                self.clipError = error.localizedDescription
            }
            self.clipLoading = false
        }
    }

    /// Para a montagem e apaga a prévia (ao fechar a janela).
    func dropClip() {
        clipTask?.cancel()
        clipTask = nil
        if let old = clipURL { try? FileManager.default.removeItem(at: old) }
        clipURL = nil
        clipLoading = false
        clipError = nil
    }

    /// Ao sair do app: para os processos do FFmpeg e apaga os parciais e provisórios.
    func stopForQuit() {
        previewTask?.cancel()
        clipTask?.cancel()
        runTask?.cancel()
        if running, let folder = lastRunFolder {
            // dá tempo de os processos morrerem antes de apagar o que ficou pela metade
            Thread.sleep(forTimeInterval: 0.3)
            for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "parcial" {
                try? FileManager.default.removeItem(at: f)
            }
        }
        try? FileManager.default.removeItem(at: Self.tempFolder)
    }
}
