import Foundation
import CoreGraphics
import CoreText
import ImageIO

/// 1.0.0-beta.33: textos do Editor de vídeo. As opções e as contas são as mesmas de VideoText.cs (Windows); só o desenho das letras
/// usa o que cada sistema oferece (CoreText aqui, SkiaSharp lá), com as mesmas fontes.
enum VideoFont: String, CaseIterable, Identifiable, Codable {
    case impact, tall, modern, fun, hand, script
    var id: String { rawValue }

    var label: String {
        switch self {
        case .impact: return "Impacto"
        case .tall: return "Alta"
        case .modern: return "Moderna"
        case .fun: return "Divertida"
        case .hand: return "Manuscrita"
        case .script: return "Cursiva"
        }
    }

    /// Arquivo em Resources/Fonts (licença OFL, ver docs/TERCEIROS.md).
    var file: String {
        switch self {
        case .impact: return "Anton-Regular"
        case .tall: return "BebasNeue-Regular"
        case .modern: return "Poppins-Bold"
        case .fun: return "LilitaOne-Regular"
        case .hand: return "CaveatBrush-Regular"
        case .script: return "Pacifico-Regular"
        }
    }

    /// Altura das maiúsculas, em partes do corpo da fonte. Serve para todas parecerem do mesmo tamanho.
    var cap: Double {
        switch self {
        case .impact: return 0.86
        case .hand: return 0.64
        case .script: return 0.88
        case .tall, .modern, .fun: return 0.70
        }
    }

    /// Distância entre as linhas, em partes do tamanho do texto.
    var pitch: Double {
        switch self {
        case .impact, .tall: return 0.96
        case .modern: return 1.10
        case .fun, .hand: return 1.02
        case .script: return 1.20
        }
    }
}

/// Os três textos que cabem na tela.
enum VideoTextSlot: String, CaseIterable, Identifiable {
    case title, call, cta
    var id: String { rawValue }

    var label: String {
        switch self {
        case .title: return "Título"
        case .call: return "Chamada"
        case .cta: return "CTA"
        }
    }

    var hint: String {
        switch self {
        case .title: return "O gancho, grande e no alto da tela."
        case .call: return "Uma frase de apoio, no meio da tela."
        case .cta: return "O convite para agir, numa faixa colorida."
        }
    }

    /// Como aparece no nome do arquivo: `_titulo2`.
    var tag: String {
        switch self {
        case .title: return "titulo"
        case .call: return "chamada"
        case .cta: return "cta"
        }
    }
}

/// 1.0.0-beta.35: como o texto entra na tela. Depois da entrada ele fica parado.
enum VideoTextEntry: String, CaseIterable, Identifiable, Codable {
    case none, slide, bounce
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Aparecer"
        case .slide: return "Deslizar"
        case .bounce: return "Salto"
        }
    }
}

/// Um texto da tela: as variações escritas e o estilo, que vale para todas elas.
struct VideoTextLayer: Codable, Equatable {
    var enabled = false
    /// Uma versão do vídeo por texto.
    var texts = [""]
    var font: VideoFont = .modern
    /// Tamanho das letras, em % do lado menor do vídeo.
    var size = 7.0
    var uppercase = false
    var color = RGBColor(r: 1, g: 1, b: 1)
    var gradient = false
    var color2 = RGBColor(r: 1, g: 0.8, b: 0.1)
    /// Textura dentro das letras.
    var textureLevel: VideoLevel = .off
    var texture: VideoTextTexture = .metal
    var textureAmount = 50.0
    /// Espaço a mais entre as letras, em % do tamanho.
    var spacing = 0.0
    /// Grossura do contorno, em % do tamanho.
    var stroke = 0.0
    var strokeColor = RGBColor.black
    var shadow = true
    var box = false
    var boxColor = RGBColor.black
    /// Inclinação em graus (positivo sobe para a direita).
    var angle = 0.0
    /// 0 = no alto da área, 100 = embaixo.
    var position = 50.0
    /// Segundo do vídeo principal em que o texto entra.
    var start = 0.0
    /// Quanto tempo fica na tela; 0 = até o fim.
    var seconds = 0.0
    var fade = false
    var entry: VideoTextEntry = .none

