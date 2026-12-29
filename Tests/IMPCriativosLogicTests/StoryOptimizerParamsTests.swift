import XCTest

/// Otimizador em Lote (1.0.0-beta.21): sorteio dos parâmetros, presets, nomes e cor dominante.
final class StoryOptimizerParamsTests: XCTestCase {
    /// beta.29: os testes de faixa usam o Zoom ligado (o padrão de fábrica é desligado; ver os testes do Zoom abaixo).
    private func options(_ intensity: StoryIntensity, format: StoryOutputFormat = .jpg, zoom: Bool = true) -> StoryOptions {
        var o = StoryOptions()
        o.intensity = intensity
        o.format = format
        o.zoom = zoom
        return o
    }

    // MARK: - beta.29: Desligado, Zoom e hash novo

    func testFactoryDefaultsForZoomAndCleaning() {
        let o = StoryOptions()
        XCTAssertFalse(o.zoom, "Zoom desligado de fábrica")
        XCTAssertTrue(o.cleanMetadata, "limpar hash e metadados ligado de fábrica")
        XCTAssertEqual(StoryIntensity.allCases.first, .off, "Desligado é o primeiro botão")
    }

    /// Sem o Zoom, nenhuma intensidade amplia a imagem: nada de recorte, rotação nem perspectiva.
    func testZoomOffNeverEnlarges() {
        for intensity in StoryIntensity.allCases {
            var o = options(intensity, zoom: false)
            o.custom = .aggressive
            let a = o.adjustments
            XCTAssertFalse(a.geometry, "\(intensity)")
            XCTAssertFalse(a.perspective, "\(intensity)")
            for seed: UInt64 in 0..<300 {
                let p = StoryParams.sample(o, seed: seed &* 2_654_435_761)
                XCTAssertEqual(p.cropFraction, 0)
                XCTAssertEqual(p.cropShiftX, 0)
                XCTAssertEqual(p.cropShiftY, 0)
                XCTAssertEqual(p.rotationDegrees, 0)
                XCTAssertTrue(p.perspective.isEmpty)
                XCTAssertEqual(p.perspectiveMax, 0)
            }
        }
    }

    /// Ligar o Zoom só acrescenta recorte, rotação e perspectiva: o resto do sorteio fica igual.
    func testZoomOnKeepsTheRestOfTheDraw() {
        for intensity in [StoryIntensity.light, .moderate, .normal, .aggressive] {
            for seed: UInt64 in [1, 7, 42, 99_999] {
                let off = StoryParams.sample(options(intensity, zoom: false), seed: seed)
                let on = StoryParams.sample(options(intensity, zoom: true), seed: seed)
                XCTAssertGreaterThan(on.cropFraction, 0)
                XCTAssertEqual(off.code, on.code)
                XCTAssertEqual(off.brightness, on.brightness)
                XCTAssertEqual(off.noiseAmplitude, on.noiseAmplitude)
                XCTAssertEqual(off.quality, on.quality)
                XCTAssertEqual(off.hashSeed, on.hashSeed)
                var stripped = on
                stripped.cropFraction = 0; stripped.cropShiftX = 0; stripped.cropShiftY = 0; stripped.rotationDegrees = 0
                stripped.perspective = []; stripped.perspectiveMax = 0
                XCTAssertEqual(stripped, off)
            }
        }
    }

    /// Variações desligadas: nenhum ajuste, JPEG com qualidade fixa 92, baseline 4:2:0.
    func testIntensityOffIsNeutral() {
        for zoom in [false, true] {
            let o = options(.off, zoom: zoom)
            var codes = Set<String>()
            for seed: UInt64 in 0..<300 {
                let p = StoryParams.sample(o, seed: seed)
                var neutral = StoryParams()
                neutral.code = p.code
                neutral.quality = StoryAdjustments.fixedQuality
                neutral.hashSeed = p.hashSeed
                XCTAssertEqual(p, neutral)
                XCTAssertEqual(p.quality, 92)
                XCTAssertNotEqual(p.hashSeed, 0, "o hash novo continua valendo com as variações desligadas")
                codes.insert(p.code)
            }
            XCTAssertGreaterThan(codes.count, 295)
        }
    }

