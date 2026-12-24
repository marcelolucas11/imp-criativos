import Foundation

// 1.0.0-beta.35: versões de cada vídeo (capas × aberturas × ritmos × textos × trilhas) e o sorteio de combinações com seed.
// As mesmas contas de VideoVersions.cs (Windows), conferidas na paridade.

/// Uma combinação de capa, abertura, ritmo, textos e trilha (posições a partir de 0).
struct VideoVersion: Equatable, Sendable {
    var cover = 0
    var title = 0
    var call = 0
    var cta = 0
    var music = 0
    var opening = 0
    var pace = 0

    subscript(slot: VideoTextSlot) -> Int {
        switch slot {
        case .title: return title
        case .call: return call
        case .cta: return cta
        }
    }
}

/// Sorteio que se repete: a mesma seed, o mesmo vídeo da lista e as mesmas opções dão sempre as mesmas combinações.
enum VideoDraw {
    static let maxSeed = 40

    /// A seed como ela é usada. Campo vazio vale "1".
    static func clean(_ seed: String) -> String {
        var s = seed.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        // conta como o C# (UTF-16), para o corte cair no mesmo lugar
        if s.utf16.count > maxSeed { s = String(decoding: Array(s.utf16.prefix(maxSeed)), as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines) }
        return s.isEmpty ? "1" : s
    }

    /// Uma seed nova, de seis números.
    static func newSeed() -> String { String(Int.random(in: 100_000..<1_000_000)) }

    /// FNV-1a de 64 bits do texto em UTF-8.
    static func hash(_ text: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for b in text.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01B3 }
        return h
    }

    /// Cada vídeo da lista tem o seu sorteio, tirado da mesma seed.
    static func generator(_ seed: String, index: Int) -> SeededRandom { SeededRandom(seed: hash("\(clean(seed)):\(index + 1)")) }

    /// Número inteiro de 0 até `n` − 1.
    static func int(_ n: Int, _ random: inout SeededRandom) -> Int { Int(random.next() % UInt64(max(n, 1))) }

    static func shuffled(_ n: Int, _ random: inout SeededRandom) -> [Int] {
        var list = Array(0..<max(n, 0))
        var i = list.count - 1
        while i > 0 {
            list.swapAt(i, int(i + 1, &random))
            i -= 1
        }
        return list
    }

    /// Sorteia `count` combinações diferentes, na ordem em que são gravadas. `sizes`: quantas opções há de cada coisa
    /// (a última muda mais rápido). Cada opção entra antes de alguma se repetir, então todas aparecem quando cabem.
    /// Faz algumas tentativas e fica com a que mais mistura as opções: se a capa 1 só saísse com a abertura 1, não daria para saber qual das duas fez diferença.
    static func pick(_ sizes: [Int], count: Int, seed: String, index: Int) -> [Int] {
        let total = sizes.reduce(1, *)
        let k = min(max(count, 0), total)
        var random = generator(seed, index: index)
        var best: [Int] = []
        var most = -1, limit = 0
        for i in sizes.indices {
            for j in sizes.indices where j > i && sizes[i] > 1 && sizes[j] > 1 { limit += min(k, sizes[i] * sizes[j]) }
        }
        for _ in 0..<attempts where most < limit {
            let picked = attempt(sizes, total, k, &random)
            let together = mixed(picked, sizes)
            if together > most {
                most = together
                best = picked
            }
        }
        return best
    }

    private static let attempts = 40

    /// Quantos pares diferentes de opções (capa com abertura, abertura com título…) aparecem juntos.
    static func mixed(_ picked: [Int], _ sizes: [Int]) -> Int {
        var steps = [Int](repeating: 1, count: sizes.count)
        for i in sizes.indices.dropLast().reversed() { steps[i] = steps[i + 1] * sizes[i + 1] }
        var count = 0
        for i in sizes.indices {
            for j in sizes.indices where j > i && sizes[i] > 1 && sizes[j] > 1 {
                var seen = [Bool](repeating: false, count: sizes[i] * sizes[j])
                for n in picked {
                    let pair = n / steps[i] % sizes[i] * sizes[j] + n / steps[j] % sizes[j]
                    if !seen[pair] {
                        seen[pair] = true
                        count += 1
                    }
                }
            }
        }
        return count
    }

    private static func attempt(_ sizes: [Int], _ total: Int, _ k: Int, _ random: inout SeededRandom) -> [Int] {
        var columns: [[Int]] = []
        for size in sizes {
            // cada opção entra o mesmo número de vezes (ou uma a mais), em ordem embaralhada
            let order = shuffled(size, &random), places = shuffled(k, &random)
            columns.append(places.map { order[$0 % size] })
        }
        var used = Set<Int>()
        for i in 0..<k {
            var number = 0
            for c in sizes.indices { number = number * sizes[c] + columns[c][i] }
            while used.contains(number) { number = int(total, &random) }
            used.insert(number)
        }
        return used.sorted()
    }

    /// Tira da lista o que está perto demais de um valor anterior: duas opções quase iguais não valem um teste.
    static func apart(_ list: [Double], gap: Double) -> [Double] {
        var kept: [Double] = []
        for v in list where kept.allSatisfy({ abs($0 - v) >= gap - 0.001 }) { kept.append(v) }
        return kept
    }
}

