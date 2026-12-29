#if DEBUG
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 1.0.0-beta.31: conferência visual do CI (só na versão de desenvolvimento). Com a variável `IMP_SHOTS=<pasta>`,
/// o app abre cada tela com dados de exemplo, salva uma captura de cada uma e fecha.
/// É o equivalente do teste de fumaça do Windows (`SmokeTest.cs`).
@MainActor
enum ScreenshotTour {
    static var folder: URL? {
        ProcessInfo.processInfo.environment["IMP_SHOTS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func run(in folder: URL) async {
        setbuf(stdout, nil)
        print("TOUR início")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = AppModel.shared
        AppDelegate.skipQuitConfirmation = true
        await pause(1.5)
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
            print("TOUR sem janela")
            exit(1)
        }
        window.setFrame(NSRect(x: 0, y: 0, width: 1360, height: 900), display: true)
        window.makeKeyAndOrderFront(nil)

        model.selection = .home
        await shot(window, "01-inicio-vazio", folder)
        model.selection = .cleanOnly
        await shot(window, "02-limpar-logo-vazio", folder)

        let images = (0..<3).compactMap { sample($0, in: folder) }
        seed(model, images)

        model.selection = .home
        await shot(window, "03-inicio", folder)
        model.newJobDraft.files = images
        model.selection = .newJob
        await shot(window, "04-novo-lote", folder)
        scrollToEnd(window)
        await shot(window, "05-novo-lote-fim", folder)
        model.cleanDraft.files = images
        model.selection = .cleanOnly
        await shot(window, "06-limpar-logo", folder)

        let batch = StoryBatch.shared
        batch.options.setLinesEnabled(true)
        batch.add(images)
        model.selection = .storyOptimizer
        for _ in 0..<40 where batch.previewAfter == nil { await pause(0.5) }
        await shot(window, "07-camuflador", folder)

        scrollToEnd(window)
        await shot(window, "07-camuflador-fim", folder)

        // beta.37: os outros formatos de saída
        for size in [StorySize.feed, .original] {
            batch.options.size = size
            await pause(0.5)
            for _ in 0..<40 where batch.previewLoading { await pause(0.5) }
            model.selection = .home
            await pause(0.3)
            model.selection = .storyOptimizer
            await shot(window, "07-camuflador-\(size.rawValue)", folder)
        }
        batch.options.size = .story

        await video(window, model, images, folder)

        if let job = model.jobs.jobs.first {
            model.selection = .job(job.id)
            await shot(window, "08-lote", folder)
        }
        model.selection = .logs
        await pause(1)
        await shot(window, "09-historico", folder)
        for tab in SettingsTab.allCases {
            model.openSettings(tab)
            await shot(window, "10-config-\(tab.rawValue)", folder)
        }

        let prompts = NSWindow(contentViewController: NSHostingController(rootView:
            PromptsSheet(selected: .constant(model.clients.clients.first?.id))
                .environmentObject(model.clients)
                .environmentObject(model.customAxes)
                .preferredColorScheme(.dark)
                .tint(Brand.red)))
        prompts.setContentSize(NSSize(width: 1040, height: 720))
        prompts.makeKeyAndOrderFront(nil)
        await shot(prompts, "11-prompts", folder)
        print("TOUR pronto, \(failures) erro(s)")
        exit(failures == 0 ? 0 : 1)
    }

