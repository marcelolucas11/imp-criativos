import Foundation

// 1.0.0-beta.23: efeitos de textura que rodam sobre os pixels já desenhados do Otimizador em Lote (Stories 9:16):
// serrilhado das bordas e linhas diagonais. Arquivo puro (só Foundation), para os testes automáticos rodarem sem o app.
//
// O buffer é RGBX de 8 bits, de cima para baixo (4 bytes por pixel), o mesmo que o `rasterize` do motor entrega.
// Tudo é inteiro e determinístico: a mesma semente dá o mesmo resultado, no preview e no arquivo final.
//
// Por que na CPU e não no Core Image:
// - o serrilhado precisa de reamostragem "nearest" exata e de um deslocamento por linha e coluna, que o Core Image
//   não faz sem um kernel próprio (Metal) — e as linhas precisam de pixel exato, sem filtro;
// - uma imagem 1080×1920 tem 2 milhões de pixels: cada passada é uma volta simples por um buffer, dezenas de ms.
enum StoryTextureEffects {

    // MARK: - Linhas diagonais

    /// Estado de um pixel numa camada de linhas: fora das faixas, faixa escura ou faixa de realce claro.
    static let bandNone = 0, bandDark = 1, bandLight = 2

    /// Cada linha é um par de faixas coladas dentro do período `spacing`: `thickness` px escuros e, logo depois,
    /// `highlight` px de realce claro (efeito de relevo / gravura); o resto do período fica intacto.
    /// Tudo em pixels inteiros: nada de reamostragem nem suavização, então as bordas das faixas saem firmes.
    static func band(k: Int, thickness: Int, highlight: Int) -> Int {
        k < thickness ? bandDark : (k < thickness + highlight ? bandLight : bandNone)
    }

    /// Estado do pixel (x, y) — com y de cima para baixo — numa camada. `slash == false`: `\` (x − y constante, desce para a
    /// direita); `slash == true`: `/` (x + y constante). Uma é o espelho exato da outra, com a mesma força.
    static func bandState(x: Int, y: Int, spacing: Int, thickness: Int, highlight: Int, slash: Bool, phase: Int) -> Int {
        let s = max(spacing, 2)
        let k = (((slash ? x + y : x - y) + phase) % s + s) % s
        return band(k: k, thickness: thickness, highlight: highlight)
    }

    /// Duas tabelas de 256 entradas: o valor de um canal depois de uma faixa escura e de uma faixa de realce passarem por cima.
    ///
    /// Tinta preta (faixa escura) e branca (realce); b = valor do canal de 0 a 1:
    /// - hard-light: escura = b·0 = 0 · realce = screen com branco = 1 (os dois extremos, então aparece em qualquer cor);
    /// - overlay: escura = 0 nas sombras e 2·b − 1 nas luzes · realce = 2·b nas sombras e 1 nas luzes.
    /// A opacidade mistura o original com esse resultado; o realce usa `lineHighlightRatio` da opacidade da faixa escura.
    /// No X, cada camada usa `lineCrossBalance` da opacidade.
    static func lineLUTs(blend: StoryLineBlend, opacity: Double, cross: Bool = false) -> (dark: [UInt8], light: [UInt8]) {
        let base = min(max(opacity.isFinite ? opacity : 0, 0), 1) * (cross ? StoryTexture.lineCrossBalance : 1)
        let aDark = base, aLight = base * StoryTexture.lineHighlightRatio
        var dark = [UInt8](repeating: 0, count: 256), light = [UInt8](repeating: 0, count: 256)
        for v in 0..<256 {
            let b = Double(v) / 255
            let darkTarget: Double, lightTarget: Double
            switch blend {
            case .hardLight:
                darkTarget = 0
                lightTarget = 1
            case .overlay:
                darkTarget = b < 0.5 ? 0 : 2 * b - 1
                lightTarget = b < 0.5 ? 2 * b : 1
            }
            func out(_ target: Double, _ a: Double) -> UInt8 { UInt8(min(max(((b + (target - b) * a) * 255).rounded(), 0), 255)) }
            dark[v] = out(darkTarget, aDark)
            light[v] = out(lightTarget, aLight)
        }
        return (dark, light)
    }