    static let maxTexts = 5
    static let sizeRange: ClosedRange<Double> = 3...25
    static let spacingRange: ClosedRange<Double> = -5...30
    static let strokeRange: ClosedRange<Double> = 0...15
    static let angleRange: ClosedRange<Double> = -15...15
    static let positionRange: ClosedRange<Double> = 0...100
    static let timeRange: ClosedRange<Double> = 0...30

    /// Estilo de fábrica de cada texto.
    static func standard(_ slot: VideoTextSlot) -> VideoTextLayer {
        var l = VideoTextLayer()
        switch slot {
        case .title:
            l.font = .impact
            l.size = 13
            l.uppercase = true
            l.stroke = 6
            l.position = 0
        case .call:
            l.box = true
        case .cta:
            l.size = 8
            l.uppercase = true
            l.box = true
            l.boxColor = RGBColor(r: 0.9, g: 0.1, b: 0.1)
            l.position = 100
        }
        return l
    }

    /// Os textos escritos de verdade (sem os campos vazios).
    var written: [String] {
        texts.prefix(Self.maxTexts).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    init() {}

    // Leitura tolerante, como em VideoOptions.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        enabled = v(.enabled, enabled)
        texts = v(.texts, texts)
        font = v(.font, font)
        size = v(.size, size)
        uppercase = v(.uppercase, uppercase)
        color = v(.color, color)
        gradient = v(.gradient, gradient)
        color2 = v(.color2, color2)
        textureLevel = v(.textureLevel, textureLevel)
        texture = v(.texture, texture)
        textureAmount = v(.textureAmount, textureAmount)
        spacing = v(.spacing, spacing)
        stroke = v(.stroke, stroke)
        strokeColor = v(.strokeColor, strokeColor)
        shadow = v(.shadow, shadow)
        box = v(.box, box)
        boxColor = v(.boxColor, boxColor)
        angle = v(.angle, angle)
        position = v(.position, position)
        start = v(.start, start)
        seconds = v(.seconds, seconds)
        fade = v(.fade, fade)
        entry = v(.entry, entry)
    }
}

/// Um texto já desenhado (PNG transparente, no tamanho da saída), pronto para o FFmpeg.
struct VideoTextPicture {
    var path = ""
    var size = VideoSources.Size()
    var layer = VideoTextLayer()
    var slot: VideoTextSlot = .title
}

enum VideoText {
    typealias Size = VideoSources.Size

    /// Faixa da tela em que os textos podem ficar.
    static func area(_ frame: Size, safe: Bool) -> (top: Double, height: Double, width: Double) {
        let w = Double(frame.w), h = Double(frame.h)
        return safe && VideoPlan.hasSafeArea(frame) ? (h * 0.14, h * 0.51, w * 0.88) : (h * 0.04, h * 0.92, w * 0.92)
    }

