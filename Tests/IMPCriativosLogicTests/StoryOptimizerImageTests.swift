import XCTest
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// Otimizador em Lote (1.0.0-beta.21): roda o motor de verdade (Core Image + libjpeg-turbo) em imagens
/// fabricadas e confere o resultado pixel a pixel. Também grava amostras em /tmp/imp-story-samples
/// (o GitHub Actions guarda essa pasta para conferência visual).
final class StoryOptimizerImageTests: XCTestCase {
    static let samples = URL(fileURLWithPath: "/tmp/imp-story-samples", isDirectory: true)
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("story-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: Self.samples, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    // MARK: - Imagens fabricadas

    private func makeImage(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: StoryOptimizer.srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(ctx)
        return ctx.makeImage()!
    }

    private func flat(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ width: Int = 1080, _ height: Int = 1920) -> CGImage {
        makeImage(width, height) { ctx in
            ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// Criativo de mentira: degradê, formas e barras brancas no lugar do texto.
    private func colorful(_ width: Int = 1600, _ height: Int = 1200) -> CGImage {
        makeImage(width, height) { ctx in
            let colors = [CGColor(srgbRed: 0.45, green: 0.05, blue: 0.6, alpha: 1), CGColor(srgbRed: 0.05, green: 0.1, blue: 0.35, alpha: 1)] as CFArray
            let gradient = CGGradient(colorsSpace: StoryOptimizer.srgb, colors: colors, locations: [0, 1])!
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0.8, blue: 0.1, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: width / 2 - 260, y: height / 2 - 260, width: 520, height: 520))
            ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.15, blue: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 80, y: 80, width: 300, height: 120))
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            for i in 0..<4 {
                ctx.fill(CGRect(x: 120, y: height - 160 - i * 70, width: width - 240 - i * 180, height: 36))
            }
        }
    }

    private func write(_ image: CGImage, _ name: String, type: UTType = .png, properties: [CFString: Any]? = nil) -> URL {
        let url = tmp.appendingPathComponent(name)
        let dst = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, image, properties as CFDictionary?)
        XCTAssertTrue(CGImageDestinationFinalize(dst))
        return url
    }

    /// RGBX 8 bits, de cima para baixo.
    private func pixels(_ ci: CIImage) throws -> [UInt8] {
        try StoryOptimizer.rasterize(ci).pixels
    }

    private func decode(_ url: URL) -> (image: CGImage, pixels: [UInt8])? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
        buf.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                                space: StoryOptimizer.srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        }
        return (img, buf)
    }

    private func pixel(_ px: [UInt8], x: Int, y: Int, width: Int = 1080) -> (r: Int, g: Int, b: Int) {
        let i = (y * width + x) * 4
        return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
    }

    private func channelStats(_ px: [UInt8], channel: Int) -> (mean: Double, sd: Double, minV: Int, maxV: Int) {
        var sum = 0.0, sq = 0.0, lo = 255, hi = 0, n = 0.0
        var i = channel
        while i < px.count {
            let v = Int(px[i])
            sum += Double(v); sq += Double(v * v); lo = min(lo, v); hi = max(hi, v); n += 1
            i += 4
        }
        let mean = sum / n
        return (mean, (sq / n - mean * mean).squareRoot(), lo, hi)
    }

    private var coverOptions: StoryOptions {
        var o = StoryOptions()
        o.fit = .cover
        return o
    }

    private func compose(_ img: CGImage, _ options: StoryOptions, _ params: StoryParams) -> CIImage {
        StoryOptimizer.compose(img, options: options, params: params, background: StoryOptimizer.backgroundColor(for: img, options: options))
    }

    // MARK: - Geometria e enquadramento

    func testNeutralParamsKeepAFlatImage() throws {
        let px = try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, StoryParams()))
        XCTAssertEqual(px.count, 1080 * 1920 * 4)
        let s = channelStats(px, channel: 1)
        XCTAssertLessThanOrEqual(s.maxV - s.minV, 1, "sem variações, a imagem lisa continua lisa")
    }

    func testRotationAndCropLeaveNoEmptyCorners() throws {
        let green = flat(0.1, 0.8, 0.2)
        for shift in [-1.0, 1.0] {
            var p = StoryParams()
            p.rotationDegrees = 0.8 * shift
            p.cropFraction = 0.015
            p.cropShiftX = shift
            p.cropShiftY = -shift
            let px = try pixels(compose(green, coverOptions, p))
            for (x, y) in [(0, 0), (1079, 0), (0, 1919), (1079, 1919)] {
                let c = pixel(px, x: x, y: y)
                XCTAssertGreaterThan(c.g, 180, "canto (\(x),\(y)) vazio com rotação \(p.rotationDegrees)")
                XCTAssertLessThan(c.r, 60)
            }
        }
    }

    func testMirrorSwapsSides() throws {
        let img = makeImage(1080, 1920) { ctx in
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 540, height: 1920))
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 540, y: 0, width: 540, height: 1920))
        }
        var p = StoryParams()
        let plain = try pixels(compose(img, coverOptions, p))
        XCTAssertGreaterThan(pixel(plain, x: 100, y: 960).r, 200)
        p.mirror = true
        let mirrored = try pixels(compose(img, coverOptions, p))
        let c = pixel(mirrored, x: 100, y: 960)
        XCTAssertGreaterThan(c.b, 200, "espelhado: o azul passa para a esquerda")
        XCTAssertLessThan(c.r, 40)
    }

    func testBlurFitFillsTopAndBottomWithTheImage() throws {
        var o = StoryOptions()
        o.fit = .blurFit
        let wide = flat(0.9, 0.5, 0.1, 1600, 900)
        let px = try pixels(compose(wide, o, StoryParams()))
        let top = pixel(px, x: 540, y: 100), bottom = pixel(px, x: 540, y: 1820), mid = pixel(px, x: 540, y: 960)
        for c in [top, bottom] {
            XCTAssertGreaterThan(c.r, 150, "o fundo é a própria imagem desfocada, não preto")
            XCTAssertLessThan(c.b, 80, "nem branco")
        }
        XCTAssertEqual(Double(mid.r), 230, accuracy: 3)
    }

    func testSolidUsesDominantColor() throws {
        var o = StoryOptions()
        o.fit = .solid
        o.solidColor = .dominant
        let img = makeImage(1600, 900) { ctx in
            ctx.setFillColor(CGColor(srgbRed: 220 / 255, green: 30 / 255, blue: 30 / 255, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 900))
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 600, y: 300, width: 300, height: 300))
        }
        let dominant = try pixels(compose(img, o, StoryParams()))
        let c = pixel(dominant, x: 10, y: 10)
        XCTAssertEqual(Double(c.r), 220, accuracy: 6)
        XCTAssertEqual(Double(c.g), 30, accuracy: 6)
        o.solidColor = .black
        let black = try pixels(compose(img, o, StoryParams()))
        XCTAssertLessThan(pixel(black, x: 10, y: 10).r, 3)
    }

    // MARK: - Cor, ruído, canal, granulação

    func testBrightnessShiftMatchesPercent() throws {
        let base = channelStats(try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, StoryParams())), channel: 0).mean
        var p = StoryParams()
        p.brightness = 0.02
        let s = channelStats(try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, p)), channel: 0)
        XCTAssertEqual(s.mean, base + 5.1, accuracy: 1.6, "+2% de brilho ≈ +5 níveis")
    }

    /// O ruído fica dentro de ±N níveis, com média no lugar (não clareia nem escurece a imagem).
    func testNoiseStaysWithinAmplitude() throws {
        let base = channelStats(try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, StoryParams())), channel: 0).mean
        var p = StoryParams()
        p.noiseAmplitude = 3
        p.noiseOffsetX = 777
        p.noiseOffsetY = 1234
        let px = try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, p))
        for channel in 0..<3 {
            let s = channelStats(px, channel: channel)
            print("ruído ±3 canal \(channel): média \(s.mean) desvio \(s.sd) min \(s.minV) max \(s.maxV)")
            XCTAssertEqual(s.mean, base, accuracy: 0.8)
            XCTAssertGreaterThan(s.sd, 1.2, "o ruído existe")
            XCTAssertLessThan(s.sd, 2.3)
            XCTAssertGreaterThanOrEqual(Double(s.minV), base - 4.5)
            XCTAssertLessThanOrEqual(Double(s.maxV), base + 4.5)
        }
    }

    func testChromaticShiftMovesOneChannelByOnePixel() throws {
        let img = makeImage(1080, 1920) { ctx in
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1080, height: 1920))
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 540, y: 0, width: 540, height: 1920))
        }
        var p = StoryParams()
        p.chromaticChannel = .red
        p.chromaticDX = 1
        let px = try pixels(compose(img, coverOptions, p))
        func edge(_ channel: Int) -> Int? {
            (0..<1079).first { x in px[(960 * 1080 + x) * 4 + channel] > 127 }
        }
        let g = try XCTUnwrap(edge(1)), r = try XCTUnwrap(edge(0)), b = try XCTUnwrap(edge(2))
        XCTAssertEqual(g, b, "verde e azul não andam")
        XCTAssertEqual(abs(r - g), 1, "vermelho anda exatamente 1px")
    }

    func testFilmGrainIsSubtle() throws {
        let base = channelStats(try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, StoryParams())), channel: 1).mean
        var p = StoryParams()
        p.grainOpacity = 0.03
        p.grainOffsetX = 50
        let s = channelStats(try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, p)), channel: 1)
        print("granulação 3%: média \(s.mean) desvio \(s.sd) min \(s.minV) max \(s.maxV)")
        XCTAssertEqual(s.mean, base, accuracy: 1.5)
        XCTAssertGreaterThan(s.maxV - s.minV, 0, "a granulação existe")
        XCTAssertLessThanOrEqual(s.maxV - s.minV, 10)
    }

    // MARK: - beta.22: riscos diagonais, temperatura, vinheta, perspectiva

    /// Imagem lisa + riscos: só três níveis (base − a, base, base + a), constantes ao longo de uma diagonal, média igual.
    func testDiagonalLinesDarkenLightenAndKeepTone() throws {
        let flatPx = try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, StoryParams()))
        let base = Int(flatPx[4])
        for (period, anti) in [(3, false), (4, true)] {
            var p = StoryParams()
            p.diagonalAmplitude = 6
            p.diagonalPeriod = period
            p.diagonalAnti = anti
            p.diagonalPhase = 1
            let px = try pixels(compose(flat(0.5, 0.5, 0.5), coverOptions, p))
            let s = channelStats(px, channel: 1)
            print("riscos período \(period): média \(s.mean) min \(s.minV) max \(s.maxV)")
            XCTAssertEqual(s.mean, Double(base), accuracy: 0.6, "o tom geral não muda")
            XCTAssertEqual(Double(s.minV), Double(base - 6), accuracy: 1)
            XCTAssertEqual(Double(s.maxV), Double(base + 6), accuracy: 1)
            var levels = Set<Int>()
            var down = 0, up = 0, samples = 0
            for y in stride(from: 100, to: 1800, by: 37) {
                for x in stride(from: 50, to: 1000, by: 29) {
                    let v = Int(px[(y * 1080 + x) * 4 + 1])
                    levels.insert(v)
                    if v == Int(px[((y + 1) * 1080 + x + 1) * 4 + 1]) { down += 1 }
                    if v == Int(px[((y - 1) * 1080 + x + 1) * 4 + 1]) { up += 1 }
                    samples += 1
                }
            }
            XCTAssertLessThanOrEqual(levels.count, 3 + 2, "só escurece, mantém e clareia: \(levels.sorted())")
            XCTAssertEqual(max(down, up), samples, "constante ao longo de uma das diagonais")
        }
    }

    func testTemperaturePositiveIsWarmer() throws {
        let gray = flat(0.5, 0.5, 0.5)
        var p = StoryParams()
        p.temperatureKelvin = 500
        let warm = try pixels(compose(gray, coverOptions, p))
        p.temperatureKelvin = -500
        let cool = try pixels(compose(gray, coverOptions, p))
        let w = pixel(warm, x: 540, y: 960), c = pixel(cool, x: 540, y: 960)
        print("temperatura +500K: \(w) · −500K: \(c)")
        XCTAssertGreaterThan(w.r - w.b, 2, "+ deixa mais quente (mais vermelho que azul)")
        XCTAssertLessThan(c.r - c.b, -2, "− deixa mais fria")
        XCTAssertLessThan(abs(w.r - w.b), 40, "sutil")
    }

    func testVignetteChangesCornersNotCenter() throws {
        let gray = flat(0.5, 0.5, 0.5)
        let base = pixel(try pixels(compose(gray, coverOptions, StoryParams())), x: 540, y: 960).g
        var p = StoryParams()
        p.vignette = -0.10
        let dark = try pixels(compose(gray, coverOptions, p))
        XCTAssertEqual(Double(pixel(dark, x: 540, y: 960).g), Double(base), accuracy: 1)
        XCTAssertEqual(Double(pixel(dark, x: 0, y: 0).g), Double(base) - 25.5, accuracy: 3, "canto escurece 10% da escala")
        p.vignette = 0.10
        let light = try pixels(compose(gray, coverOptions, p))
        XCTAssertEqual(Double(pixel(light, x: 1079, y: 1919).g), Double(base) + 25.5, accuracy: 3)
    }

    /// Agressivo no extremo de tudo (recorte, rotação, perspectiva): nenhum canto vazio.
    func testAggressiveGeometryLeavesNoEmptyCorners() throws {
        let green = flat(0.1, 0.8, 0.2)
        for sign in [-1.0, 1.0] {
            var p = StoryParams()
            p.cropFraction = 0.05
            p.cropShiftX = sign
            p.cropShiftY = sign
            p.rotationDegrees = 2 * sign
            p.perspectiveMax = 0.015
            p.perspective = (0..<8).map { i in (i % 2 == 0 ? sign : -sign) * 0.015 }
            let px = try pixels(compose(green, coverOptions, p))
            for (x, y) in [(0, 0), (1079, 0), (0, 1919), (1079, 1919), (540, 0), (0, 960)] {
                let c = pixel(px, x: x, y: y)
                XCTAssertGreaterThan(c.g, 180, "ponto (\(x),\(y)) vazio")
            }
        }
    }

    // MARK: - Arquivo final

    /// Ponteiro simples pelos marcadores do JPEG (até o início dos dados da imagem).
    private struct JPEGInfo {
        var progressive = false
        var sampling: UInt8?
        var exif = false
        var xmp = false
        var icc = false
        var comment = false
    }

    private func jpegInfo(_ data: Data) -> JPEGInfo {
        let b = [UInt8](data)
        var info = JPEGInfo()
        var i = 2
        while i + 4 < b.count, b[i] == 0xFF {
            let m = b[i + 1]
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            let seg = Array(b[(i + 4)..<min(i + 2 + len, b.count)])
            switch m {
            case 0xE1:
                if seg.starts(with: Array("Exif".utf8)) { info.exif = true }
                if String(decoding: seg, as: UTF8.self).contains("ns.adobe.com/xap") { info.xmp = true }
            case 0xE2:
                if seg.starts(with: Array("ICC_PROFILE".utf8)) { info.icc = true }
            case 0xFE:
                info.comment = true
            case 0xC0, 0xC1, 0xC2:
                info.progressive = m == 0xC2
                info.sampling = b[i + 11]
            case 0xDA:
                return info
            default:
                break
            }
            i += 2 + len
        }
        return info
    }

    func testOutputIsCleanStoryJPEG() throws {
        // entrada com EXIF, GPS, TIFF e orientação 6 (deitada)
        let source = write(colorful(1200, 1600), "entrada.jpg", type: .jpeg, properties: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "SecretCam", kCGImagePropertyTIFFSoftware: "SpyWare 9"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "comentario secreto"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 29.95, kCGImagePropertyGPSLatitudeRef: "S"],
        ])
        let raw = try Data(contentsOf: source)
        XCTAssertNotNil(raw.range(of: Data("SecretCam".utf8)), "a entrada tem metadados (conferência do teste)")

        var o = StoryOptions()
        o.intensity = .moderate
        for (seed, name) in [(UInt64(11), "a"), (UInt64(12), "b"), (UInt64(13), "c"), (UInt64(14), "d")] {
            let p = StoryParams.sample(o, seed: seed)
            let out = tmp.appendingPathComponent("story_\(name).jpg")
            try StoryOptimizer.process(source: source, options: o, params: p, to: out)
            let data = try Data(contentsOf: out)
            let info = jpegInfo(data)
            XCTAssertNil(data.range(of: Data("SecretCam".utf8)))
            XCTAssertNil(data.range(of: Data("SpyWare".utf8)))
            XCTAssertNil(data.range(of: Data("secreto".utf8)))
            XCTAssertFalse(info.exif, "sem EXIF")
            XCTAssertFalse(info.xmp, "sem XMP")
            XCTAssertFalse(info.comment, "sem comentário")
            XCTAssertTrue(info.icc, "com perfil sRGB")
            XCTAssertEqual(info.progressive, p.progressive)
            XCTAssertEqual(info.sampling, p.chroma444 ? 0x11 : 0x22, "subamostragem do sorteio")
            let decoded = try XCTUnwrap(decode(out))
            XCTAssertEqual(decoded.image.width, 1080)
            XCTAssertEqual(decoded.image.height, 1920)
            let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(out as CFURL, nil)!, 0, nil) as? [CFString: Any]
            XCTAssertNil(props?[kCGImagePropertyGPSDictionary])
            XCTAssertNil(props?[kCGImagePropertyTIFFDictionary])
        }
    }

    // MARK: - Formato de saída (beta.37)

    /// Tudo ligado de uma vez: serve para conferir que nenhuma etapa depende do 1080×1920.
    private func everythingOn(_ size: StorySize, _ format: StoryOutputFormat) -> StoryOptions {
        var o = StoryOptions()
        o.size = size
        o.format = format
        o.intensity = .aggressive
        o.zoom = true
        o.selectTexturePreset(.intense)
        o.setLinesEnabled(true)
        return o
    }

    func testEveryOutputSizeInJPEGAndPNG() throws {
        let entries = [("deitada", 1600, 1200), ("em-pe", 1080, 1350), ("impar", 333, 517)]
        for (n, entry) in entries.enumerated() {
            let (name, w, h) = entry
            let source = write(colorful(w, h), "\(name).png")
            for (i, size) in StorySize.allCases.enumerated() {
                // alterna JPEG e PNG (nos dois formatos de arquivo, todos os tamanhos passam uma vez)
                let format: StoryOutputFormat = n == 0 || (n + i) % 2 == 0 ? .jpg : .png
                let o = everythingOn(size, format)
                let p = StoryParams.sample(o, seed: 21)
                let out = tmp.appendingPathComponent("\(name)-\(size.rawValue).\(format.fileExtension)")
                try StoryOptimizer.process(source: source, options: o, params: p, to: out)
                let image = try XCTUnwrap(decode(out)).image
                let expected = size.pixels(sourceWidth: w, sourceHeight: h)
                XCTAssertEqual([image.width, image.height], [expected.width, expected.height], "\(name) em \(size.label) \(format.label)")
                if n == 0 {
                    let sample = Self.samples.appendingPathComponent("formato-\(size.rawValue).jpg")
                    try? FileManager.default.removeItem(at: sample)
                    try FileManager.default.copyItem(at: out, to: sample)
                }
                if name == "impar" {
                    // o preview tem o mesmo tamanho do arquivo
                    let cg = try XCTUnwrap(StoryOptimizer.loadSource(source))
                    let preview = try XCTUnwrap(StoryOptimizer.preview(cg, options: o, params: p))
                    XCTAssertEqual([preview.width, preview.height], [expected.width, expected.height])
                }
            }
        }
    }

    /// Original sem variações: o arquivo tem os mesmos pixels da entrada, em qualquer enquadramento.
    func testOriginalKeepsEveryPixel() throws {
        for (w, h) in [(640, 480), (333, 517), (5, 3)] {
            let img = makeImage(w, h) { ctx in
                for y in 0..<h { for x in 0..<w where (x + y) % 2 == 0 || x < 2 {
                    ctx.setFillColor(CGColor(srgbRed: CGFloat(x % 7) / 7, green: CGFloat(y % 5) / 5, blue: 0.6, alpha: 1))
                    ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                } }
                ctx.setBlendMode(.destinationOver)
                ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.2, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            }
            let expected = try StoryOptimizer.rasterize(CIImage(cgImage: img), width: w, height: h).pixels
            for fit in StoryFit.allCases {
                var o = StoryOptions()
                o.size = .original
                o.fit = fit
                let px = try StoryOptimizer.rasterize(compose(img, o, StoryParams()), width: w, height: h).pixels
                XCTAssertEqual(px.count, w * h * 4)
                let worst = zip(px, expected).map { abs(Int($0) - Int($1)) }.max() ?? 0
                XCTAssertLessThanOrEqual(worst, 1, "\(w)×\(h) \(fit.rawValue)")
            }
        }
    }

    /// Todas as etapas ligadas numa imagem minúscula: não pode quebrar.
    func testTinyOriginalsSurviveEveryStep() throws {
        for (w, h) in [(5, 3), (17, 40)] {
            let source = write(flat(0.4, 0.6, 0.2, w, h), "mini-\(w)x\(h).png")
            let o = everythingOn(.original, .png)
            let out = tmp.appendingPathComponent("mini-saida-\(w)x\(h).png")
            try StoryOptimizer.process(source: source, options: o, params: StoryParams.sample(o, seed: 8), to: out)
            let image = try XCTUnwrap(decode(out)).image
            XCTAssertEqual([image.width, image.height], [w, h])
        }
    }

    /// 4:5 e 1:1: Preencher cobre o quadro inteiro, e Cor sólida deixa a imagem inteira no meio com o fundo dos lados.
    func testFeedAndSquareFraming() throws {
        let green = flat(0, 1, 0, 1000, 1000)
        for size in [StorySize.feed, .square] {
            let (w, h) = size.pixels(sourceWidth: 1000, sourceHeight: 1000)
            var o = StoryOptions()
            o.size = size
            o.fit = .cover
            let cover = try StoryOptimizer.rasterize(compose(green, o, StoryParams()), width: w, height: h).pixels
            for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1), (w / 2, h / 2)] {
                XCTAssertGreaterThan(pixel(cover, x: x, y: y, width: w).g, 250, "\(size.label) preenchido em \(x),\(y)")
            }
        }
        var o = StoryOptions()
        o.size = .feed
        o.fit = .solid
        o.solidColor = .black
        let px = try StoryOptimizer.rasterize(compose(green, o, StoryParams()), width: 1080, height: 1350).pixels
        XCTAssertLessThan(pixel(px, x: 540, y: 60).g, 5, "faixa de cima com a cor de fundo")
        XCTAssertLessThan(pixel(px, x: 540, y: 1290).g, 5, "faixa de baixo com a cor de fundo")
        XCTAssertGreaterThan(pixel(px, x: 540, y: 675).g, 250)
        XCTAssertGreaterThan(pixel(px, x: 540, y: 145).g, 250, "a imagem começa em 135")
    }

    func testSameSeedGivesIdenticalFileAndDifferentSeedsDiffer() throws {
        let source = write(colorful(), "fonte.png")
        var o = StoryOptions()
        o.intensity = .moderate
        let p1 = StoryParams.sample(o, seed: 5), p2 = StoryParams.sample(o, seed: 6)
        let a = tmp.appendingPathComponent("a.jpg"), b = tmp.appendingPathComponent("b.jpg"), c = tmp.appendingPathComponent("c.jpg")
        try StoryOptimizer.process(source: source, options: o, params: p1, to: a)
        try StoryOptimizer.process(source: source, options: o, params: p1, to: b)
        try StoryOptimizer.process(source: source, options: o, params: p2, to: c)
        XCTAssertEqual(try Data(contentsOf: a), try Data(contentsOf: b), "preview = arquivo final")
        XCTAssertNotEqual(try Data(contentsOf: a), try Data(contentsOf: c))
    }

    func testPNGOutputHasNoMetadata() throws {
        let source = write(colorful(), "fonte.png")
        var o = StoryOptions()
        o.format = .png
        let out = tmp.appendingPathComponent("story.png")
        try StoryOptimizer.process(source: source, options: o, params: StoryParams.sample(o, seed: 3), to: out)
        let decoded = try XCTUnwrap(decode(out))
        XCTAssertEqual(decoded.image.width, 1080)
        XCTAssertEqual(decoded.image.height, 1920)
        // confere os blocos do arquivo (o leitor da Apple inventa um {Exif} com as dimensões, então lemos os bytes)
        let bytes = [UInt8](try Data(contentsOf: out))
        var types: [String] = []
        var i = 8
        while i + 12 <= bytes.count {
            let length = Int(bytes[i]) << 24 | Int(bytes[i + 1]) << 16 | Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            types.append(String(decoding: bytes[(i + 4)..<(i + 8)], as: UTF8.self))
            i += 12 + length
        }
        print("PNG blocos: \(types)")
        XCTAssertEqual(types.first, "IHDR")
        XCTAssertEqual(types.last, "IEND")
        XCTAssertTrue(Set(types).isSubset(of: StoryOptimizer.keptPNGChunks), "só blocos de imagem e cor: \(types)")
        XCTAssertFalse(types.contains("eXIf"))
    }

    func testCleanPNGDropsTextAndExifChunks() {
        func chunk(_ type: String, _ payload: [UInt8]) -> [UInt8] {
            let n = payload.count
            return [UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] + Array(type.utf8) + payload + [0, 0, 0, 0]
        }
        let sig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let dirty = sig + chunk("IHDR", Array(repeating: 1, count: 13)) + chunk("eXIf", Array("SecretCam".utf8))
            + chunk("tEXt", Array("Software Spy".utf8)) + chunk("IDAT", [9, 9, 9]) + chunk("IEND", [])
        let clean = [UInt8](StoryOptimizer.cleanPNG(Data(dirty)))
        XCTAssertEqual(clean, sig + chunk("IHDR", Array(repeating: 1, count: 13)) + chunk("IDAT", [9, 9, 9]) + chunk("IEND", []))
    }

    /// Amostras para conferir a olho (guardadas pelo GitHub Actions) e tempo por imagem.
    func testWriteSamplesAndMeasureSpeed() throws {
        let source = write(colorful(4000, 3000), "fonte-grande.png")
        try? FileManager.default.copyItem(at: source, to: Self.samples.appendingPathComponent("0-entrada-4000x3000.png"))
        var timings: [Double] = []
        for (i, fit) in StoryFit.allCases.enumerated() {
            for intensity in [StoryIntensity.light, .moderate, .normal, .aggressive] {
                var o = StoryOptions()
                o.fit = fit
                o.intensity = intensity
                o.zoom = true
                o.solidColor = .dominant
                let out = Self.samples.appendingPathComponent("\(i + 1)-\(fit.rawValue)-\(intensity.rawValue).jpg")
                let t0 = Date()
                try StoryOptimizer.process(source: source, options: o, params: StoryParams.sample(o, seed: UInt64(100 + i)), to: out)
                timings.append(Date().timeIntervalSince(t0))
            }
        }
        // ampliação 4x de um pedaço, para ver ruído e granulação
        var o = StoryOptions()
        o.intensity = .aggressive
        o.zoom = true
        o.fit = .cover
        let params = StoryParams.sample(o, seed: 100)
        print("zoom agressivo: \(params.summary)")
        let cg = try XCTUnwrap(StoryOptimizer.loadSource(source))
        let crop = StoryOptimizer.compose(cg, options: o, params: params, background: .black)
            .cropped(to: CGRect(x: 400, y: 900, width: 270, height: 480))
            .transformed(by: CGAffineTransform(translationX: -400, y: -900))
            .samplingNearest()
            .transformed(by: CGAffineTransform(scaleX: 4, y: 4))
        let zoomed = try XCTUnwrap(StoryOptimizer.context.createCGImage(crop, from: CGRect(x: 0, y: 0, width: 1080, height: 1920)))
        _ = write(zoomed, "zoom.png")
        try? FileManager.default.copyItem(at: tmp.appendingPathComponent("zoom.png"), to: Self.samples.appendingPathComponent("9-zoom-4x-agressivo.png"))
        // folha de contato (3×2) em base64 no log, para conferir sem baixar o artefato
        let outputs = StoryFit.allCases.enumerated().flatMap { i, fit in
            [StoryIntensity.light, .moderate, .normal, .aggressive].map { Self.samples.appendingPathComponent("\(i + 1)-\(fit.rawValue)-\($0.rawValue).jpg") }
        }
        let tileW = 270, tileH = 480
        let sheet = makeImage(tileW * 4, tileH * 3) { ctx in
            ctx.interpolationQuality = .high
            for (n, url) in outputs.enumerated() {
                guard let img = decode(url)?.image else { continue }
                let col = n % 4, row = 2 - n / 4
                ctx.draw(img, in: CGRect(x: col * tileW, y: row * tileH, width: tileW, height: tileH))
            }
        }
        for (name, img) in [("folha", sheet), ("zoom", zoomed)] {
            let url = write(img, "\(name).jpg", type: .jpeg, properties: [kCGImageDestinationLossyCompressionQuality: name == "zoom" ? 0.95 : 0.85])
            let b64 = try Data(contentsOf: url).base64EncodedString()
            var i = b64.startIndex
            while i < b64.endIndex {
                let j = b64.index(i, offsetBy: 2000, limitedBy: b64.endIndex) ?? b64.endIndex
                print("SAMPLEB64 \(name) \(b64[i..<j])")
                i = j
            }
        }
        let avg = timings.reduce(0, +) / Double(timings.count)
        print("Otimizador: \(String(format: "%.3f", avg)) s por imagem (entrada 4000×3000, \(timings.count) amostras)")
        XCTAssertLessThan(avg, 5, "uma imagem não pode levar mais que alguns segundos")
    }

    // MARK: - beta.29: hash novo e metadados

    /// Com as variações desligadas, cada versão ainda sai com bytes diferentes (hash novo); sem a limpeza, saem iguais.
    func testCleanMetadataGivesANewHashEvenWithVariationsOff() throws {
        let source = write(colorful(), "fonte.png")
        for format in StoryOutputFormat.allCases {
            var o = StoryOptions()
            o.intensity = .off
            o.format = format
            var files: [Data] = []
            for seed: UInt64 in [21, 22] {
                let out = tmp.appendingPathComponent("limpo-\(seed).\(format.fileExtension)")
                try StoryOptimizer.process(source: source, options: o, params: StoryParams.sample(o, seed: seed), to: out)
                files.append(try Data(contentsOf: out))
            }
            XCTAssertNotEqual(files[0], files[1], "\(format): cada versão com hash próprio")
            o.cleanMetadata = false
            var plain: [Data] = []
            for seed: UInt64 in [21, 22] {
                let out = tmp.appendingPathComponent("puro-\(seed).\(format.fileExtension)")
                try StoryOptimizer.process(source: source, options: o, params: StoryParams.sample(o, seed: seed), to: out)
                plain.append(try Data(contentsOf: out))
            }
            XCTAssertEqual(plain[0], plain[1], "\(format): sem variações e sem hash novo, o arquivo é o mesmo")
            // a troca de pixels é invisível: média da diferença bem abaixo de 1 nível
            let a = try XCTUnwrap(decode(tmp.appendingPathComponent("limpo-21.\(format.fileExtension)"))).pixels
            let b = try XCTUnwrap(decode(tmp.appendingPathComponent("puro-21.\(format.fileExtension)"))).pixels
            var diff = 0.0, worst = 0
            for i in stride(from: 0, to: a.count, by: 4) {
                for c in 0..<3 {
                    let d = abs(Int(a[i + c]) - Int(b[i + c]))
                    diff += Double(d); worst = max(worst, d)
                }
            }
            let mean = diff / Double(a.count / 4 * 3)
            print("Otimizador: hash novo \(format.rawValue) — diferença média \(String(format: "%.4f", mean)) nível, máxima \(worst)")
            XCTAssertLessThan(mean, 0.05)
            XCTAssertLessThanOrEqual(worst, format == .png ? 2 * StoryTextureEffects.hashBlocks : 12)
        }
    }

    /// Com a chave desligada, EXIF, GPS e o resto passam do original para a saída; a orientação vira 1.
    func testCleanMetadataOffCarriesTheOriginalMetadata() throws {
        let source = write(colorful(1200, 1600), "entrada.jpg", type: .jpeg, properties: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "SecretCam", kCGImagePropertyTIFFSoftware: "SpyWare 9"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 29.95, kCGImagePropertyGPSLatitudeRef: "S"],
        ])
        for format in StoryOutputFormat.allCases {
            var o = StoryOptions()
            o.format = format
            o.cleanMetadata = false
            let out = tmp.appendingPathComponent("mantido.\(format.fileExtension)")
            try StoryOptimizer.process(source: source, options: o, params: StoryParams.sample(o, seed: 4), to: out)
            let data = try Data(contentsOf: out)
            XCTAssertNotNil(data.range(of: Data("SecretCam".utf8)), "\(format): EXIF copiado")
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(out as CFURL, nil)!, 0, nil) as? [CFString: Any])
            XCTAssertEqual((props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1, 1, "\(format): orientação acertada")
            let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            XCTAssertEqual(tiff?[kCGImagePropertyTIFFMake] as? String, "SecretCam")
            XCTAssertNotNil(props[kCGImagePropertyGPSDictionary], "\(format): GPS copiado")
            let decoded = try XCTUnwrap(decode(out))
            XCTAssertEqual(decoded.image.width, 1080)
            XCTAssertEqual(decoded.image.height, 1920)
            if format == .jpg { XCTAssertTrue(jpegInfo(data).icc, "continua com o perfil sRGB") }
        }
    }
}
