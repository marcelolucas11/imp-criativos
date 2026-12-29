import Foundation
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers
import CTurboJPEG

/// 1.0.0-beta.21: motor do Camuflador (até a beta.30, Otimizador em Lote; até a beta.36, só Stories 9:16). 100% local: Core Image (placa de vídeo do Mac)
/// para enquadrar e ajustar, e libjpeg-turbo para gravar o JPEG. Nenhuma chamada de rede, nenhuma IA.
///
/// Ordem por imagem:
///   leitura (orientação EXIF aplicada, maior lado até 4096 px) → espelho (opcional) → formato e enquadramento
///   → micro-recorte/rotação → micro-perspectiva → brilho/contraste/saturação → temperatura → nitidez ou suavização
///   → deslocamento de canal → granulação → riscos diagonais → vinheta → aberração cromática RGB → bloom/ofuscação
///   → micro-ruído → pixels novos em sRGB → serrilhado das bordas → linhas diagonais (na CPU, pixel exato)
///   → hash novo (troca invisível de pixels) → JPEG (libjpeg-turbo) ou PNG (ImageIO), sem metadados.
///
/// 1.0.0-beta.29: o hash novo e a limpeza dos metadados dependem da chave "Limpar hash e metadados" (ligada de fábrica).
/// Desligada, não há troca de pixels e os metadados do original são copiados para a saída (StoryMetadata).
///
/// 1.0.0-beta.23: o serrilhado e as linhas rodam depois de desenhar os pixels (ver StoryTextureEffects) e nessa ordem de
/// propósito: as linhas, sendo de alto contraste, seriam tratadas como borda se entrassem antes do serrilhado.
///
/// Os metadados somem porque a imagem é redesenhada do zero num buffer novo: EXIF, IPTC, XMP, GPS, comentários
/// e perfis de cor antigos não passam para o arquivo. Só entra um perfil sRGB limpo, para as cores não mudarem.
enum StoryOptimizer {
    /// Tamanho do 9:16, o formato de fábrica. O tamanho de cada saída vem de `outputSize` (beta.37).
    static let width = 1080
    static let height = 1920
    /// Limite de leitura: fotos enormes são lidas já reduzidas (economiza memória com 4 imagens ao mesmo tempo).
    static let maxSourcePixel = 4096

    static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Contexto único (seguro para várias threads). Trabalha em sRGB "com gama", para que o ruído de
    /// ±N níveis e os ±% de brilho/contraste correspondam aos 0–255 do arquivo final.
    static let context = CIContext(options: [
        .workingColorSpace: srgb,
        .outputColorSpace: srgb,
        .cacheIntermediates: false,
    ])

    enum Failure: LocalizedError {
        case unreadable
        case render
        case encode(String)

        var errorDescription: String? {
            switch self {
            case .unreadable: return "Não consegui abrir a imagem (arquivo corrompido ou formato não suportado)."
            case .render: return "Falha ao desenhar a imagem final."
            case let .encode(msg): return "Falha ao gravar o arquivo: \(msg)"
            }
        }
    }

    // MARK: - Entrada

    static func loadSource(_ url: URL) -> CGImage? {
        ImageTools.loadCGImage(url, maxPixel: maxSourcePixel)
    }

    /// 1.0.0-beta.37: largura e altura da saída de uma imagem, conforme o formato escolhido.
    static func outputSize(for source: CGImage, options: StoryOptions) -> (width: Int, height: Int) {
        options.size.pixels(sourceWidth: source.width, sourceHeight: source.height)
    }

    /// Cor de fundo do modo "Cor sólida" (e da transparência de PNGs). No Original não há fundo: a transparência fica branca.
    static func backgroundColor(for source: CGImage, options: StoryOptions) -> RGBColor {
        guard options.fit == .solid, options.size != .original else { return RGBColor(r: 1, g: 1, b: 1) }
        switch options.solidColor {
        case .black: return .black
        case .custom: return options.customColor
        case .dominant: return dominantColor(of: source) ?? .black
        }
    }

