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

        if let job = model.jobs.jobs.first {
            model.selection = .job(job.id)
            await shot(window, "08-lote", folder)
        }
        model.selection = .logs
        await pause(5)
        await shot(window, "09-historico", folder)
        tree(window)
        window.setFrame(NSRect(x: 0, y: 0, width: 1300, height: 700), display: true)
        await shot(window, "09-historico-b", folder)
        tree(window)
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
        print("TOUR pronto")
        exit(0)
    }

    private static func tree(_ window: NSWindow) {
        print("TOUR janela \(window.frame) tela \(NSScreen.main?.frame ?? .zero)")
        func walk(_ v: NSView, _ d: Int) {
            if d > 9 { return }
            print("TOUR " + String(repeating: "  ", count: d) + "\(type(of: v)) \(v.frame)\(v.isHidden ? " escondida" : "")".prefix(170))
            v.subviews.forEach { walk($0, d + 1) }
        }
        window.contentView.map { walk($0, 0) }
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func scrollToEnd(_ window: NSWindow) {
        func find(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? [] + v.subviews.flatMap(find) }
        guard let root = window.contentView else { return }
        let big = find(root).max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
        guard let sv = big, let doc = sv.documentView else { return }
        doc.scroll(NSPoint(x: 0, y: doc.isFlipped ? doc.frame.height : 0))
    }

    private static func shot(_ window: NSWindow, _ name: String, _ folder: URL) async {
        await pause(1.4)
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