extension VideoOptions {
    /// Capas em uso (só no modo Editar e com a chave ligada).
    var covers: [String] { mode == .edit && coverEnabled ? Array(coverFiles.prefix(Self.maxCovers)) : [] }
    /// Trilhas em uso.
    var musics: [String] { usesMusic ? Array(musicFiles.prefix(Self.maxMusics)) : [] }
    /// Textos em uso num campo (só no modo Editar e com a chave ligada).
    func written(_ slot: VideoTextSlot) -> [String] { mode == .edit && self[slot].enabled ? self[slot].written : [] }
    /// Pontos de início em uso, em segundos do original.
    var openings: [Double] { mode == .edit ? VideoDraw.apart([trimStart] + moreStarts.prefix(Self.maxOpenings - 1), gap: Self.openingGap) : [trimStart] }
    /// Velocidades em uso.
    var paces: [Double] { mode == .edit ? VideoDraw.apart([speed] + moreSpeeds.prefix(Self.maxPaces - 1), gap: Self.paceGap) : [speed] }

    /// Ponto de partida de uma abertura nova: 2 s depois da última, ou o primeiro lugar livre.
    var nextStart: Double {
        let list = [trimStart] + moreStarts
        let after = (list.max() ?? 0) + 2
        if after <= Self.startRange.upperBound { return after }
        return (0...Int(Self.startRange.upperBound)).map { Double($0) }.first { c in list.allSatisfy { abs($0 - c) >= Self.openingGap } } ?? 0
    }

    /// Velocidade de um ritmo novo: a primeira destas que ainda não está em uso.
    var nextSpeed: Double {
        let list = [speed] + moreSpeeds
        return [1, 1.15, 1.3, 1.5, 0.85].first { c in list.allSatisfy { abs($0 - c) >= Self.paceGap - 0.001 } } ?? 2
    }

    private var coverVersions: Int { coverUse == .all ? max(1, covers.count) : 1 }
    /// Quantas opções há de cada coisa, da que muda por último para a que muda primeiro.
    private var sizes: [Int] {
        [coverVersions, openings.count, paces.count, max(1, written(.title).count), max(1, written(.call).count), max(1, written(.cta).count), max(1, musics.count)]
    }

    /// Todas as combinações possíveis de cada vídeo.
    var combinations: Int { sizes.reduce(1, *) }
    /// O sorteio só entra quando há mais combinações do que versões pedidas.
    var drawing: Bool { mode == .edit && draw && combinations > max(drawCount, 1) }
    /// Quantos arquivos saem de cada vídeo.
    var versions: Int { drawing ? max(drawCount, 1) : combinations }

    private static func combination(_ number: Int, _ sizes: [Int]) -> VideoVersion {
        var at = [Int](repeating: 0, count: sizes.count)
        var number = number
        for i in sizes.indices.reversed() {
            at[i] = number % sizes[i]
            number /= sizes[i]
        }
        return VideoVersion(cover: at[0], title: at[3], call: at[4], cta: at[5], music: at[6], opening: at[1], pace: at[2])
    }