    func testCleanMetadataGivesEachFileItsOwnHashSeed() {
        var o = options(.light)
        var seeds = Set<UInt64>()
        for base: UInt64 in [1, 2, 3] {
            for v in 1...5 {
                let p = StoryParams.sample(o, seed: StoryVersions.seed(base, version: v))
                XCTAssertNotEqual(p.hashSeed, 0)
                XCTAssertTrue(p.needsPixelPass)
                XCTAssertTrue(p.summary.contains("hash novo"))
                seeds.insert(p.hashSeed)
            }
        }
        XCTAssertEqual(seeds.count, 15, "cada arquivo e cada versão com a própria troca de pixels")
        let on = StoryParams.sample(o, seed: 5)
        o.cleanMetadata = false
        let off = StoryParams.sample(o, seed: 5)
        XCTAssertEqual(off.hashSeed, 0)
        XCTAssertFalse(off.summary.contains("hash novo"))
        var same = on
        same.hashSeed = 0
        XCTAssertEqual(same, off, "a chave só mexe no hash novo")
    }

    func testZoomAndCleaningAreSavedAndOldFilesGetDefaults() throws {
        let old = try JSONDecoder().decode(StoryOptions.self, from: Data(#"{"intensity":"aggressive","mirror":true}"#.utf8))
        XCTAssertFalse(old.zoom, "salvo antes da beta.29: sem zoom")
        XCTAssertTrue(old.cleanMetadata)
        var o = StoryOptions()
        o.intensity = .off
        o.zoom = true
        o.cleanMetadata = false
        let back = try JSONDecoder().decode(StoryOptions.self, from: JSONEncoder().encode(o))
        XCTAssertEqual(back.intensity, .off)
        XCTAssertTrue(back.zoom)
        XCTAssertFalse(back.cleanMetadata)
        XCTAssertEqual(back, o)
    }

    func testSameSeedGivesSameParams() {
        let o = options(.moderate)
        XCTAssertEqual(StoryParams.sample(o, seed: 42), StoryParams.sample(o, seed: 42))
    }

    func testDifferentSeedsGiveDifferentParams() {
        let o = options(.moderate)
        var codes = Set<String>()
        for seed: UInt64 in 0..<500 {
            codes.insert(StoryParams.sample(o, seed: seed).code)
        }
        XCTAssertGreaterThan(codes.count, 495, "códigos dos arquivos praticamente nunca repetem")
    }

    /// Todos os valores ficam dentro dos intervalos do pedido, em todas as intensidades.
    func testModerateStaysWithinRequestedRanges() {
        let o = options(.moderate)
        for seed: UInt64 in 0..<2000 {
            let p = StoryParams.sample(o, seed: seed &* 2_654_435_761)
            XCTAssertTrue((0.005...0.015).contains(p.cropFraction), "recorte \(p.cropFraction)")
            XCTAssertLessThanOrEqual(abs(p.rotationDegrees), 0.8)
            XCTAssertLessThanOrEqual(abs(p.brightness), 0.02)
            XCTAssertLessThanOrEqual(abs(p.contrast), 0.02)
            XCTAssertLessThanOrEqual(abs(p.saturation), 0.03)
            XCTAssertTrue((2...4).contains(p.noiseAmplitude), "ruído \(p.noiseAmplitude)")
            XCTAssertTrue((0.01...0.03).contains(p.grainOpacity), "grão \(p.grainOpacity)")
            XCTAssertNotNil(p.chromaticChannel)
            XCTAssertEqual(abs(p.chromaticDX) + abs(p.chromaticDY), 1, "desloca exatamente 1px")
            XCTAssertTrue((88...93).contains(p.quality))
            XCTAssertTrue(p.sharpenIntensity == 0 ? p.softenRadius == 0.2 : (0.2...0.4).contains(p.sharpenIntensity) && p.softenRadius == 0)
            XCTAssertTrue((-1...1).contains(p.cropShiftX) && (-1...1).contains(p.cropShiftY))
            XCTAssertEqual(p.code.count, 5)
            XCTAssertFalse(p.mirror, "espelhar vem desligado de fábrica")
        }
    }

    func testLightIsSubtlerAndSkipsChannelShiftAndGrain() {
        let o = options(.light)
        for seed: UInt64 in 0..<1000 {
            let p = StoryParams.sample(o, seed: seed)
            XCTAssertLessThanOrEqual(p.cropFraction, 0.008 + 1e-12)
            XCTAssertLessThanOrEqual(abs(p.rotationDegrees), 0.3)
            XCTAssertLessThanOrEqual(abs(p.brightness), 0.01)
            XCTAssertLessThanOrEqual(p.noiseAmplitude, 2.5)
            XCTAssertNil(p.chromaticChannel)
            XCTAssertEqual(p.grainOpacity, 0)
        }
    }

    /// 1.0.0-beta.22: Normal e Agressivo ficam dentro dos próprios limites e ligam as etapas novas.
    func testNormalAndAggressiveRanges() {
        for (intensity, a) in [(StoryIntensity.normal, StoryAdjustments.normal), (.aggressive, .aggressive)] {
            let o = options(intensity)
            var periods = Set<Int>(), anti = Set<Bool>(), twoPx = false
            for seed: UInt64 in 0..<1500 {
                let p = StoryParams.sample(o, seed: seed &* 6_364_136_223_846_793_005)
                XCTAssertTrue((a.cropMinPercent / 100 - 1e-12...a.cropMaxPercent / 100 + 1e-12).contains(p.cropFraction))
                XCTAssertLessThanOrEqual(abs(p.rotationDegrees), a.rotationMaxDegrees)
                XCTAssertLessThanOrEqual(abs(p.brightness), a.brightnessMaxPercent / 100 + 1e-12)
                XCTAssertLessThanOrEqual(abs(p.saturation), a.saturationMaxPercent / 100 + 1e-12)
                XCTAssertLessThanOrEqual(abs(p.temperatureKelvin), a.temperatureMaxKelvin)
                XCTAssertTrue((a.noiseMinAmplitude...a.noiseMaxAmplitude).contains(p.noiseAmplitude))
                XCTAssertTrue((a.diagonalMinAmplitude...a.diagonalMaxAmplitude).contains(p.diagonalAmplitude))
                XCTAssertTrue((a.grainMinOpacityPercent / 100 - 1e-12...a.grainMaxOpacityPercent / 100 + 1e-12).contains(p.grainOpacity))
                XCTAssertLessThanOrEqual(abs(p.vignette), a.vignetteMaxPercent / 100 + 1e-12)
                XCTAssertEqual(p.perspective.count, 8)
                XCTAssertTrue(p.perspective.allSatisfy { abs($0) <= a.perspectiveMaxPercent / 100 + 1e-12 })
                XCTAssertTrue((0..<p.diagonalPeriod).contains(p.diagonalPhase))
                let shift = abs(p.chromaticDX) + abs(p.chromaticDY)
                XCTAssertTrue((1...a.chromaticMaxPixels).contains(shift))
                if shift == 2 { twoPx = true }
                periods.insert(p.diagonalPeriod); anti.insert(p.diagonalAnti)
            }
            XCTAssertEqual(periods, [3, 4])
            XCTAssertEqual(anti, [true, false])
            XCTAssertEqual(twoPx, intensity == .aggressive, "2px só no Agressivo")
        }
        XCTAssertGreaterThan(StoryAdjustments.aggressive.cropMaxPercent, StoryAdjustments.normal.cropMaxPercent)
        XCTAssertGreaterThan(StoryAdjustments.normal.cropMaxPercent, StoryAdjustments.moderate.cropMaxPercent)
    }

    /// Os níveis antigos não ganham as etapas novas (sementes antigas continuam dando o mesmo resultado).
    func testOlderLevelsKeepNewStepsOff() {
        for intensity in [StoryIntensity.light, .moderate] {
            let p = StoryParams.sample(options(intensity), seed: 77)
            XCTAssertEqual(p.diagonalAmplitude, 0)
            XCTAssertTrue(p.perspective.isEmpty)
            XCTAssertEqual(p.temperatureKelvin, 0)
            XCTAssertEqual(p.vignette, 0)
        }
    }

    func testDiagonalPatternDarkensLightensAndKeeps() {
        for period in [3, 4] {
            for anti in [false, true] {
                var sum = 0
                var seen = Set<Int>()
                for y in 0..<12 {
                    for x in 0..<12 {
                        let v = StoryParams.diagonalSign(x: x, y: y, period: period, anti: anti, phase: 1)
                        sum += v
                        seen.insert(v)
                        // constante ao longo da diagonal
                        let (nx, ny) = anti ? (x + 1, y + 1) : (x + 1, y - 1)
                        XCTAssertEqual(v, StoryParams.diagonalSign(x: nx, y: ny, period: period, anti: anti, phase: 1))
                    }
                }
                XCTAssertEqual(seen, [-1, 0, 1], "escurece, mantém e clareia")
                XCTAssertEqual(sum, 0, "média zero: o tom geral não muda")
            }
        }
    }

    func testVersionsHaveDistinctSeedsAndNames() {
        let seeds = (1...10).map { StoryVersions.seed(42, version: $0) }
        XCTAssertEqual(seeds[0], 42, "versão 1 = semente do preview")
        XCTAssertEqual(Set(seeds).count, 10)
        XCTAssertEqual(StoryNames.fileName(index: 3, total: 50, prefix: "story", code: "abcde", naming: .sequentialCode, ext: "jpg", version: 2),
                       "story_003_v2_abcde.jpg")
        var o = StoryOptions()
        o.versionsPerImage = 99
        XCTAssertEqual(o.versions, 10)
    }

    func testOldSavedCustomAdjustmentsStillDecode() throws {
        let json = #"{"intensity":"custom","custom":{"geometry":false,"noiseMaxAmplitude":3}}"#.data(using: .utf8)!
        let o = try JSONDecoder().decode(StoryOptions.self, from: json)
        XCTAssertEqual(o.intensity, .custom)
        XCTAssertFalse(o.custom.geometry)
        XCTAssertEqual(o.custom.noiseMaxAmplitude, 3)
        XCTAssertFalse(o.custom.diagonal, "campo novo assume o padrão")
        XCTAssertEqual(o.versions, 1)
    }

    func testAllQualitiesAndBothJPEGModesAppear() {
        let o = options(.moderate)
        var qualities = Set<Int>(), progressive = Set<Bool>(), chroma = Set<Bool>()
        for seed: UInt64 in 0..<500 {
            let p = StoryParams.sample(o, seed: seed)
            qualities.insert(p.quality); progressive.insert(p.progressive); chroma.insert(p.chroma444)
        }
        XCTAssertEqual(qualities, Set(88...93))
        XCTAssertEqual(progressive, [true, false])
        XCTAssertEqual(chroma, [true, false])
    }

    func testPNGNeverVariesJPEGEncoding() {
        let o = options(.moderate, format: .png)
        for seed: UInt64 in 0..<200 {
            let p = StoryParams.sample(o, seed: seed)
            XCTAssertFalse(p.progressive)
            XCTAssertFalse(p.chroma444)
        }
    }

    /// Desligar uma etapa zera só ela; as outras mantêm o mesmo sorteio (o preview não "pula").
    func testTurningOffOneStepKeepsTheOthers() {
        var o = options(.custom)
        let before = StoryParams.sample(o, seed: 7)
        o.custom.noise = false
        o.custom.chromaticShift = false
        let after = StoryParams.sample(o, seed: 7)
        XCTAssertEqual(after.noiseAmplitude, 0)
        XCTAssertNil(after.chromaticChannel)
        XCTAssertEqual(after.cropFraction, before.cropFraction)
        XCTAssertEqual(after.rotationDegrees, before.rotationDegrees)
        XCTAssertEqual(after.brightness, before.brightness)
        XCTAssertEqual(after.grainOpacity, before.grainOpacity)
        XCTAssertEqual(after.quality, before.quality)
        XCTAssertEqual(after.code, before.code)
    }

    func testEverythingOffIsNeutralExceptEncoding() {
        var o = options(.custom)
        o.custom.geometry = false
        o.custom.photometric = false
        o.custom.noise = false
        o.custom.chromaticShift = false
        o.custom.filmGrain = false
        o.custom.detail = false
        o.custom.jpegVariation = false
        let p = StoryParams.sample(o, seed: 99)
        XCTAssertEqual(p.cropFraction, 0)
        XCTAssertEqual(p.rotationDegrees, 0)
        XCTAssertEqual(p.brightness, 0)
        XCTAssertEqual(p.noiseAmplitude, 0)
        XCTAssertEqual(p.grainOpacity, 0)
        XCTAssertEqual(p.sharpenIntensity, 0)
        XCTAssertEqual(p.softenRadius, 0)
        XCTAssertFalse(p.progressive)
        XCTAssertTrue((88...93).contains(p.quality), "a qualidade continua sorteada (re-encoding limpo)")
    }

    func testMirrorOnlyWhenEnabled() {
        var o = options(.light)
        XCTAssertFalse(StoryParams.sample(o, seed: 1).mirror)
        o.mirror = true
        XCTAssertTrue(StoryParams.sample(o, seed: 1).mirror)
    }

    func testCustomValuesAreClampedToRequestedLimits() {
        var o = options(.custom)
        o.custom.cropMaxPercent = 9
        o.custom.rotationMaxDegrees = 5
        o.custom.noiseMaxAmplitude = 50
        o.custom.grainMaxOpacityPercent = .nan
        o.custom.diagonalMaxAmplitude = 99
        o.custom.chromaticMaxPixels = 7
        o.custom.noiseMinAmplitude = 6
        o.custom.noiseMaxAmplitude = 3
        let a = o.adjustments
        XCTAssertEqual(a.cropMaxPercent, 5, "até o limite do Agressivo")
        XCTAssertEqual(a.rotationMaxDegrees, 3)
        XCTAssertEqual(a.noiseMaxAmplitude, 3)
        XCTAssertEqual(a.noiseMinAmplitude, 3, "mínimo nunca passa do máximo")
        XCTAssertEqual(a.grainMaxOpacityPercent, 1)
        XCTAssertEqual(a.diagonalMaxAmplitude, 12)
        XCTAssertEqual(a.chromaticMaxPixels, 2)
    }

    func testRotationZoomCoversCorners() {
        XCTAssertEqual(StoryParams.rotationZoom(width: 1080, height: 1920, degrees: 0), 1)
        let z = StoryParams.rotationZoom(width: 1080, height: 1920, degrees: 0.8)
        XCTAssertGreaterThan(z, 1.02)
        XCTAssertLessThan(z, 1.03)
        XCTAssertEqual(z, StoryParams.rotationZoom(width: 1080, height: 1920, degrees: -0.8), accuracy: 1e-12)
    }

    func testFileNames() {
        XCTAssertEqual(StoryNames.fileName(index: 1, total: 100, prefix: "story", code: "a8f3k", naming: .sequentialCode, ext: "jpg"), "story_001_a8f3k.jpg")
        XCTAssertEqual(StoryNames.fileName(index: 42, total: 7, prefix: "story", code: "x", naming: .sequential, ext: "png"), "story_042.png")
        XCTAssertEqual(StoryNames.fileName(index: 7, total: 1000, prefix: "Promoção Março!", code: "abcde", naming: .sequential, ext: "jpg"), "promocao_marco_0007.jpg")
        XCTAssertEqual(StoryNames.cleanPrefix("   "), "story")
    }

    // MARK: - Formato de saída (beta.37)

    func testOutputSizes() {
        func px(_ s: StorySize, _ w: Int, _ h: Int) -> [Int] { let r = s.pixels(sourceWidth: w, sourceHeight: h); return [r.width, r.height] }
        XCTAssertEqual(StorySize.allCases.map(\.label), ["9:16", "4:5", "1:1", "Original"])
        for (w, h) in [(1080, 1350), (1920, 1080), (333, 517)] {
            XCTAssertEqual(px(.story, w, h), [1080, 1920])
            XCTAssertEqual(px(.feed, w, h), [1080, 1350])
            XCTAssertEqual(px(.square, w, h), [1080, 1080])
            XCTAssertEqual(px(.original, w, h), [w, h], "Original mantém a entrada")
        }
        XCTAssertEqual(StorySize.allCases.map(\.folderSuffix), ["", "_4x5", "_1x1", "_original"])
    }

    func testOutputSizeIsSavedAndOldSettingsStayInStories() throws {
        XCTAssertEqual(StoryOptions().size, .story)
        for json in [#"{"fit":"cover"}"#, #"{"size":"formato-que-nao-existe"}"#, #"{"size":7}"#] {
            XCTAssertEqual(try JSONDecoder().decode(StoryOptions.self, from: Data(json.utf8)).size, .story, json)
        }
        for size in StorySize.allCases {
            var o = StoryOptions()
            o.size = size
            XCTAssertEqual(try JSONDecoder().decode(StoryOptions.self, from: JSONEncoder().encode(o)), o)
        }
    }

    /// Trocar o formato não muda o sorteio: a mesma semente dá os mesmos ajustes em 9:16, 4:5, 1:1 e Original.
    func testOutputSizeDoesNotChangeTheDraw() {
        var o = StoryOptions()
        o.intensity = .aggressive
        o.zoom = true
        o.setLinesEnabled(true)
        let base = StoryParams.sample(o, seed: 99)
        for size in StorySize.allCases {
            o.size = size
            XCTAssertEqual(StoryParams.sample(o, seed: 99), base)
        }
    }

    func testDecodingOldOrPartialSettingsKeepsDefaults() throws {
        let json = #"{"fit":"solid","prefix":"cliente"}"#.data(using: .utf8)!
        let o = try JSONDecoder().decode(StoryOptions.self, from: json)
        XCTAssertEqual(o.fit, .solid)
        XCTAssertEqual(o.prefix, "cliente")
        XCTAssertEqual(o.intensity, .light)
        XCTAssertFalse(o.mirror)
    }

    func testDominantColorPicksMostFrequent() {
        var px: [UInt8] = []
        for _ in 0..<70 { px += [220, 30, 30, 255] }   // vermelho
        for _ in 0..<30 { px += [20, 20, 200, 255] }   // azul
        for _ in 0..<50 { px += [0, 255, 0, 10] }      // verde quase transparente: ignorado
        let c = try? XCTUnwrap(DominantColor.compute(rgba: px))
        XCTAssertEqual(c?.r ?? 0, 220.0 / 255, accuracy: 0.01)
        XCTAssertEqual(c?.b ?? 1, 30.0 / 255, accuracy: 0.01)
        XCTAssertNil(DominantColor.compute(rgba: [0, 0, 0, 0]))
    }
}