    static func dominantColor(of source: CGImage) -> RGBColor? {
        let side = 64
        var buf = [UInt8](repeating: 0, count: side * side * 4)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? DominantColor.compute(rgba: buf) : nil
    }

    // MARK: - Composição

    /// Monta a imagem final, já no tamanho de `outputSize` (ainda sem gravar). Usada no lote e no preview.
    static func compose(_ source: CGImage, options: StoryOptions, params: StoryParams, background: RGBColor) -> CIImage {
        let size = outputSize(for: source, options: options)
        let W = CGFloat(size.width), H = CGFloat(size.height)
        let frame = CGRect(x: 0, y: 0, width: W, height: H)
        let bg = ciColor(background)

        var img = CIImage(cgImage: source)
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        if params.mirror {
            // x → largura − x
            img = img.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -img.extent.width, y: 0))
        }
        // transparência fica sobre o fundo escolhido (cor sólida) ou branco
        img = img.composited(over: CIImage(color: bg).cropped(to: img.extent))

        // 1) Formato e enquadramento. No Original o quadro é a própria imagem: nada a cortar nem a preencher.
        let sw = max(img.extent.width, 1), sh = max(img.extent.height, 1)
        let coverScale = max(W / sw, H / sh)
        let fitScale = min(W / sw, H / sh)
        var out: CIImage
        switch options.fit {
        case _ where options.size == .original:
            out = img.cropped(to: frame)
        case .cover:
            out = framed(img, coverScale, in: frame).cropped(to: frame)
        case .blurFit:
            let fg = framed(img, fitScale, in: frame)
            // cópia ampliada (um pouco além do necessário, para esconder as bordas do desfoque), desfocada e levemente escurecida
            let back = centered(lanczos(img, coverScale * 1.08), in: frame)
                .clampedToExtent()
                .applyingGaussianBlur(sigma: 36)
                .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.06])
                .cropped(to: frame)
            out = fg.composited(over: back).cropped(to: frame)
        case .solid:
            let fg = framed(img, fitScale, in: frame)
            out = fg.composited(over: CIImage(color: bg).cropped(to: frame)).cropped(to: frame)
        }

        // 2) Micro-recorte e micro-rotação, voltando ao tamanho exato da saída (Lanczos)
        if params.cropFraction > 0 || params.rotationDegrees != 0 {
            let zoomCrop = 1 / (1 - 2 * min(params.cropFraction, 0.1))
            let zoomRot = StoryParams.rotationZoom(width: Double(W), height: Double(H), degrees: params.rotationDegrees)
            let big = centered(lanczos(out, CGFloat(zoomCrop * zoomRot)), in: frame)
            let theta = CGFloat(params.rotationDegrees * .pi / 180)
            let rotate = CGAffineTransform(translationX: W / 2, y: H / 2).rotated(by: theta).translatedBy(x: -W / 2, y: -H / 2)
            // a sobra do recorte deixa a janela escorregar para um lado (90% da folga, por segurança nas bordas)
            let dx = CGFloat(params.cropShiftX * (zoomCrop - 1) / 2 * 0.9) * W
            let dy = CGFloat(params.cropShiftY * (zoomCrop - 1) / 2 * 0.9) * H
            out = big.clampedToExtent()
                .transformed(by: rotate.concatenating(CGAffineTransform(translationX: dx, y: dy)))
                .cropped(to: frame)
        }

        // 2b) Micro-perspectiva (beta.22): amplia pela folga e move cada canto dentro dela — o quadro continua coberto
        if params.perspectiveMax > 0, params.perspective.count == 8 {
            let m = CGFloat(min(params.perspectiveMax, 0.05))
            let big = centered(lanczos(out, 1 + 2 * m), in: frame)
            let ex = m * W, ey = m * H
            // 90% da folga + bordas replicadas: o quadro final nunca pega a borda da imagem ampliada
            let c = params.perspective.map { CGFloat(max(-Double(m), min(Double(m), $0)) * 0.9) }
            let f = CIFilter.perspectiveTransformWithExtent()
            f.inputImage = big.clampedToExtent()
            f.extent = big.extent
            f.bottomLeft = CGPoint(x: -ex + c[0] * W, y: -ey + c[1] * H)
            f.bottomRight = CGPoint(x: W + ex + c[2] * W, y: -ey + c[3] * H)
            f.topRight = CGPoint(x: W + ex + c[4] * W, y: H + ey + c[5] * H)
            f.topLeft = CGPoint(x: -ex + c[6] * W, y: H + ey + c[7] * H)
            out = (f.outputImage ?? out).cropped(to: frame)
        }

        // 3) Brilho, contraste e saturação
        if params.brightness != 0 || params.contrast != 0 || params.saturation != 0 {
            let f = CIFilter.colorControls()
            f.inputImage = out
            f.brightness = Float(params.brightness)
            f.contrast = Float(1 + params.contrast)
            f.saturation = Float(1 + params.saturation)
            out = (f.outputImage ?? out).cropped(to: frame)
        }

        // 3b) Temperatura de cor (beta.22): + mais quente, − mais fria
        if params.temperatureKelvin != 0 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = out
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: CGFloat(6500 - params.temperatureKelvin), y: 0)
            out = (f.outputImage ?? out).cropped(to: frame)
        }

        // 4) Micro-nitidez (Unsharp Mask) ou suavização mínima
        if params.sharpenIntensity > 0 {
            let f = CIFilter.unsharpMask()
            f.inputImage = out.clampedToExtent()
            f.radius = 1.2
            f.intensity = Float(params.sharpenIntensity)
            out = (f.outputImage ?? out).cropped(to: frame)
        } else if params.softenRadius > 0 {
            out = out.clampedToExtent().applyingGaussianBlur(sigma: params.softenRadius).cropped(to: frame)
        }

        // 5) Deslocamento de canal: R ou B andam 1px (sem reamostrar — deslocamento inteiro)
        if let channel = params.chromaticChannel {
            let base = out.clampedToExtent()
            let r = only(base, red: 1, green: 0, blue: 0)
            let g = only(base, red: 0, green: 1, blue: 0)
            let b = only(base, red: 0, green: 0, blue: 1)
            let shift = CGAffineTransform(translationX: CGFloat(params.chromaticDX), y: CGFloat(params.chromaticDY))
            let rr = channel == .red ? r.transformed(by: shift) : r
            let bb = channel == .blue ? b.transformed(by: shift) : b
            // cada imagem tem só um canal; o máximo por canal junta as três de volta
            out = rr.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: g])
                .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: bb])
                .cropped(to: frame)
        }

        // 6) Granulação de filme (monocromática, overlay ou soft-light, 1–3%).
        //    O gerador de ruído é opaco à força (alfa 1) antes de mexer na cor, para os valores ficarem em 0–1.
        if params.grainOpacity > 0, let noise = CIFilter.randomGenerator().outputImage {
            let grain = noise
                .transformed(by: CGAffineTransform(translationX: -CGFloat(params.grainOffsetX), y: -CGFloat(params.grainOffsetY)))
                .cropped(to: frame.insetBy(dx: -4, dy: -4))
                .settingAlphaOne(in: frame.insetBy(dx: -4, dy: -4))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                ])
                .applyingGaussianBlur(sigma: 0.6)
                .cropped(to: frame)
            let blended = grain.applyingFilter(params.grainSoftLight ? "CISoftLightBlendMode" : "CIOverlayBlendMode",
                                               parameters: [kCIInputBackgroundImageKey: out])
            let mix = CIFilter.dissolveTransition()
            mix.inputImage = out
            mix.targetImage = blended
            mix.time = Float(params.grainOpacity)
            out = (mix.outputImage ?? out).cropped(to: frame)
        }

        // 6b) Riscos diagonais pixel a pixel (beta.22): uma linha escurece, a seguinte clareia, a outra mantém o tom.
        //     Camada 0,5 ± k/2 em linear light → base ± k. A média do padrão é zero: o tom geral não muda.
        if params.diagonalAmplitude > 0, let layer = diagonalLayer(params, in: frame) {
            out = layer.applyingFilter("CILinearLightBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: frame)
        }

        // 6c) Vinheta (beta.22): cantos somam ±v da escala, o centro fica igual
        if params.vignette != 0 {
            let half = (W * W + H * H).squareRoot() / 2
            let edge = 0.5 + CGFloat(params.vignette) / 2
            let f = CIFilter.radialGradient()
            f.center = CGPoint(x: W / 2, y: H / 2)
            f.radius0 = Float(half * 0.45)
            f.radius1 = Float(half)
            f.color0 = CIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
            f.color1 = CIColor(red: edge, green: edge, blue: edge, alpha: 1)
            if let layer = f.outputImage?.cropped(to: frame) {
                out = layer.applyingFilter("CILinearLightBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: frame)
            }
        }

        // 6d) Aberração cromática RGB (beta.23): R anda (+dx, +dy), B anda (−dx, −dy) e G fica — halo colorido nas bordas.
        //     Deslocamento inteiro (sem reamostrar), como o deslocamento de canal do passo 5.
        if params.aberrationDX != 0 || params.aberrationDY != 0 {
            let base = out.clampedToExtent()
            let dx = CGFloat(params.aberrationDX), dy = CGFloat(params.aberrationDY)
            let r = only(base, red: 1, green: 0, blue: 0).transformed(by: CGAffineTransform(translationX: dx, y: dy))
            let g = only(base, red: 0, green: 1, blue: 0)
            let b = only(base, red: 0, green: 0, blue: 1).transformed(by: CGAffineTransform(translationX: -dx, y: -dy))
            out = r.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: g])
                .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: b])
                .cropped(to: frame)
        }

        // 6e) Ofuscação (beta.23): micro-desfoque direcional + bloom nas luzes, misturados com o original.
        //     Nível baixo: letras só levemente estilizadas. Nível alto: perto do limite da leitura.
        if params.bloomLevel > 0 {
            let l = CGFloat(min(params.bloomLevel, 1))
            let motion = CIFilter.motionBlur()
            motion.inputImage = out.clampedToExtent()
            motion.radius = Float(0.4 + 4.2 * l)
            motion.angle = Float(params.blurAngle)
            var soft = (motion.outputImage ?? out).cropped(to: frame)
            let glow = CIFilter.bloom()
            glow.inputImage = soft.clampedToExtent()
            glow.radius = Float(3 + 12 * l)
            glow.intensity = Float(0.15 + 0.65 * l)
            soft = (glow.outputImage ?? soft).cropped(to: frame)
            let mixer = CIFilter.dissolveTransition()
            mixer.inputImage = out
            mixer.targetImage = soft
            mixer.time = Float(0.25 + 0.7 * l)
            out = (mixer.outputImage ?? out).cropped(to: frame)
        }

        // 7) Micro-ruído uniforme de ±N níveis por canal (quebra faixas de cor na compressão do Instagram)
        if params.noiseAmplitude > 0, let noise = CIFilter.randomGenerator().outputImage {
            // linear light: resultado = base + 2·camada − 1 → camada = 0,5 + (u − 0,5)·k dá base ± k
            let k = CGFloat(params.noiseAmplitude / 255)
            let bias = 0.5 - 0.5 * k
            let layer = noise
                .transformed(by: CGAffineTransform(translationX: -CGFloat(params.noiseOffsetX), y: -CGFloat(params.noiseOffsetY)))
                .cropped(to: frame)
                .settingAlphaOne(in: frame)
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 1),
                ])
                .cropped(to: frame)
            out = layer.applyingFilter("CILinearLightBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: frame)
        }

        return out.cropped(to: frame)
    }

    /// Ladrilho p×p do padrão diagonal (valores em ponto flutuante, sem gestão de cor), repetido no quadro todo.
    static func diagonalLayer(_ params: StoryParams, in frame: CGRect) -> CIImage? {
        let p = params.diagonalPeriod == 4 ? 4 : 3
        let k = Float(params.diagonalAmplitude / 255)
        var values = [Float](repeating: 0, count: p * p * 4)
        for y in 0..<p {
            for x in 0..<p {
                let sign = Float(StoryParams.diagonalSign(x: x, y: y, period: p, anti: params.diagonalAnti, phase: params.diagonalPhase))
                let v = 0.5 + sign * k / 2
                let i = (y * p + x) * 4
                values[i] = v
                values[i + 1] = v
                values[i + 2] = v
                values[i + 3] = 1
            }
        }
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        let tile = CIImage(bitmapData: data, bytesPerRow: p * 4 * MemoryLayout<Float>.size,
                           size: CGSize(width: p, height: p), format: .RGBAf, colorSpace: nil)
        let f = CIFilter.affineTile()
        f.inputImage = tile.samplingNearest()
        f.transform = .identity
        return f.outputImage?.samplingNearest().cropped(to: frame)
    }

    // MARK: - Saída

    struct Raster {
        let pixels: [UInt8]
        let pitch: Int
        let image: CGImage
        var width: Int { image.width }
        var height: Int { image.height }
    }

    /// Desenha num buffer novo RGBX 8 bits sRGB (de cima para baixo). Nada do arquivo original passa daqui.
    /// Sem o tamanho, desenha em 1080×1920.
    static func rasterize(_ image: CIImage, width: Int = StoryOptimizer.width, height: Int = StoryOptimizer.height) throws -> Raster {
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        guard let cg = context.createCGImage(image, from: canvas, format: .RGBA8, colorSpace: srgb) else { throw Failure.render }
        let pitch = width * 4
        var buf = [UInt8](repeating: 0, count: pitch * height)
        let made: CGImage? = buf.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: pitch,
                                      space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: canvas)
            return ctx.makeImage()
        }
        guard let made else { throw Failure.render }
        return Raster(pixels: buf, pitch: pitch, image: made)
    }

    /// Monta de novo o `Raster` a partir de pixels já alterados (usado depois do serrilhado e das linhas).
    static func rebuild(_ pixels: [UInt8], width: Int, height: Int) throws -> Raster {
        var buf = pixels
        let pitch = width * 4
        guard buf.count >= pitch * height else { throw Failure.render }
        let made: CGImage? = buf.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: pitch,
                                      space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
        guard let made else { throw Failure.render }
        return Raster(pixels: buf, pitch: pitch, image: made)
    }

    /// Etapas de textura que rodam nos pixels (beta.23): serrilhado das bordas e, por último, as linhas diagonais.
    /// beta.29: depois de tudo, a troca invisível de pixels do hash novo (chave "Limpar hash e metadados").
    /// Sem nada disso ligado, devolve o mesmo `Raster` sem copiar nada.
    static func applyTexture(_ raster: Raster, params: StoryParams) throws -> Raster {
        guard params.needsPixelPass else { return raster }
        let width = raster.width, height = raster.height
        var px = raster.pixels
        if params.jitterLevel > 0 {
            StoryTextureEffects.applyEdgeJitter(&px, width: width, height: height, level: params.jitterLevel, seed: params.jitterSeed)
        }
        if params.lineOpacity > 0 {
            StoryTextureEffects.applyLines(&px, width: width, height: height, params: params)
        }
        if params.hashSeed != 0 {
            StoryTextureEffects.applyHashNudge(&px, width: width, height: height, seed: params.hashSeed)
        }
        return try rebuild(px, width: width, height: height)
    }

    private static func tj<T: BinaryInteger>(_ v: T) -> Int32 { Int32(truncatingIfNeeded: v) }

    /// JPEG pela libjpeg-turbo: qualidade, baseline/progressivo e subamostragem 4:2:0/4:4:4 do sorteio,
    /// com perfil sRGB e nenhum outro metadado (sem EXIF, XMP, IPTC nem comentário).
    static func encodeJPEG(_ raster: Raster, params: StoryParams) throws -> Data {
        // tj3Init é uma macro em C (o Swift não enxerga); ela chama tj3InitVersion com a versão do cabeçalho
        guard let handle = tj3InitVersion(tj(TJINIT_COMPRESS.rawValue), tj(TURBOJPEG_VERSION_NUMBER)) else { throw Failure.encode("libjpeg-turbo não iniciou") }
        defer { tj3Destroy(handle) }
        func check(_ code: Int32) throws {
            if code != 0 { throw Failure.encode(String(cString: tj3GetErrorStr(handle))) }
        }
        try check(tj3Set(handle, tj(TJPARAM_QUALITY.rawValue), tj(params.quality)))
        try check(tj3Set(handle, tj(TJPARAM_SUBSAMP.rawValue), tj(params.chroma444 ? TJSAMP_444.rawValue : TJSAMP_420.rawValue)))
        try check(tj3Set(handle, tj(TJPARAM_PROGRESSIVE.rawValue), params.progressive ? 1 : 0))
        try check(tj3Set(handle, tj(TJPARAM_OPTIMIZE.rawValue), 1))
        if let iccData = srgb.copyICCData() as Data? {
            var icc = [UInt8](iccData)
            let count = icc.count
            try icc.withUnsafeMutableBufferPointer { p in try check(tj3SetICCProfile(handle, p.baseAddress, count)) }
        }
        var jpeg: UnsafeMutablePointer<UInt8>? = nil
        var size: Int = 0
        try raster.pixels.withUnsafeBufferPointer { p in
            try check(tj3Compress8(handle, p.baseAddress, tj(raster.width), tj(raster.pitch), tj(raster.height), tj(TJPF_RGBX.rawValue), &jpeg, &size))
        }
        guard let jpeg, size > 0 else { throw Failure.encode("JPEG vazio") }
        defer { tj3Free(jpeg) }
        return Data(bytes: jpeg, count: size)
    }

    /// PNG pelo ImageIO, sem metadados (só o perfil sRGB da imagem).
    static func encodePNG(_ raster: Raster) throws -> Data {
        let data = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.encode("PNG não iniciou")
        }
        CGImageDestinationAddImage(dst, raster.image, nil)
        guard CGImageDestinationFinalize(dst) else { throw Failure.encode("PNG não finalizou") }
        return cleanPNG(data as Data)
    }

    /// Blocos do PNG que ficam: imagem e cor. Qualquer outro (eXIf, textos, data, etc.) sai do arquivo.
    static let keptPNGChunks: Set<String> = ["IHDR", "PLTE", "IDAT", "IEND", "iCCP", "sRGB", "gAMA", "cHRM"]

    /// Remove do PNG todo bloco que não seja de imagem ou de cor (o ImageIO pode gravar eXIf com as dimensões).
    static func cleanPNG(_ data: Data) -> Data {
        let b = [UInt8](data)
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard b.count > 8, Array(b[0..<8]) == signature else { return data }
        var out = signature
        var i = 8
        while i + 12 <= b.count {
            let length = Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
            let end = i + 12 + length
            guard length >= 0, end <= b.count else { return data }
            let type = String(decoding: b[(i + 4)..<(i + 8)], as: UTF8.self)
            if keptPNGChunks.contains(type) { out += b[i..<end] }
            i = end
            if type == "IEND" { break }
        }
        return Data(out)
    }

    /// Processa uma imagem do lote e grava em `output`. Devolve o tamanho do arquivo em bytes.
    @discardableResult
    static func process(source url: URL, options: StoryOptions, params: StoryParams, to output: URL) throws -> Int {
        try autoreleasepool {
            guard let cg = loadSource(url) else { throw Failure.unreadable }
            let composed = compose(cg, options: options, params: params, background: backgroundColor(for: cg, options: options))
            let size = outputSize(for: cg, options: options)
            let raster = try applyTexture(rasterize(composed, width: size.width, height: size.height), params: params)
            var data = try (options.format == .jpg ? encodeJPEG(raster, params: params) : encodePNG(raster))
            // beta.29: com "Limpar hash e metadados" desligado, os metadados do original passam para a saída
            if !options.cleanMetadata, let original = try? Data(contentsOf: url) {
                data = StoryMetadata.carry(from: original, into: data)
            }
            try data.write(to: output, options: .atomic)
            return data.count
        }
    }

    /// Imagem do preview (mesma composição do arquivo final).
    static func preview(_ source: CGImage, options: StoryOptions, params: StoryParams) -> CGImage? {
        let composed = compose(source, options: options, params: params, background: backgroundColor(for: source, options: options))
        let size = outputSize(for: source, options: options)
        // serrilhado e linhas rodam nos pixels: o preview passa pelo mesmo caminho do arquivo final
        if params.needsPixelPass {
            return (try? applyTexture(rasterize(composed, width: size.width, height: size.height), params: params))?.image
        }
        let canvas = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        return context.createCGImage(composed, from: canvas, format: .RGBA8, colorSpace: srgb)
    }

    // MARK: - Utilidades

    private static func ciColor(_ c: RGBColor) -> CIColor {
        CIColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: 1, colorSpace: srgb)
            ?? CIColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b))
    }

    /// Redimensiona com Lanczos (alta qualidade).
    private static func lanczos(_ img: CIImage, _ scale: CGFloat) -> CIImage {
        guard abs(scale - 1) > 0.0001 else { return img }
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = img
        f.scale = Float(scale)
        f.aspectRatio = 1
        return f.outputImage ?? img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    /// Redimensiona a imagem (com origem em 0,0) e centraliza no quadro. beta.37: a borda é repetida antes de redimensionar;
    /// sem isso o Lanczos mistura a última fileira de pixels com o vazio em volta, e ela saía mais escura.
    private static func framed(_ img: CIImage, _ scale: CGFloat, in frame: CGRect) -> CIImage {
        let w = (img.extent.width * scale).rounded(), h = (img.extent.height * scale).rounded()
        let rect = CGRect(x: ((frame.width - w) / 2).rounded(), y: ((frame.height - h) / 2).rounded(), width: w, height: h)
        let pad = max(8, (4 / scale).rounded(.up))
        let padded = img.clampedToExtent().cropped(to: img.extent.insetBy(dx: -pad, dy: -pad))
        return lanczos(padded, scale)
            .transformed(by: CGAffineTransform(translationX: rect.minX, y: rect.minY))
            .cropped(to: rect)
    }

    /// Centraliza no quadro com deslocamento inteiro (não borra os pixels).
    private static func centered(_ img: CIImage, in rect: CGRect) -> CIImage {
        let dx = (rect.midX - img.extent.midX).rounded()
        let dy = (rect.midY - img.extent.midY).rounded()
        return img.transformed(by: CGAffineTransform(translationX: dx, y: dy))
    }

    /// Mantém só um canal de cor (alfa 1).
    private static func only(_ img: CIImage, red: CGFloat, green: CGFloat, blue: CGFloat) -> CIImage {
        img.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: red, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: green, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: blue, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
    }
}