    /// Quebra o texto em linhas que cabem em `width`. As quebras da pessoa são mantidas; palavra maior que a linha fica sozinha.
    static func wrap(_ text: String, width: Double, measure: (String) -> Double) -> [String] {
        var lines: [String] = []
        for paragraph in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            var line = ""
            for word in paragraph.split(separator: " ") {
                let longer = line.isEmpty ? String(word) : line + " " + word
                if line.isEmpty || measure(longer) <= width { line = longer } else {
                    lines.append(line)
                    line = String(word)
                }
            }
            lines.append(line)
        }
        while lines.last == "" { lines.removeLast() }
        while lines.first == "" { lines.removeFirst() }
        return lines
    }

    /// Medidas do bloco de texto depois de caber na tela.
    struct Layout: Equatable {
        var lines: [String] = []
        /// Tamanho do texto em pixels (a altura das maiúsculas é 0,7 dele).
        var size = 0.0
        var width = 0.0
        var height = 0.0
        var padX = 0.0
        var padY = 0.0
    }

    /// Diminui a letra até o bloco caber na área (na largura, na altura e com a inclinação). `measure` devolve a largura de uma linha num tamanho.
    static func layout(_ text: String, _ l: VideoTextLayer, _ frame: Size, safe: Bool, measure: (String, Double) -> Double) -> Layout {
        let room = area(frame, safe: safe)
        let a = abs(l.angle) * Double.pi / 180
        var size = Double(min(frame.w, frame.h)) * l.size / 100
        var out = Layout()
        for _ in 0..<60 {
            let edge = size * l.stroke / 100
            let padX = l.box ? size * 0.42 : edge, padY = l.box ? size * 0.36 : edge
            let lines = wrap(text, width: room.width - padX * 2) { measure($0, size) }
            let widest = lines.map { measure($0, size) }.max() ?? 0
            let w = widest + padX * 2
            let h = size * (0.7 + l.font.pitch * Double(max(lines.count - 1, 0))) + padY * 2
            out = Layout(lines: lines, size: size, width: w, height: h, padX: padX, padY: padY)
            if w * cos(a) + h * sin(a) <= room.width + 0.5, w * sin(a) + h * cos(a) <= room.height * 0.9 { break }
            size *= 0.94
        }
        return out
    }

    // MARK: - Desenho (CoreText)

    /// Pasta das fontes: a do app ou, em desenvolvimento e nos testes, a do projeto.
    private static func fontURL(_ font: VideoFont) -> URL? {
        if let url = Bundle.main.url(forResource: font.file, withExtension: "ttf") { return url }
        #if DEBUG
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Fonts/\(font.file).ttf")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        #endif
        return nil
    }

    private static let lock = NSLock()
    private static var loaded: [VideoFont: CGFont] = [:]

    static func load(_ font: VideoFont) -> CGFont? {
        lock.lock()
        defer { lock.unlock() }
        if let hit = loaded[font] { return hit }
        guard let url = fontURL(font), let data = CGDataProvider(url: url as CFURL), let made = CGFont(data) else { return nil }
        loaded[font] = made
        return made
    }

    private static var skins: [VideoTextTexture: CGImage] = [:]

    private static func load(_ texture: VideoTextTexture) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        if let hit = skins[texture] { return hit }
        guard let url = VideoTextures.url(texture.file), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let made = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        skins[texture] = made
        return made
    }

    private static func line(_ text: String, _ l: VideoTextLayer, _ base: CGFont, _ size: Double) -> (line: CTLine, width: Double) {
        let gap = size * l.spacing / 100
        let font = CTFontCreateWithGraphicsFont(base, size * 0.7 / l.font.cap, nil, nil)
        var marks: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            // a cor de cada letra é pintada depois; aqui só importa para os emojis
            .init(kCTForegroundColorAttributeName as String): cg(l.color),
        ]
        if gap != 0 {
            marks[.init(kCTKernAttributeName as String)] = gap
            marks[.init(kCTLigatureAttributeName as String)] = 0
        }
        let made = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: marks))
        let width = CTLineGetTypographicBounds(made, nil, nil, nil)
        // o espaço depois da última letra não conta
        return (made, text.isEmpty ? 0 : max(0, width - gap))
    }

    private static func cg(_ c: RGBColor, _ alpha: Double = 1) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha) }

    /// Desenha o texto num quadro de `frame` e devolve só a parte pintada, com fundo transparente. Nil se não houver nada para desenhar.
    static func draw(_ text: String, _ l: VideoTextLayer, frame: Size, safe: Bool) throws -> CGImage? {
        guard let base = load(l.font) else { throw VideoFailure("Não encontrei a fonte \(l.font.label) no app. Instale o IMP Criativos de novo.") }
        let clean = (l.uppercase ? text.uppercased(with: Locale(identifier: "pt_BR")) : text).precomposedStringWithCanonicalMapping
        let m = layout(clean, l, frame, safe: safe) { line($0, l, base, $1).width }
        guard !m.lines.isEmpty, m.size > 0 else { return nil }

        // folga para acentos, pernas das letras, sombra e inclinação
        let slack = m.size * 1.2
        let side = Int((max(m.width, 1) + m.height + slack * 2).rounded(.up))
        let w = min(side + side % 2, frame.w * 2), h = min(Int((m.height + m.width * sin(abs(l.angle) * .pi / 180) + slack * 2).rounded(.up)), frame.h * 2)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: Double(w) / 2, y: Double(h) / 2)
        ctx.rotate(by: l.angle * .pi / 180)
        if l.shadow { ctx.setShadow(offset: CGSize(width: 0, height: -m.size * 0.05), blur: m.size * 0.14, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.6)) }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        // as sombras das partes não se somam: valem para o conjunto
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        if l.box {
            let r = min(m.size * 0.3, m.height / 2)
            ctx.setFillColor(cg(l.boxColor))
            ctx.addPath(CGPath(roundedRect: CGRect(x: -m.width / 2, y: -m.height / 2, width: m.width, height: m.height), cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.fillPath()
        }

        struct Row {
            let path = CGMutablePath()
            var emoji: [(run: CTRun, x: Double, y: Double)] = []
            var base = 0.0
        }
        var rows: [Row] = []
        for (i, text) in m.lines.enumerated() {
            let made = line(text, l, base, m.size)
            var row = Row()
            let x = -made.width / 2
            row.base = m.height / 2 - m.padY - m.size * 0.7 - m.size * l.font.pitch * Double(i)
            for run in CTLineGetGlyphRuns(made.line) as? [CTRun] ?? [] {
                let marks = CTRunGetAttributes(run) as NSDictionary
                guard let value = marks[kCTFontAttributeName] else { continue }
                let font = value as! CTFont
                if CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs) {
                    row.emoji.append((run, x, row.base))
                    continue
                }
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var points = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
                CTRunGetPositions(run, CFRange(location: 0, length: 0), &points)
                for (g, p) in zip(glyphs, points) {
                    guard let shape = CTFontCreatePathForGlyph(font, g, nil) else { continue }
                    row.path.addPath(shape, transform: CGAffineTransform(translationX: x + p.x, y: row.base + p.y))
                }
            }
            rows.append(row)
        }
        let depth = l.textureLevel.amount(l.textureAmount) / 100
        let skin = depth > 0 ? load(l.texture) : nil
        if l.stroke > 0 {
            ctx.setStrokeColor(cg(l.strokeColor))
            ctx.setLineWidth(m.size * l.stroke / 100 * 2)
            ctx.setLineJoin(.round)
            for row in rows {
                ctx.addPath(row.path)
                ctx.strokePath()
            }
        }
        for row in rows {
            // linha só com emoji: recortar por um desenho vazio não recorta nada e o degradê cobriria a tela
            if l.gradient, !row.path.isEmpty, let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [cg(l.color), cg(l.color2)] as CFArray, locations: [0, 1]) {
                ctx.saveGState()
                ctx.addPath(row.path)
                ctx.clip()
                ctx.drawLinearGradient(shade, start: CGPoint(x: 0, y: row.base + m.size * 0.7), end: CGPoint(x: 0, y: row.base),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                ctx.restoreGState()
            } else {
                ctx.setFillColor(cg(l.color))
                ctx.addPath(row.path)
                ctx.fillPath()
            }
            if let skin, !row.path.isEmpty {
                // a imagem tem a altura da linha, com folga para acentos e pernas, e se repete na horizontal
                let high = m.size * 1.2, wide = high * Double(skin.width) / Double(skin.height)
                ctx.saveGState()
                ctx.addPath(row.path)
                ctx.clip()
                ctx.setAlpha(0.25 + 0.75 * depth)
                var x = -m.width / 2 - m.size * 0.2
                while x < m.width / 2 + m.size * 0.2 {
                    ctx.draw(skin, in: CGRect(x: x, y: row.base - m.size * 0.25, width: wide, height: high))
                    x += wide
                }
                ctx.restoreGState()
            }
            for e in row.emoji {
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: e.x, y: e.y)
                CTRunDraw(e.run, ctx, CFRange(location: 0, length: 0))
            }
        }
        ctx.endTransparencyLayer()
        guard let image = ctx.makeImage(), let bytes = ctx.data else { return nil }
        guard let box = painted(bytes.assumingMemoryBound(to: UInt8.self), w, h) else { return nil }
        return image.cropping(to: CGRect(x: box.x, y: box.y, width: box.w, height: box.h))
    }

    /// Menor retângulo com algo pintado (4 bytes por pixel, opacidade no último).
    static func painted(_ p: UnsafePointer<UInt8>, _ w: Int, _ h: Int) -> (x: Int, y: Int, w: Int, h: Int)? {
        var left = w, right = -1, top = h, bottom = -1
        for y in 0..<h {
            let row = p + y * w * 4 + 3
            for x in 0..<w where row[x * 4] > 2 {
                if x < left { left = x }
                if x > right { right = x }
                if y < top { top = y }
                bottom = y
            }
        }
        if right < 0 { return nil }
        // número par de pixels: o vídeo não precisa redimensionar o texto
        let cw = right - left + 1, ch = bottom - top + 1
        return (left, top, min(cw + cw % 2, w - left), min(ch + ch % 2, h - top))
    }
}