    /// 1.0.0-beta.32: Editor de vídeo com dois vídeos fabricados, duas capas, final e logo; monta a prévia e processa o lote.
    private static func video(_ window: NSWindow, _ model: AppModel, _ images: [URL], _ folder: URL) async {
        func fail(_ text: String) {
            print("TOUR ERRO vídeo: \(text)")
            failures += 1
        }
        let batch = VideoBatch.shared
        VideoEditorView.stylesOpenAtStart = [.title]
        model.selection = .videoEditor
        await shot(window, "12-editor-de-video-vazio", folder)
        guard VideoTools.available else { return fail("ffmpeg não está junto do app") }
        func make(_ name: String, _ size: String, _ seconds: Int, sound: Bool) async throws -> URL {
            let url = folder.appendingPathComponent(name)
            var a = ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=s=\(size):r=30:d=\(seconds)"]
            if sound { a += ["-f", "lavfi", "-i", "sine=440:d=\(seconds)"] }
            a += ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p"]
            if sound { a += ["-c:a", "aac"] }
            try await VideoTools.run("ffmpeg", a + ["-metadata", "title=SEGREDO", url.path])
            return url
        }
        do {
            let videos = [try await make("anuncio vertical.mp4", "720x1280", 4, sound: true), try await make("anuncio horizontal.mp4", "1280x720", 3, sound: false)]
            let end = try await make("final.mp4", "1080x1920", 2, sound: true)
            batch.outputFolder = Paths.ensure(folder.appendingPathComponent("videos", isDirectory: true))
            batch.add(videos)
            var o = VideoOptions()
            o.coverEnabled = true
            o.coverFiles = images.prefix(2).map(\.path)
            o.coverImage = true
            o.endEnabled = true
            o.endFile = end.path
            o.logoEnabled = true
            o.logoFile = images[1].path
            o.logoSize = 15
            o.title.enabled = true
            o.title.texts = ["Ganhe giros grátis 🎰", "Só hoje: bônus em dobro"]
            o.title.gradient = true
            o.call.enabled = true
            o.call.texts = ["Cadastro em 1 minuto"]
            o.call.font = .hand
            o.cta.enabled = true
            o.cta.texts = ["Jogue agora"]
            o.cta.start = 0.5
            o.cta.fade = true
            o.title.textureLevel = .moderate
            o.finish = .moderate
            o.film.level = .custom
            o.film.grain = 30
            // 1.0.0-beta.35: 2 capas × 2 aberturas × 2 títulos = 8 combinações, 4 sorteadas para cada vídeo
            o.moreStarts = [1]
            o.draw = true
            o.drawCount = 4
            o.seed = "2026"
            o.title.entry = .bounce
            o.cta.entry = .slide
            batch.options = o
            batch.savePreset("Cliente de exemplo")
            if batch.presets.count != 1 { fail("preset não foi salvo") }
        } catch {
            return fail(error.localizedDescription)
        }
        for _ in 0..<80 where batch.previewAfter == nil && batch.previewError == nil { await pause(0.25) }
        if batch.previewAfter == nil { fail("prévia: \(batch.previewError ?? "não ficou pronta")") }
        await shot(window, "13-editor-de-video", folder)
        for (i, part) in [0.16, 0.32, 0.48, 0.64, 0.8].enumerated() {
            scroll(window, to: part)
            await shot(window, "14-editor-de-video-meio\(i + 1)", folder)
        }
        scrollToEnd(window)
        await shot(window, "15-editor-de-video-fim", folder)

        let player = NSWindow(contentViewController: NSHostingController(rootView: VideoPreviewSheet().preferredColorScheme(.dark).tint(Brand.red)))
        player.makeKeyAndOrderFront(nil)
        for _ in 0..<240 where batch.clipURL == nil && batch.clipError == nil { await pause(0.25) }
        if batch.clipURL == nil { fail("Assistir prévia: \(batch.clipError ?? "não ficou pronta")") }
        await shot(player, "16-assistir-previa", folder)
        player.close()
        await pause(0.5)

        window.makeKeyAndOrderFront(nil)
        batch.start()
        for _ in 0..<1600 where batch.running { await pause(0.25) }
        scroll(window, to: 0)
        await shot(window, "17-editor-de-video-pronto", folder)
        print("TOUR vídeo: \(batch.notice ?? "")")
        if batch.writtenOutputs != 8 { fail("gravou \(batch.writtenOutputs) de 8 arquivos") }
        if batch.report.count != 8 || !batch.report.allSatisfy(\.fine) { fail("relatório: \(batch.report.map { "\($0.output): \($0.metadata)" })") }
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: VideoReportSheet().preferredColorScheme(.dark).tint(Brand.red)))
        sheet.makeKeyAndOrderFront(nil)
        await shot(sheet, "18-relatorio-do-lote", folder)
        sheet.close()
        window.makeKeyAndOrderFront(nil)
        let made = (try? FileManager.default.contentsOfDirectory(at: batch.lastRunFolder ?? folder, includingPropertiesForKeys: nil)) ?? []
        for url in made where url.pathExtension == "mp4" {
            let info = try? await VideoTools.probe(url.path)
            print("TOUR vídeo \(url.lastPathComponent): \(info.map(VideoPlan.describe) ?? "ilegível")")
            if info?.width != 1080 || info?.height != 1920 { fail("\(url.lastPathComponent) com o tamanho errado") }
        }
        if made.filter({ $0.pathExtension == "jpg" }).count != 4 { fail("faltaram as capas em JPG") }
        if !made.contains(where: { $0.lastPathComponent == VideoReport.fileName }) { fail("faltou a planilha do relatório") }
        // um quadro do resultado, para conferir o desenho dos textos
        if !batch.report.allSatisfy({ $0.applied.count == VideoReport.columns.count && $0.applied[0].hasPrefix("2026") }) { fail("relatório sem a seed ou as opções de cada versão") }
        let names = made.map(\.lastPathComponent).filter { $0.hasSuffix(".mp4") }.sorted()
        if !names.allSatisfy({ $0.contains("_abertura") && $0.contains("_titulo") }) { fail("nomes sem a abertura: \(names)") }
        if let first = made.first(where: { $0.lastPathComponent == names.first }) {
            _ = try? await VideoTools.run("ffmpeg", ["-v", "error", "-y", "-ss", "2", "-i", first.path, "-frames:v", "1", "-c:v", "png", "-f", "image2", "-update", "1",
                                                     folder.appendingPathComponent("19-quadro-do-video.png").path])
        }
    }

    /// Uma tela que exige mais altura que a janela empurra o menu e o conteúdo para fora da vista.
    private static func check(_ window: NSWindow, _ name: String) {
        guard let root = window.contentView else { return }
        for v in root.subviews where v.frame.height > root.bounds.height + 1 {
            print("TOUR ERRO \(name): conteúdo com \(Int(v.frame.height)) px numa janela de \(Int(root.bounds.height)) px")
            failures += 1
        }
    }

    private static var failures = 0

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func scrollToEnd(_ window: NSWindow) { scroll(window, to: 1) }

    /// Rola a maior área da janela (0 = topo, 1 = fim).
    private static func scroll(_ window: NSWindow, to part: CGFloat) {
        func find(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? [] + v.subviews.flatMap(find) }
        guard let root = window.contentView else { return }
        let big = find(root).max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
        guard let sv = big, let doc = sv.documentView else { return }
        let room = max(0, doc.frame.height - sv.contentView.bounds.height)
        doc.scroll(NSPoint(x: 0, y: doc.isFlipped ? room * part : room * (1 - part)))
    }

    private static func shot(_ window: NSWindow, _ name: String, _ folder: URL) async {
        await pause(1.4)
        check(window, name)
        let url = folder.appendingPathComponent("\(name).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
        try? p.run()
        p.waitUntilExit()
        if !FileManager.default.fileExists(atPath: url.path), let v = window.contentView,
           let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print("TOUR \(name) (sem screencapture)")
        } else {
            print("TOUR \(name)")
        }
    }

    /// Imagem fabricada: degradê com blocos claros e escuros.
    private static func sample(_ i: Int, in folder: URL) -> URL? {
        let sizes = [(1080, 1350), (1200, 1200), (1080, 1920)]
        let (w, h) = sizes[i % sizes.count]
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let base = NSColor(hue: CGFloat(i) * 0.3, saturation: 0.7, brightness: 0.6, alpha: 1).cgColor
        ctx.setFillColor(base)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        for n in 0..<6 {
            ctx.setFillColor(n % 2 == 0 ? .white : .black)
            ctx.fill(CGRect(x: w / 12, y: h / 6 + n * h / 10, width: w / 2 + n * w / 18, height: h / 20))
        }
        guard let img = ctx.makeImage(), let data = ImageTools.encode(img, as: .jpeg) else { return nil }
        let url = folder.appendingPathComponent("criativo_\(i + 1).jpg")
        try? data.write(to: url)
        return url
    }

    private static func seed(_ model: AppModel, _ images: [URL]) {
        guard let client = model.clients.clients.first, let first = images.first,
              let job = try? model.jobs.createJob(name: "Lote de exemplo", client: client, inputFolder: first.deletingLastPathComponent(),
                                                  files: images, variations: 2, cleanProvider: .gemini, variationProvider: .gemini,
                                                  analysisProvider: .gemini, sizeMode: .original, format: .png, verifyText: true) else { return }
        model.jobs.update(job.id) { j in
            j.state = .review
            for i in j.items.indices {
                j.items[i].cleanStatus = .done
                j.items[i].cleanedFile = j.items[i].originalFile
                j.items[i].cleanReview = .approved
            }
            if j.items.first?.variations.isEmpty == false {
                j.items[0].variations[0].status = .failed
                j.items[0].variations[0].error = "A IA está ocupada (503). Tente de novo em alguns minutos."
                j.items[0].variations[0].errorKind = .temporary
            }
        }
        AppLog.error(.lote, "Exemplo de erro.", details: "detalhes de exemplo", jobID: job.id, jobName: job.name)
    }
}
#endif