    /// As versões do vídeo na posição `index` (a partir de 0), na ordem em que são gravadas: a capa muda por último.
    func versionsFor(_ index: Int) -> [VideoVersion] {
        let sizes = self.sizes
        let numbers = drawing ? VideoDraw.pick(sizes, count: versions, seed: seed, index: index) : Array(0..<sizes.reduce(1, *))
        return numbers.map { Self.combination($0, sizes) }
    }

    /// As versões do primeiro vídeo.
    var versionList: [VideoVersion] { versionsFor(0) }

    /// A versão de número `number` (a partir de 1) do vídeo na posição `index`.
    func version(_ number: Int, index: Int) -> VideoVersion {
        let at = min(max(number - 1, 0), versions - 1)
        return drawing ? versionsFor(index)[at] : Self.combination(at, sizes)
    }

    /// As opções com a abertura e o ritmo desta versão: é com elas que o vídeo é montado.
    func resolved(_ v: VideoVersion) -> VideoOptions {
        let openings = self.openings, paces = self.paces
        var o = self
        o.trimStart = openings[min(v.opening, openings.count - 1)]
        o.speed = paces[min(v.pace, paces.count - 1)]
        o.moreStarts = []
        o.moreSpeeds = []
        return o
    }

    /// Capa do vídeo na posição `index` (a partir de 0).
    func cover(_ v: VideoVersion, index: Int) -> String? {
        let list = covers
        if list.isEmpty { return nil }
        return coverUse == .all ? list[min(v.cover, list.count - 1)] : list[index % list.count]
    }

    func text(_ v: VideoVersion, _ slot: VideoTextSlot) -> String? {
        let list = written(slot)
        return list.isEmpty ? nil : list[min(v[slot], list.count - 1)]
    }

    func music(_ v: VideoVersion) -> String? {
        let list = musics
        return list.isEmpty ? nil : list[min(v.music, list.count - 1)]
    }

    /// "12 versões (2 capas × 3 títulos × 2 trilhas)", "10 versões sorteadas de 48 (…)" ou vazio quando não há o que combinar.
    var versionsText: String {
        var parts: [String] = []
        if coverVersions > 1 { parts.append("\(coverVersions) capas") }
        if openings.count > 1 { parts.append("\(openings.count) aberturas") }
        if paces.count > 1 { parts.append("\(paces.count) ritmos") }
        for (slot, name) in [(VideoTextSlot.title, "títulos"), (.call, "chamadas"), (.cta, "CTAs")] where written(slot).count > 1 {
            parts.append("\(written(slot).count) \(name)")
        }
        if musics.count > 1 { parts.append("\(musics.count) trilhas") }
        if parts.isEmpty { return "" }
        let count = !drawing ? "\(versions) versões" : versions == 1 ? "1 versão sorteada de \(combinations)" : "\(versions) versões sorteadas de \(combinations)"
        return "\(count) (\(parts.joined(separator: " × ")))"
    }

    /// "capa 2 · abertura 1 (3,5 s) · título 1", para a prévia.
    func versionLabel(_ v: VideoVersion) -> String {
        var parts: [String] = []
        let openings = self.openings, paces = self.paces
        if coverVersions > 1 { parts.append("capa \(v.cover + 1)") }
        if openings.count > 1 { parts.append("abertura \(v.opening + 1) (\(VideoPlan.plain(openings[min(v.opening, openings.count - 1)])) s)") }
        if paces.count > 1 { parts.append("ritmo \(v.pace + 1) (\(VideoPlan.plain(paces[min(v.pace, paces.count - 1)]))×)") }
        for (slot, name) in [(VideoTextSlot.title, "título"), (.call, "chamada"), (.cta, "CTA")] where written(slot).count > 1 { parts.append("\(name) \(v[slot] + 1)") }
        if musics.count > 1 { parts.append("trilha \(v.music + 1)") }
        return parts.joined(separator: " · ")
    }
}