    /// Desenha as linhas diagonais. Só os pixels das faixas mudam; o resto fica intacto.
    /// No X, as duas diagonais entram em sequência (cada uma com a própria fase e `lineCrossBalance` da opacidade).
    static func applyLines(_ px: inout [UInt8], width W: Int, height H: Int, params p: StoryParams) {
        guard p.lineOpacity > 0, W > 0, H > 0, px.count >= W * H * 4 else { return }
        if p.lineStyle == .tone {
            applyToneLines(&px, width: W, height: H, params: p)
            return
        }
        if p.lineStyle == .stripe {
            applyStripeLines(&px, width: W, height: H, params: p)
            return
        }
        let s = min(max(p.lineSpacing, 4), 64)
        let t = min(max(p.lineThickness, 1), s - 2)
        let h = StoryTexture.lineHighlightWidth(spacing: s, thickness: t)
        let useBack = p.lineDirection != .slash
        let useFwd = p.lineDirection != .backslash
        let cross = useBack && useFwd
        let irr: Double = p.lineIrregularity.isFinite ? min(max(p.lineIrregularity, 0), 1) : 0
        if irr > 0 {
            let luts = inkLevelLUTs(blend: p.lineBlend, opacity: p.lineOpacity, cross: cross)
            let seedFwd: UInt64 = cross ? (p.lineSeed ^ 0x9E37_79B9_7F4A_7C15) : p.lineSeed
            px.withUnsafeMutableBufferPointer { (buf: inout UnsafeMutableBufferPointer<UInt8>) -> Void in
                if useBack {
                    inkIrregularLayer(buf, width: W, height: H, spacing: s, thickness: t, highlight: h, irregularity: irr,
                                      luts: luts, slash: false, phase: p.linePhase, seed: p.lineSeed)
                }
                if useFwd {
                    inkIrregularLayer(buf, width: W, height: H, spacing: s, thickness: t, highlight: h, irregularity: irr,
                                      luts: luts, slash: true, phase: cross ? p.linePhase2 : p.linePhase, seed: seedFwd)
                }
            }
            return
        }
        let luts = lineLUTs(blend: p.lineBlend, opacity: p.lineOpacity, cross: cross)
        let phaseBack = p.linePhase
        // no X a segunda diagonal tem fase própria; sozinha, a `/` usa a mesma fase da `\`
        let phaseFwd = cross ? p.linePhase2 : p.linePhase
        px.withUnsafeMutableBufferPointer { buf in
            luts.dark.withUnsafeBufferPointer { ld in
                luts.light.withUnsafeBufferPointer { ll in
                    for y in 0..<H {
                        // contadores que andam 1 por pixel (evita uma divisão por pixel)
                        var kb = (((phaseBack - y) % s) + s) % s
                        var kf = (((phaseFwd + y) % s) + s) % s
                        var o = y * W * 4
                        for _ in 0..<W {
                            if useBack {
                                if kb < t {
                                    buf[o] = ld[Int(buf[o])]; buf[o + 1] = ld[Int(buf[o + 1])]; buf[o + 2] = ld[Int(buf[o + 2])]
                                } else if kb < t + h {
                                    buf[o] = ll[Int(buf[o])]; buf[o + 1] = ll[Int(buf[o + 1])]; buf[o + 2] = ll[Int(buf[o + 2])]
                                }
                            }
                            if useFwd {
                                if kf < t {
                                    buf[o] = ld[Int(buf[o])]; buf[o + 1] = ld[Int(buf[o + 1])]; buf[o + 2] = ld[Int(buf[o + 2])]
                                } else if kf < t + h {
                                    buf[o] = ll[Int(buf[o])]; buf[o + 1] = ll[Int(buf[o + 1])]; buf[o + 2] = ll[Int(buf[o + 2])]
                                }
                            }
                            kb += 1
                            if kb == s { kb = 0 }
                            kf += 1
                            if kf == s { kf = 0 }
                            o += 4
                        }
                    }
                }
            }
        }
    }

    // MARK: - Gravura irregular (beta.30)

    /// Passos de força da Gravura irregular: cada trecho usa a tabela mais próxima da própria força.
    static let inkLevels = 32

