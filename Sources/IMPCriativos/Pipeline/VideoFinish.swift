import Foundation

// 1.0.0-beta.34: acabamento do Editor de vídeo (Voz e som, Visual de filme e textura das letras), com botões de intensidade.
// Os valores são fixos: iguais em todos os vídeos do lote, nada é sorteado. Os mesmos de VideoFinish.cs (Windows), conferidos na paridade.

enum VideoLevel: String, CaseIterable, Identifiable, Codable {
    case off, light, moderate, intense, custom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Desligado"
        case .light: return "Leve"
        case .moderate: return "Moderado"
        case .intense: return "Intenso"
        case .custom: return "Personalizado"
        }
    }

    /// Força do nível, de 0 a 100. No Personalizado vale o controle da pessoa.
    func amount(_ own: Double) -> Double {
        switch self {
        case .off: return 0
        case .light: return 25
        case .moderate: return 50
        case .intense: return 80
        case .custom: return min(max(own, 0), 100)
        }
    }
}

/// Tratamento da voz do vídeo principal.
struct VideoVoice: Codable, Equatable {
    var level: VideoLevel = .off
    /// Controles do Personalizado, de 0 (desligado) a 100.
    var denoise = 50.0
    var clarity = 50.0
    var duck = 50.0

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        level = v(.level, level)
        denoise = v(.denoise, denoise)
        clarity = v(.clarity, clarity)
        duck = v(.duck, duck)
    }

    /// Filtros da voz, na ordem: chiado, graves e presença, volume mais parelho. Vazio se não houver nada para fazer.
    var filters: String {
        let n = VideoPlan.n
        var parts: [String] = []
        let d = level.amount(denoise) / 100, c = level.amount(clarity) / 100
        if d > 0 {
            // o afftdn atrasa o som em 1200 amostras (25 ms a 48 kHz): o corte devolve a sincronia com a imagem
            parts.append("afftdn=nr=\(n(6 + 24 * d)):nf=\(n(-45 + 15 * d)),apad=pad_len=1200,atrim=start_sample=1200,asetpts=PTS-STARTPTS")
        }
        if c > 0 {
            parts.append("highpass=f=80,equalizer=f=250:t=q:w=1:g=\(n(-1 - 4 * c)),equalizer=f=3200:t=q:w=1:g=\(n(1 + 6 * c)),"
                + "acompressor=threshold=0.125:ratio=\(n(1.5 + 2.5 * c)):attack=10:release=180:makeup=\(n(1 + 0.8 * c)),alimiter=limit=0.950:level=disabled")
        }
        return parts.joined(separator: ",")
    }

    /// Abaixa a trilha enquanto alguém fala. Vazio se desligado.
    var ducking: String {
        let v = level.amount(duck) / 100
        return v > 0 ? "sidechaincompress=threshold=\(VideoPlan.n(0.05 - 0.04 * v)):ratio=\(VideoPlan.n(3 + 9 * v)):attack=30:release=500" : ""
    }
}

enum VideoTint: String, CaseIterable, Identifiable, Codable {
    case none, warm, cold, faded, mono
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Não mudar"
        case .warm: return "Quente"
        case .cold: return "Frio"
        case .faded: return "Desbotado"
        case .mono: return "Preto e branco"
        }
    }
}

enum VideoFilmTexture: String, CaseIterable, Identifiable, Codable {
    case none, dust, paper
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Nenhuma"
        case .dust: return "Poeira e riscos"
        case .paper: return "Papel"
        }
    }

    /// Arquivo em Resources/Textures (feito por scripts/texturas.py).
    var file: String { self == .dust ? "filme-poeira" : self == .paper ? "filme-papel" : "" }
}

/// Visual de filme do vídeo principal: cor, vinheta, textura e grão, todos à vista.
struct VideoFilm: Codable, Equatable {
    var level: VideoLevel = .off
    var tint: VideoTint = .warm
    var texture: VideoFilmTexture = .dust
    /// Controles do Personalizado, de 0 (desligado) a 100.
    var tintAmount = 50.0
    var vignette = 50.0
    var textureAmount = 50.0
    var grain = 50.0

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        level = v(.level, level)
        tint = v(.tint, tint)
        texture = v(.texture, texture)
        tintAmount = v(.tintAmount, tintAmount)
        vignette = v(.vignette, vignette)
        textureAmount = v(.textureAmount, textureAmount)
        grain = v(.grain, grain)
    }

    /// Textura em uso, ou nil.
    var usedTexture: VideoFilmTexture? { texture != .none && level.amount(textureAmount) > 0 ? texture : nil }

    /// Cor e vinheta, antes da textura.
    var before: String {
        let n = VideoPlan.n
        var parts: [String] = []
        let v = level.amount(tintAmount) / 100, d = level.amount(vignette) / 100
        if v > 0 {
            switch tint {
            case .none: break
            case .warm: parts.append("lutyuv=u='clip(val-\(n(4 + 16 * v)),16,240)':v='clip(val+\(n(3 + 11 * v)),16,240)'")
            case .cold: parts.append("lutyuv=u='clip(val+\(n(4 + 14 * v)),16,240)':v='clip(val-\(n(3 + 11 * v)),16,240)'")
            case .faded: parts.append("eq=brightness=\(n(0.02 + 0.05 * v)):contrast=\(n(0.95 - 0.2 * v)):saturation=\(n(0.9 - 0.4 * v))")
            case .mono: parts.append("eq=brightness=0.000:contrast=\(n(1 + 0.25 * v)):saturation=0.000")
            }
        }
        if d > 0 { parts.append("vignette=angle=\(n(0.25 + 0.6 * d))") }
        return parts.joined(separator: ",")
    }

    /// Grão, por cima de tudo. A semente do FFmpeg é fixa; com mais de um núcleo a ordem do trabalho mudaria o desenho, por isso `threads=1`.
    var after: String {
        let g = level.amount(grain) / 100
        return g > 0 ? "noise=c0s=\(VideoPlan.round(14 + 36 * g)):c0f=t:threads=1" : ""
    }
}

enum VideoTextTexture: String, CaseIterable, Identifiable, Codable {
    case metal, paper, glitter
    var id: String { rawValue }

    var label: String {
        switch self {
        case .metal: return "Metal"
        case .paper: return "Papel"
        case .glitter: return "Brilho"
        }
    }

    var file: String {
        switch self {
        case .metal: return "letra-metal"
        case .paper: return "letra-papel"
        case .glitter: return "letra-brilho"
        }
    }
}

/// Imagens de Resources/Textures: no app, em Contents/Resources; em desenvolvimento e nos testes, na pasta do projeto.
enum VideoTextures {
    static func url(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png") { return url }
        #if DEBUG
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Textures/\(name).png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        #endif
        return nil
    }
}