    /// `lineLUTs` para cada força de 0 a `inkLevels`: [força][faixa escura, realce][valor], tudo num vetor só.
    static func inkLevelLUTs(blend: StoryLineBlend, opacity: Double, cross: Bool) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity((inkLevels + 1) * 512)
        for i in 0...inkLevels {
            let part: Double = Double(i) / Double(inkLevels)
            let l = lineLUTs(blend: blend, opacity: opacity * part, cross: cross)
            out += l.dark
            out += l.light
        }
        return out
    }

    /// Quantos px a linha anda dentro do próprio período (0 a `room`, a folga entre as linhas): nunca encosta na vizinha.
    static func inkShift(line: Int, room: Int, irregularity r: Double, seed: UInt64) -> Int {
        let span: Double = Double(room + 1) * wander(r)
        return min(room, Int(hash01(line, -7, seed) * span))
    }

    /// Uma família de linhas da Gravura com irregularidade: as faixas continuam em pixel exato a 45°, mas cada linha sai um
    /// pouco do lugar e é feita dos mesmos trechos do Tom (`toneStrength`): força diferente, e alguns somem.
    static func inkIrregularLayer(_ buf: UnsafeMutableBufferPointer<UInt8>, width W: Int, height H: Int, spacing s: Int,
                                  thickness t: Int, highlight h: Int, irregularity r: Double, luts: [UInt8],
                                  slash: Bool, phase: Int, seed: UInt64) {
        let room: Int = max(0, s - t - h)
        let segLen: Double = StoryTexture.toneSegmentLength
        let diag: Double = 0.5.squareRoot()
        luts.withUnsafeBufferPointer { (lut: UnsafeBufferPointer<UInt8>) -> Void in
            for y in 0..<H {
                let start: Int = phase + (slash ? y : -y)
                var k: Int = ((start % s) + s) % s
                var line: Int = (start - k) / s
                var shift: Int = inkShift(line: line, room: room, irregularity: r, seed: seed)
                var o: Int = y * W * 4
                for x in 0..<W {
                    let d: Int = k - shift
                    if d >= 0 && d < t + h {
                        let along: Double = Double(slash ? x - y : x + y) * diag
                        let f: Double = toneStrength(line: line, along: along, segmentLength: segLen, irregularity: r, seed: seed)
                        let level: Int = Int((f * Double(inkLevels)).rounded())
                        if level > 0 {
                            let base: Int = level * 512 + (d < t ? 0 : 256)
                            buf[o] = lut[base + Int(buf[o])]
                            buf[o + 1] = lut[base + Int(buf[o + 1])]
                            buf[o + 2] = lut[base + Int(buf[o + 2])]
                        }
                    }
                    k += 1
                    if k == s {
                        k = 0
                        line += 1
                        shift = inkShift(line: line, room: room, irregularity: r, seed: seed)
                    }
                    o += 4
                }
            }
        }
    }

    // MARK: - Linhas no tom (beta.25)

    /// Número de 0 a 1 tirado de (a, b, semente): sempre o mesmo para os mesmos valores.
    @inline(__always)
    static func hash01(_ a: Int, _ b: Int, _ seed: UInt64) -> Double {
        let ka: UInt64 = UInt64(bitPattern: Int64(a)) &* 0x9E37_79B9_7F4A_7C15
        let kb: UInt64 = UInt64(bitPattern: Int64(b)) &* 0xC2B2_AE3D_27D4_EB4F
        var h: UInt64 = seed &+ ka &+ kb
        h ^= h >> 30
        h = h &* 0xBF58_476D_1CE4_E5B9
        h ^= h >> 27
        h = h &* 0x94D0_49BB_1331_11EB
        h ^= h >> 31
        return Double(h >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    @inline(__always)
    static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Força do risco num trecho de uma linha (0 = falha). Sem irregularidade, sempre 1.
    /// Com irregularidade `r` (0 a 1): uma fração `r` dos trechos some, em lugares sorteados pela semente (beta.30: antes era 0,3·r),
    /// e a força dos outros varia entre 1 − 0,7·r e 1.
    @inline(__always)
    static func segmentStrength(line: Int, segment: Int, irregularity r: Double, seed: UInt64) -> Double {
        guard r > 0 else { return 1 }
        if hash01(line, segment, seed) < r { return 0 }
        return 1 - r * 0.7 * hash01(line, segment, seed ^ 0x5DEE_CE66)
    }

    /// beta.30: quanto do espaço livre a linha usa para sair do lugar: tudo a partir de 50% de irregularidade.
    @inline(__always)
    static func wander(_ r: Double) -> Double { min(1, 2 * r) }

    /// Perfil de uma linha no Tom: quanto o brilho muda a `d` px do centro (−1 = escurece tudo o que a força permite,
    /// +0,5 = clareia metade disso). Miolo escuro de `thickness` px com 1 px de borda suave e, colado de um lado,
    /// um brilho fraco de ~2 px. Nada de degrau duro: é isso que tira a cara de "padrão digital".
    @inline(__always)
    static func toneProfile(distance d: Double, thickness t: Double) -> Double {
        let half = t / 2
        let dark = 1 - smoothstep(half - 0.5, half + 0.5, abs(d))
        let glow = max(0, 1 - abs(d - (half + 1)) / 1.2)
        return -dark + 0.5 * glow
    }

    /// Quanto da linha entra num pixel com luminância `luma` (0 a 1): as áreas muito claras (texto branco, luzes) quase não recebem.
    @inline(__always)
    static func toneProtection(luma: Double) -> Double { 1 - smoothstep(0.72, 0.97, luma) }

    /// Multiplica R, G e B pelo mesmo fator (a cor fica a mesma, só o brilho muda). Para clarear, o fator para antes
    /// de o canal mais forte estourar — senão a proporção entre os canais, e com ela a cor, mudaria.
    @inline(__always)
    static func toneScale(r: UInt8, g: UInt8, b: UInt8, factor: Double) -> (UInt8, UInt8, UInt8) {
        var f: Double = max(factor, 0)
        if f > 1 {
            let m: Double = Double(max(r, max(g, b)))
            if m > 0 { f = min(f, 255 / m) }
        }
        let k: Double = f
        func c(_ v: UInt8) -> UInt8 {
            let x: Double = (Double(v) * k).rounded()
            return UInt8(min(max(x, 0), 255))
        }
        return (c(r), c(g), c(b))
    }

    /// Linhas no tom da imagem. Cada camada é uma família de linhas paralelas com ângulo `lineAngle` (graus a partir da horizontal),
    /// espaçadas `lineSpacing` px (distância de uma linha à outra) e com miolo de `lineThickness` px. Com irregularidade, cada linha
    /// anda um pouco para o lado e é feita de trechos de ~36 px com força diferente (alguns somem), como chuva ou filme riscado.
    /// `lineOpacity` é a variação máxima de brilho no centro da linha. No X as duas camadas entram em sequência.
    static func applyToneLines(_ px: inout [UInt8], width W: Int, height H: Int, params p: StoryParams) {
        guard p.lineOpacity > 0, W > 0, H > 0, px.count >= W * H * 4 else { return }
        let spacingPx: Int = min(max(p.lineSpacing, 4), 64)
        let s: Double = Double(spacingPx)
        let t: Double = Double(min(max(p.lineThickness, 1), spacingPx - 2))
        let irr: Double = p.lineIrregularity.isFinite ? p.lineIrregularity : 0
        let r: Double = min(max(irr, 0), 1)
        let angle: Double = p.lineAngle.isFinite ? p.lineAngle : 45
        let theta: Double = min(max(angle, 10), 80) * Double.pi / 180
        let sn: Double = Foundation.sin(theta)
        let cs: Double = Foundation.cos(theta)
        let useBack: Bool = p.lineDirection != .slash
        let useFwd: Bool = p.lineDirection != .backslash
        let cross: Bool = useBack && useFwd
        let balance: Double = cross ? StoryTexture.lineCrossBalance : 1
        let amp: Double = min(max(p.lineOpacity, 0), 0.6) * balance
        // quanto cada linha pode andar para o lado sem encostar na vizinha
        let room: Double = max(0, (s - t - 2) / 2)
        let maxShift: Double = wander(r) * room
        let reach: Double = t / 2 + 2.3
        let phaseFwd: Double = Double(cross ? p.linePhase2 : p.linePhase)
        let seedFwd: UInt64 = cross ? (p.lineSeed ^ 0x9E37_79B9_7F4A_7C15) : p.lineSeed
        let geo = ToneGeometry(spacing: s, thickness: t, irregularity: r, sin: sn, cos: cs, amplitude: amp, maxShift: maxShift, reach: reach)
        px.withUnsafeMutableBufferPointer { (buf: inout UnsafeMutableBufferPointer<UInt8>) -> Void in
            if useBack { toneLayer(buf, width: W, height: H, geo: geo, slash: false, phase: Double(p.linePhase), seed: p.lineSeed) }
            if useFwd { toneLayer(buf, width: W, height: H, geo: geo, slash: true, phase: phaseFwd, seed: seedFwd) }
        }
    }

    /// Medidas de uma passada de linhas no tom (as mesmas para as duas diagonais do X).
    struct ToneGeometry {
        let spacing: Double
        let thickness: Double
        let irregularity: Double
        let sin: Double
        let cos: Double
        let amplitude: Double
        let maxShift: Double
        let reach: Double
    }

    /// Uma família de linhas paralelas no tom.
    /// n: posição perpendicular às linhas (px) · u: posição ao longo da linha (px), com y de cima para baixo.
    /// `\`: n = x·sen − y·cos, u = x·cos + y·sen  ·  `/`: n = x·sen + y·cos, u = x·cos − y·sen.
    static func toneLayer(_ buf: UnsafeMutableBufferPointer<UInt8>, width W: Int, height H: Int, geo g: ToneGeometry,
                          slash: Bool, phase: Double, seed: UInt64) {
        let s: Double = g.spacing
        let ny: Double = slash ? g.cos : -g.cos
        let uy: Double = slash ? -g.sin : g.sin
        let segLen: Double = StoryTexture.toneSegmentLength
        for y in 0..<H {
            var n: Double = Double(y) * ny + phase
            var u: Double = Double(y) * uy
            var o: Int = y * W * 4
            for _ in 0..<W {
                let q: Double = n / s
                let line: Int = Int(q.rounded(.down))
                var shift: Double = 0
                if g.maxShift > 0 {
                    let h: Double = hash01(line, -7, seed)
                    shift = (h * 2 - 1) * g.maxShift
                }
                let frac: Double = q - Double(line)
                let d: Double = frac * s - s / 2 - shift
                if abs(d) <= g.reach {
                    let profile: Double = toneProfile(distance: d, thickness: g.thickness)
                    let strength: Double = toneStrength(line: line, along: u, segmentLength: segLen, irregularity: g.irregularity, seed: seed)
                    if profile != 0 && strength > 0 {
                        let R: UInt8 = buf[o], G: UInt8 = buf[o + 1], B: UInt8 = buf[o + 2]
                        let lr: Double = 0.299 * Double(R)
                        let lg: Double = 0.587 * Double(G)
                        let lb: Double = 0.114 * Double(B)
                        let luma: Double = (lr + lg + lb) / 255
                        let k: Double = g.amplitude * profile * strength * toneProtection(luma: luma)
                        if k != 0 {
                            let out = toneScale(r: R, g: G, b: B, factor: 1 + k)
                            buf[o] = out.0
                            buf[o + 1] = out.1
                            buf[o + 2] = out.2
                        }
                    }
                }
                n += g.sin
                u += g.cos
                o += 4
            }
        }
    }

    /// Força do risco num ponto da linha: os trechos têm força própria e a passagem de um para o outro é suave.
    @inline(__always)
    static func toneStrength(line: Int, along u: Double, segmentLength: Double, irregularity r: Double, seed: UInt64) -> Double {
        guard r > 0 else { return 1 }
        let offset: Double = hash01(line, -3, seed) * 8
        let a: Double = u / segmentLength + offset
        let j: Int = Int(a.rounded(.down))
        let f: Double = smoothstep(0, 1, a - Double(j))
        let s0: Double = segmentStrength(line: line, segment: j, irregularity: r, seed: seed)
        let s1: Double = segmentStrength(line: line, segment: j + 1, irregularity: r, seed: seed)
        return s0 + (s1 - s0) * f
    }

    // MARK: - Listras suaves (beta.28)

    /// Passos da tabela da onda num período (potência de 2: o índice dá a volta com `& (stripeWaveSteps − 1)`).
    static let stripeWaveSteps = 1024

    /// Uma volta da onda senoidal: faixa clara (positivo) e escura (negativo) com a mesma largura, sem borda dura.
    static let stripeWave: [Double] = (0..<stripeWaveSteps).map { (i: Int) -> Double in
        let a: Double = 2 * Double.pi * Double(i) / Double(stripeWaveSteps)
        return Foundation.sin(a)
    }

    @inline(__always)
    private static func unitClamp(_ v: Double) -> Double { min(max(v, 0), 1) }

    /// Quanto da faixa CLARA entra conforme a luminância (0–255, já suavizada): nada no preto, cheio dos meios-tons até as
    /// luzes e 40% perto do branco (lá o canal já está no teto, então o branco puro não muda).
    static let stripeLightWeight: [Double] = (0..<256).map { (v: Int) -> Double in
        let l: Double = Double(v) / 255
        let rise: Double = unitClamp(l / 0.45)
        let top: Double = max(0.4, unitClamp((1 - l) / 0.20))
        return rise * top
    }

    /// Quanto da faixa ESCURA entra conforme a luminância: nada no preto puro (não tem o que escurecer), cheio nos
    /// meios-tons e sumindo nas luzes (o texto branco fica limpo).
    static let stripeDarkWeight: [Double] = (0..<256).map { (v: Int) -> Double in
        let l: Double = Double(v) / 255
        let fall: Double = unitClamp((1 - l) / 0.30)
        let floor0: Double = unitClamp(l / 0.08)
        return fall * floor0
    }

    /// Luminância (0–255) suavizada por uma caixa de `radius` px nas duas direções. Serve só para o peso das listras
    /// (o desenho delas não é borrado): assim a força não pula de um pixel para o outro em texturas finas, como cabelo.
    static func blurredLuma(_ px: [UInt8], width W: Int, height H: Int, radius r: Int) -> [UInt8] {
        let n = W * H
        guard W > 0, H > 0, px.count >= n * 4 else { return [UInt8](repeating: 0, count: max(n, 0)) }
        var lum = [Int32](repeating: 0, count: n)
        px.withUnsafeBufferPointer { (p: UnsafeBufferPointer<UInt8>) -> Void in
            lum.withUnsafeMutableBufferPointer { (l: inout UnsafeMutableBufferPointer<Int32>) -> Void in
                for i in 0..<n {
                    let o: Int = i * 4
                    let r0: Int = 77 * Int(p[o])
                    let g0: Int = 150 * Int(p[o + 1])
                    let b0: Int = 29 * Int(p[o + 2])
                    l[i] = Int32((r0 + g0 + b0) >> 8)
                }
            }
        }
        guard r > 0 else { return lum.map { (v: Int32) -> UInt8 in UInt8(truncatingIfNeeded: v) } }
        let win: Int32 = Int32(2 * r + 1)
        var tmp = [Int32](repeating: 0, count: n)
        var out = [UInt8](repeating: 0, count: n)
        lum.withUnsafeBufferPointer { (l: UnsafeBufferPointer<Int32>) -> Void in
            tmp.withUnsafeMutableBufferPointer { (t: inout UnsafeMutableBufferPointer<Int32>) -> Void in
                // horizontal: soma corrida, repetindo o pixel da borda
                for y in 0..<H {
                    let row: Int = y * W
                    var sum: Int32 = 0
                    for k in -r...r {
                        let xk: Int = min(max(k, 0), W - 1)
                        sum += l[row + xk]
                    }
                    for x in 0..<W {
                        t[row + x] = sum
                        let xin: Int = min(x + r + 1, W - 1)
                        let xout: Int = max(x - r, 0)
                        sum += l[row + xin] - l[row + xout]
                    }
                }
            }
        }
        let area: Int32 = win * win
        let half: Int32 = area / 2
        tmp.withUnsafeBufferPointer { (t: UnsafeBufferPointer<Int32>) -> Void in
            out.withUnsafeMutableBufferPointer { (o: inout UnsafeMutableBufferPointer<UInt8>) -> Void in
                // vertical, e divide pela área da caixa
                for x in 0..<W {
                    var sum: Int32 = 0
                    for k in -r...r {
                        let yk: Int = min(max(k, 0), H - 1)
                        sum += t[yk * W + x]
                    }
                    for y in 0..<H {
                        let avg: Int32 = (sum + half) / area
                        o[y * W + x] = UInt8(truncatingIfNeeded: min(Int32(255), avg))
                        let yin: Int = min(y + r + 1, H - 1)
                        let yout: Int = max(y - r, 0)
                        sum += t[yin * W + x] - t[yout * W + x]
                    }
                }
            }
        }
        return out
    }

    /// beta.30: divisa entre as listras `i − 1` e `i`, em períodos. Sem irregularidade é o próprio `i`; com ela, anda até
    /// ±0,25·`wander(r)`, então a largura de cada listra fica entre metade e uma vez e meia o espaçamento, e a média continua igual.
    static func stripeEdge(_ i: Int, irregularity r: Double, seed: UInt64) -> Double {
        let h: Double = hash01(i, -7, seed)
        return Double(i) + (h * 2 - 1) * 0.25 * wander(r)
    }

    /// beta.30: percorre uma linha de pixels guardando a listra atual (as divisas só são recalculadas quando a listra muda).
    struct StripeCursor {
        let irregularity: Double
        let seed: UInt64
        var line: Int
        var lo: Double
        var hi: Double

        init(n: Double, irregularity r: Double, seed: UInt64) {
            self.irregularity = r
            self.seed = seed
            var i: Int = Int(n.rounded(.down))
            if n < StoryTextureEffects.stripeEdge(i, irregularity: r, seed: seed) { i -= 1 }
            line = i
            lo = StoryTextureEffects.stripeEdge(i, irregularity: r, seed: seed)
            hi = StoryTextureEffects.stripeEdge(i + 1, irregularity: r, seed: seed)
        }

        /// Onda (−1 a 1) já com a força do trecho. `n` (em períodos) só pode crescer de uma chamada para a outra.
        mutating func value(n: Double, along u: Double) -> Double {
            while n >= hi {
                line += 1
                lo = hi
                hi = StoryTextureEffects.stripeEdge(line + 1, irregularity: irregularity, seed: seed)
            }
            let f: Double = (n - lo) / (hi - lo)
            let step: Int = Int((f * Double(StoryTextureEffects.stripeWaveSteps)).rounded(.down)) & (StoryTextureEffects.stripeWaveSteps - 1)
            let strength: Double = StoryTextureEffects.toneStrength(line: line, along: u, segmentLength: StoryTexture.toneSegmentLength,
                                                irregularity: irregularity, seed: seed)
            return StoryTextureEffects.stripeWave[step] * strength
        }
    }

    /// Listras suaves e neutras, como a trama de impressão do criativo de referência.
    ///
    /// - Onda senoidal de período `lineSpacing` px, a `lineAngle` graus da horizontal (mesma convenção do Tom:
    ///   `\` n = x·sen − y·cos, `/` n = x·sen + y·cos).
    /// - beta.30: com irregularidade, cada listra tem a própria largura (`stripeEdge`) e trechos de força diferente, com falhas
    ///   (`toneStrength`, os mesmos do Tom). A onda vale zero na divisa entre duas listras, então nada disso cria degrau.
    /// - Soma o MESMO valor em R, G e B: `lineOpacity · onda · peso · 255`. A faixa clara fica levemente acinzentada e a escura
    ///   um pouco mais saturada — é o que diferencia do Tom (que multiplica e mantém a cor exata) e da Gravura (preto e branco).
    /// - O peso vem da luminância suavizada da imagem ANTES das listras (`stripeLightWeight` e `stripeDarkWeight`):
    ///   preto e branco puros não mudam.
    /// - No X as duas famílias somam no mesmo passo, cada uma com `lineCrossBalance` da força e a própria fase.
    static func applyStripeLines(_ px: inout [UInt8], width W: Int, height H: Int, params p: StoryParams) {
        guard p.lineOpacity > 0, W > 0, H > 0, px.count >= W * H * 4 else { return }
        let spacing: Double = Double(min(max(p.lineSpacing, 4), 64))
        let angle: Double = p.lineAngle.isFinite ? p.lineAngle : 55
        let theta: Double = min(max(angle, 10), 80) * Double.pi / 180
        let sn: Double = Foundation.sin(theta)
        let cs: Double = Foundation.cos(theta)
        let useBack: Bool = p.lineDirection != .slash
        let useFwd: Bool = p.lineDirection != .backslash
        let cross: Bool = useBack && useFwd
        let balance: Double = cross ? StoryTexture.lineCrossBalance : 1
        let amp: Double = min(max(p.lineOpacity, 0), 0.3) * balance * 255
        let radius: Int = max(1, Int((spacing * 0.3).rounded()))
        let luma: [UInt8] = blurredLuma(px, width: W, height: H, radius: radius)
        let steps: Int = stripeWaveSteps
        let mask: Int = steps - 1
        let scale: Double = Double(steps) / spacing
        let stepX: Double = sn * scale
        let phaseBack: Double = Double(p.linePhase)
        let phaseFwd: Double = Double(cross ? p.linePhase2 : p.linePhase)
        let irr: Double = p.lineIrregularity.isFinite ? min(max(p.lineIrregularity, 0), 1) : 0
        if irr > 0 {
            let seedFwd: UInt64 = cross ? (p.lineSeed ^ 0x9E37_79B9_7F4A_7C15) : p.lineSeed
            let up: [Double] = stripeLightWeight, down: [Double] = stripeDarkWeight
            for y in 0..<H {
                let yd: Double = Double(y)
                var back = StripeCursor(n: (phaseBack - yd * cs) / spacing, irregularity: irr, seed: p.lineSeed)
                var fwd = StripeCursor(n: (phaseFwd + yd * cs) / spacing, irregularity: irr, seed: seedFwd)
                for x in 0..<W {
                    let xd: Double = Double(x)
                    let i: Int = y * W + x
                    let l: Int = Int(luma[i])
                    var w: Double = 0
                    if useBack {
                        let v: Double = back.value(n: (phaseBack - yd * cs + xd * sn) / spacing, along: xd * cs + yd * sn)
                        w += v * (v > 0 ? up[l] : down[l])
                    }
                    if useFwd {
                        let v: Double = fwd.value(n: (phaseFwd + yd * cs + xd * sn) / spacing, along: xd * cs - yd * sn)
                        w += v * (v > 0 ? up[l] : down[l])
                    }
                    if w != 0 {
                        let d: Double = w * amp
                        for c in 0..<3 {
                            let o: Int = i * 4 + c
                            let q: Double = (Double(px[o]) + d).rounded()
                            px[o] = UInt8(min(max(q, 0), 255))
                        }
                    }
                }
            }
            return
        }
        stripeWave.withUnsafeBufferPointer { (wave: UnsafeBufferPointer<Double>) -> Void in
            stripeLightWeight.withUnsafeBufferPointer { (up: UnsafeBufferPointer<Double>) -> Void in
                stripeDarkWeight.withUnsafeBufferPointer { (down: UnsafeBufferPointer<Double>) -> Void in
                    luma.withUnsafeBufferPointer { (lum: UnsafeBufferPointer<UInt8>) -> Void in
                        px.withUnsafeMutableBufferPointer { (buf: inout UnsafeMutableBufferPointer<UInt8>) -> Void in
                            for y in 0..<H {
                                var nb: Double = (phaseBack - Double(y) * cs) * scale
                                var nf: Double = (phaseFwd + Double(y) * cs) * scale
                                var o: Int = y * W * 4
                                var i: Int = y * W
                                for _ in 0..<W {
                                    let l: Int = Int(lum[i])
                                    var w: Double = 0
                                    if useBack {
                                        let v: Double = wave[Int(nb.rounded(.down)) & mask]
                                        w += v * (v > 0 ? up[l] : down[l])
                                    }
                                    if useFwd {
                                        let v: Double = wave[Int(nf.rounded(.down)) & mask]
                                        w += v * (v > 0 ? up[l] : down[l])
                                    }
                                    if w != 0 {
                                        let d: Double = w * amp
                                        for c in 0..<3 {
                                            let x: Double = (Double(buf[o + c]) + d).rounded()
                                            buf[o + c] = UInt8(min(max(x, 0), 255))
                                        }
                                    }
                                    nb += stepX
                                    nf += stepX
                                    o += 4
                                    i += 1
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Serrilhado das bordas

    /// Força da borda (diferença de luminância, 0–255) a partir da qual o serrilhado começa e onde chega ao máximo.
    /// Ruído, granulação e degradês ficam abaixo disso; texto, botões e contornos fortes ficam acima.
    static let edgeLow = 30
    static let edgeHigh = 90

    private static func mix(_ v: UInt64) -> UInt64 {
        var z = v &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Máscara de bordas (0–255): Sobel na luminância, depois uma dilatação de 2px para cobrir a vizinhança da borda.
    /// Exposta para os testes.
    static func edgeMask(_ px: [UInt8], width W: Int, height H: Int) -> [UInt8] {
        let n = W * H
        guard W >= 3, H >= 3, px.count >= n * 4 else { return [UInt8](repeating: 0, count: max(n, 0)) }
        var lum = [UInt8](repeating: 0, count: n)
        px.withUnsafeBufferPointer { p in
            lum.withUnsafeMutableBufferPointer { l in
                for i in 0..<n {
                    let o = i * 4
                    l[i] = UInt8(truncatingIfNeeded: (77 * Int(p[o]) + 150 * Int(p[o + 1]) + 29 * Int(p[o + 2])) >> 8)
                }
            }
        }
        var edge = [UInt8](repeating: 0, count: n)
        lum.withUnsafeBufferPointer { l in
            edge.withUnsafeMutableBufferPointer { e in
                for y in 1..<(H - 1) {
                    let r0 = (y - 1) * W, r1 = y * W, r2 = (y + 1) * W
                    for x in 1..<(W - 1) {
                        let tl = Int(l[r0 + x - 1]), tc = Int(l[r0 + x]), tr = Int(l[r0 + x + 1])
                        let ml = Int(l[r1 + x - 1]), mr = Int(l[r1 + x + 1])
                        let bl = Int(l[r2 + x - 1]), bc = Int(l[r2 + x]), br = Int(l[r2 + x + 1])
                        let gx = (tr + 2 * mr + br) - (tl + 2 * ml + bl)
                        let gy = (bl + 2 * bc + br) - (tl + 2 * tc + tr)
                        // um degrau de altura D dá |gx| = 4D, então /4 devolve a altura do degrau
                        e[r1 + x] = UInt8(min(255, (abs(gx) + abs(gy)) / 4))
                    }
                }
            }
        }
        let radius = 2
        var wide = [UInt8](repeating: 0, count: n)
        edge.withUnsafeBufferPointer { e in
            wide.withUnsafeMutableBufferPointer { w in
                for y in 0..<H {
                    let row = y * W
                    for x in 0..<W {
                        var m: UInt8 = 0
                        let lo = max(0, x - radius), hi = min(W - 1, x + radius)
                        for k in lo...hi { m = max(m, e[row + k]) }
                        w[row + x] = m
                    }
                }
            }
        }
        var mask = [UInt8](repeating: 0, count: n)
        wide.withUnsafeBufferPointer { w in
            mask.withUnsafeMutableBufferPointer { m in
                for y in 0..<H {
                    let lo = max(0, y - radius), hi = min(H - 1, y + radius)
                    for x in 0..<W {
                        var v: UInt8 = 0
                        for k in lo...hi { v = max(v, w[k * W + x]) }
                        m[y * W + x] = v
                    }
                }
            }
        }
        return mask
    }

    /// Serrilhado: quebra a suavidade (anti-aliasing) só onde há borda forte. Fora das bordas, nada muda.
    ///
    /// Em cada pixel da zona de borda, o valor vem de outro pixel da própria imagem:
    /// 1. reamostragem *nearest* por degraus: a grade é reduzida a `f` (de 100% a 50%, conforme o nível) e ampliada de volta
    ///    sem suavizar, o que cria os degraus "de escada" nos contornos;
    /// 2. jitter por linha e por coluna: cada linha da imagem anda de −J a +J px na horizontal e cada coluna de −J a +J px na
    ///    vertical (J de 0 a 3 conforme o nível), o que rasga as bordas como num sinal ruim.
    /// A mistura com o original segue a força da borda (suave perto do limiar, total nas bordas fortes).
    static func applyEdgeJitter(_ px: inout [UInt8], width W: Int, height H: Int, level: Double, seed: UInt64) {
        guard level > 0, level.isFinite, W >= 8, H >= 8, px.count >= W * H * 4 else { return }
        let L = min(level, 1)
        let mask = edgeMask(px, width: W, height: H)

        var weight = [Int](repeating: 0, count: 256)
        for v in 0..<256 {
            weight[v] = min(256, max(0, (v - edgeLow) * 256 / (edgeHigh - edgeLow)))
        }

        let f = 1 - 0.5 * L
        var mapX = [Int](repeating: 0, count: W)
        var mapY = [Int](repeating: 0, count: H)
        for x in 0..<W { mapX[x] = min(W - 1, Int((Double(Int(Double(x) * f)) / f).rounded())) }
        for y in 0..<H { mapY[y] = min(H - 1, Int((Double(Int(Double(y) * f)) / f).rounded())) }

        let J = Int((L * 3).rounded())
        var rowOff = [Int](repeating: 0, count: H)
        var colOff = [Int](repeating: 0, count: W)
        if J > 0 {
            let span = UInt64(2 * J + 1)
            for y in 0..<H { rowOff[y] = Int(mix(seed ^ (UInt64(y) &* 0xD6E8_FEB8_6659_FD93)) % span) - J }
            for x in 0..<W { colOff[x] = Int(mix(~seed ^ (UInt64(x) &* 0xA24B_AED4_963E_E407)) % span) - J }
        }

        var out = px
        px.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                mask.withUnsafeBufferPointer { m in
                    for y in 0..<H {
                        let ro = rowOff[y], sy0 = mapY[y]
                        for x in 0..<W {
                            let w = weight[Int(m[y * W + x])]
                            if w == 0 { continue }
                            let sx = min(max(mapX[x] + ro, 0), W - 1)
                            let sy = min(max(sy0 + colOff[x], 0), H - 1)
                            let so = (sy * W + sx) * 4
                            let d = (y * W + x) * 4
                            for c in 0..<3 {
                                dst[d + c] = UInt8((Int(src[d + c]) * (256 - w) + Int(src[so + c]) * w) >> 8)
                            }
                        }
                    }
                }
            }
        }
        px = out
    }

    // MARK: - Hash novo (beta.29)

    /// Quantos blocos mudam e o tamanho de cada um (alinhado aos blocos 16×16 do JPEG 4:2:0).
    static let hashBlocks = 8
    static let hashBlockSize = 16
    /// Quanto cada canal anda no bloco (em níveis de 0–255). ±2 num quadrado de 16 px é invisível, mas muda o
    /// coeficiente DC do JPEG mesmo com qualidade 93, então o arquivo sai com bytes (e hash) diferentes.
    static let hashDelta = 2

    /// Troca invisível de pixels para o arquivo ter um hash novo (MD5/SHA), diferente do original e de outra versão.
    /// Sorteia `hashBlocks` blocos de 16×16 (posição e sentido) a partir de `seed` e soma ou tira `hashDelta` nos três
    /// canais de cada pixel do bloco (sem passar de 0 nem de 255: perto da ponta, anda para o outro lado).
    /// A mesma semente dá sempre os mesmos blocos, no Mac e no Windows.
    static func applyHashNudge(_ px: inout [UInt8], width W: Int, height H: Int, seed: UInt64) {
        guard seed != 0, W > 0, H > 0, px.count >= W * H * 4 else { return }
        var rng = SeededRandom(seed: seed)
        let b = hashBlockSize, d = hashDelta
        let cols = UInt64(max(1, W / b)), rows = UInt64(max(1, H / b))
        for _ in 0..<hashBlocks {
            let bx = Int(rng.next() % cols) * b
            let by = Int(rng.next() % rows) * b
            let up = rng.next() & 1 == 1
            for y in by..<min(by + b, H) {
                for x in bx..<min(bx + b, W) {
                    let o = (y * W + x) * 4
                    for c in 0..<3 {
                        let v = Int(px[o + c])
                        let n = up ? (v <= 255 - d ? v + d : v - d) : (v >= d ? v - d : v + d)
                        px[o + c] = UInt8(n)
                    }
                }
            }
        }
    }
}
