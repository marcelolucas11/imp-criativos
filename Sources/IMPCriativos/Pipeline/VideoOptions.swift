import Foundation

// 1.0.0-beta.32: opções do Editor de vídeo. Os textos e valores são os mesmos de VideoOptions.cs (Windows), conferidos na paridade.

enum VideoMode: String, CaseIterable, Identifiable, Codable {
    case edit, clean
    var id: String { rawValue }

    var label: String { self == .edit ? "Editar" : "Só limpar" }

    var hint: String {
        self == .edit
            ? "Aplica as opções abaixo e grava um vídeo novo em MP4 (H.264 e AAC), o formato que a Meta recomenda."
            : "Tira os metadados e troca o hash sem recodificar: leva um instante e não perde qualidade. Imagem, som e duração ficam iguais."
    }
}

enum VideoFormat: String, CaseIterable, Identifiable, Codable {
    case story, feed, square, wide, original
    var id: String { rawValue }

    var label: String {
        switch self {
        case .story: return "9:16"
        case .feed: return "4:5"
        case .square: return "1:1"
        case .wide: return "16:9"
        case .original: return "Original"
        }
    }

    var hint: String {
        switch self {
        case .story: return "1080×1920, para Stories e Reels."
        case .feed: return "1080×1350, para o Feed."
        case .square: return "1080×1080, para o Feed e o Marketplace."
        case .wide: return "1920×1080, para vídeos na horizontal."
        case .original: return "Mantém a proporção de cada vídeo, com até 1920 px no lado maior."
        }
    }
}

enum VideoFit: String, CaseIterable, Identifiable, Codable {
    case cover, blurFit, solid
    var id: String { rawValue }

    var label: String {
        switch self {
        case .cover: return "Preencher"
        case .blurFit: return "Fundo desfocado"
        case .solid: return "Cor sólida"
        }
    }

    var hint: String {
        switch self {
        case .cover: return "Preenche o quadro todo e corta o que sobrar pelo centro (pode cortar texto nas bordas)."
        case .blurFit: return "Mantém o vídeo inteiro no centro e preenche o resto com uma cópia ampliada e desfocada dele."
        case .solid: return "Mantém o vídeo inteiro no centro sobre uma cor de fundo."
        }
    }
}

enum VideoCoverTime: String, CaseIterable, Identifiable, Codable {
    case frame, half, one, two
    var id: String { rawValue }

    var label: String {
        switch self {
        case .frame: return "1 quadro"
        case .half: return "0,5 s"
        case .one: return "1 s"
        case .two: return "2 s"
        }
    }
}

enum VideoCoverUse: String, CaseIterable, Identifiable, Codable {
    case all, paired
    var id: String { rawValue }

    var label: String { self == .all ? "Todas em cada vídeo" : "Uma por vídeo, na ordem" }

    var hint: String {
        self == .all
            ? "Cada vídeo sai em uma versão por capa, para testar qual abertura funciona melhor."
            : "A primeira capa vai no primeiro vídeo, a segunda no segundo e assim por diante. Se acabarem, recomeça."
    }
}

enum VideoJoin: String, CaseIterable, Identifiable, Codable {
    case cut, fade, black
    var id: String { rawValue }

    var label: String {
        switch self {
        case .cut: return "Corte seco"
        case .fade: return "Dissolver"
        case .black: return "Pelo preto"
        }
    }
}

enum VideoLimit: String, CaseIterable, Identifiable, Codable {
    case none, s15, s30, s60, s90
    var id: String { rawValue }

    var seconds: Double? {
        switch self {
        case .none: return nil
        case .s15: return 15
        case .s30: return 30
        case .s60: return 60
        case .s90: return 90
        }
    }

    var label: String { seconds.map { "\(Int($0)) s" } ?? "Sem limite" }
}

enum VideoLogoPlace: String, CaseIterable, Identifiable, Codable {
    case topLeft, top, topRight, center, bottomLeft, bottom, bottomRight
    var id: String { rawValue }

    var label: String {
        switch self {
        case .topLeft: return "Em cima, à esquerda"
        case .top: return "Em cima, no centro"
        case .topRight: return "Em cima, à direita"
        case .center: return "No centro"
        case .bottomLeft: return "Embaixo, à esquerda"
        case .bottom: return "Embaixo, no centro"
        case .bottomRight: return "Embaixo, à direita"
        }
    }
}

enum VideoSound: String, CaseIterable, Identifiable, Codable {
    case keep, mute, replace, mix
    var id: String { rawValue }

    var label: String {
        switch self {
        case .keep: return "Original"
        case .mute: return "Sem som"
        case .replace: return "Trocar por trilha"
        case .mix: return "Somar trilha"
        }
    }

    var hint: String {
        switch self {
        case .keep: return "Mantém o som de cada vídeo."
        case .mute: return "O arquivo sai sem nenhum som, inclusive no vídeo final."
        case .replace: return "Tira o som do vídeo e põe a trilha no lugar. O vídeo final mantém o som dele."
        case .mix: return "Põe a trilha por baixo do som do vídeo. O vídeo final mantém o som dele."
        }
    }
}

enum VideoQuality: String, CaseIterable, Identifiable, Codable {
    case light, standard, high
    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return "Leve"
        case .standard: return "Padrão"
        case .high: return "Máxima"
        }
    }

    var hint: String {
        switch self {
        case .light: return "Arquivo menor, para mandar pelo WhatsApp ou subir com internet lenta."
        case .standard: return "Boa para anúncios: sem diferença visível e com tamanho moderado."
        case .high: return "Para guardar ou editar de novo depois. O arquivo fica bem maior."
        }
    }
}

enum VideoRate: String, CaseIterable, Identifiable, Codable {
    case keep, fps30
    var id: String { rawValue }
    var label: String { self == .keep ? "Original" : "30" }
}

enum VideoNaming: String, CaseIterable, Identifiable, Codable {
    case sequential, original
    var id: String { rawValue }
    var label: String { self == .sequential ? "Sequencial (video_001)" : "Nome do arquivo original" }
}

enum VideoLabels {
    static let coverHint = "Entra antes do vídeo, como primeiro frame. É o quadro que o Instagram mostra como capa quando nenhuma outra é escolhida."
    static let coverImageHint = "Para enviar como miniatura no Gerenciador de Anúncios."
    static let endHint = "Um vídeo ou uma imagem que entra depois de cada criativo. O som do vídeo final é mantido."
    static let logoHint = "Imagem com fundo transparente (PNG), como o seu logo ou o selo 18+. Aparece no vídeo principal, não na capa nem no final."
    static let logoSafeHint = "Longe dos botões e do texto da Meta: 14% em cima, 35% embaixo e 6% nos lados."
    static let limitHint = "Encurta o fim do vídeo principal quando passa do limite. A capa e o vídeo final ficam inteiros."
    static let levelHint = "Deixa todos com o mesmo volume (−14 LUFS), sem estourar."
    static let cleanOnHint = "Tira data, GPS, aparelho, programa usado, capítulos e comentários. O arquivo sai com um hash (MD5/SHA) novo. Isso não muda o que aparece no vídeo: a Meta continua reconhecendo o conteúdo."
    static let cleanOffHint = "Desligado: a data, o GPS, o aparelho e os comentários do original passam para o vídeo novo."
    static let textHint = "Aparecem no vídeo principal, não na capa nem no final. Com mais de um texto no mesmo campo, sai uma versão do vídeo para cada um. Enter quebra a linha."
    static let textSafeHint = "Os textos ficam entre 14% do alto e 35% do pé da tela, longe do nome da página, da legenda e dos botões."
    static let textTimeHint = "Conta a partir do começo do vídeo principal. Zero em Tempo na tela deixa o texto até o fim."
    static let mirrorHint = "Vira a imagem do vídeo principal. Textos e logos que já estão no vídeo também ficam ao contrário."
    static let zoomHint = "Aproxima o vídeo principal pelo centro e corta as bordas."
    static let musicHint = "Com mais de uma trilha, cada vídeo sai em uma versão por trilha."
    static let finishHint = "Muda Voz e som e Visual de filme de uma vez. Os valores são fixos e iguais em todos os vídeos do lote."
    static let voiceHint = "Para o som gravado no vídeo principal: menos chiado, voz mais clara e trilha mais baixa enquanto alguém fala."
    static let voiceOffHint = "Só funciona com o som do próprio vídeo: escolha Original ou Somar trilha em Som."
    static let duckHint = "Baixar a trilha vale quando o som é Somar trilha."
    static let filmHint = "Cor, vinheta, textura e grão à vista, no vídeo principal. Capa, final, logo e textos ficam limpos. O grão deixa o arquivo maior e o lote mais demorado."
    static let letterHint = "Desenha a textura dentro das letras. No branco aparecem só as sombras; com cor ou degradê o efeito é maior."
    static let presetHint = "Guarda todas as opções desta tela (textos, capas, final, logo, som e saída) para usar de novo, por exemplo um preset por cliente."
    static let reportHint = "O hash novo identifica o arquivo, não o conteúdo: a Meta continua reconhecendo o vídeo. O que conta como criativo diferente é o que muda na tela e no som."
    static let safeAreaHint = "Nas faixas vermelhas ficam o nome da página, a legenda e os botões da Meta. Deixe texto e logo fora delas."
}

/// Opções do lote, guardadas nas preferências (`videoEditor.options`).
struct VideoOptions: Codable, Equatable {
    var mode: VideoMode = .edit
    var format: VideoFormat = .story
    var fit: VideoFit = .blurFit
    var backColor: RGBColor = .black

    var coverEnabled = false
    var coverFiles: [String] = []
    var coverTime: VideoCoverTime = .frame
    var coverUse: VideoCoverUse = .all
    var coverImage = false

    var endEnabled = false
    var endFile: String?
    /// Quanto dura o final quando ele é uma imagem.
    var endSeconds = 3
    var join: VideoJoin = .cut

    var trimStart = 0.0
    var trimEnd = 0.0
    var speed = 1.0
    var limit: VideoLimit = .none

    var brightness = 0.0
    var contrast = 0.0
    var saturation = 0.0
    /// Tons médios.
    var gamma = 0.0
    var sharpen = false
    /// 100 = sem zoom.
    var zoom = 100.0
    var mirror = false

    // 1.0.0-beta.33: textos na tela
    var title = VideoTextLayer.standard(.title)
    var call = VideoTextLayer.standard(.call)
    var cta = VideoTextLayer.standard(.cta)
    var textSafe = true

    var logoEnabled = false
    var logoFile: String?
    var logoPlace: VideoLogoPlace = .topRight
    var logoSize = 20.0
    var logoOpacity = 100.0
    var logoSafe = true

    var sound: VideoSound = .keep
    var musicFiles: [String] = []
    var musicVolume = 40.0
    var levelSound = false

    // 1.0.0-beta.34: acabamento
    var voice = VideoVoice()
    var film = VideoFilm()

    var cleanMetadata = true
    var quality: VideoQuality = .standard
    var rate: VideoRate = .keep
    var naming: VideoNaming = .sequential
    var prefix = "video"

    static let trimRange: ClosedRange<Double> = 0...10
    static let speedRange: ClosedRange<Double> = 0.5...2
    static let adjustRange: ClosedRange<Double> = -30...30
    static let zoomRange: ClosedRange<Double> = 100...150
    static let amountRange: ClosedRange<Double> = 0...100
    static let logoSizeRange: ClosedRange<Double> = 5...60
    static let logoOpacityRange: ClosedRange<Double> = 10...100
    static let musicRange: ClosedRange<Double> = 5...100
    /// Arquivos aceitos como trilha (de um vídeo, só o som).
    static let musicExtensions: Set<String> = ["mp3", "m4a", "wav", "aac", "flac", "ogg", "mp4", "mov"]
    static let endSecondsRange: ClosedRange<Int> = 1...10
    static let maxCovers = 10
    static let maxMusics = 5
    /// Versões de cada vídeo (capas × textos × trilhas).
    static let maxVersions = 50

    init() {}

    subscript(slot: VideoTextSlot) -> VideoTextLayer {
        get {
            switch slot {
            case .title: return title
            case .call: return call
            case .cta: return cta
            }
        }
        set {
            switch slot {
            case .title: title = newValue
            case .call: call = newValue
            case .cta: cta = newValue
            }
        }
    }

    /// Voz e som e Visual de filme juntos: o nível que os dois têm em comum, ou Personalizado.
    var finish: VideoLevel {
        get { voice.level == film.level ? voice.level : .custom }
        set {
            voice.level = newValue
            film.level = newValue
        }
    }

    /// O tratamento da voz precisa do som do próprio vídeo.
    var usesVoice: Bool { mode == .edit && (sound == .keep || sound == .mix) && voice.level != .off }

    /// Capas em uso (só no modo Editar e com a chave ligada).
    var covers: [String] { mode == .edit && coverEnabled ? Array(coverFiles.prefix(Self.maxCovers)) : [] }
    /// Trilhas em uso.
    var musics: [String] { usesMusic ? Array(musicFiles.prefix(Self.maxMusics)) : [] }
    /// Textos em uso num campo (só no modo Editar e com a chave ligada).
    func written(_ slot: VideoTextSlot) -> [String] { mode == .edit && self[slot].enabled ? self[slot].written : [] }
    private var coverVersions: Int { coverUse == .all ? max(1, covers.count) : 1 }
    /// Quantos arquivos saem de cada vídeo.
    var versions: Int {
        VideoTextSlot.allCases.reduce(coverVersions * max(1, musics.count)) { $0 * max(1, written($1).count) }
    }

    /// Todas as combinações, na ordem em que são gravadas: a capa muda por último.
    var versionList: [VideoVersion] {
        var list: [VideoVersion] = []
        for cover in 0..<coverVersions {
            for title in 0..<max(1, written(.title).count) {
                for call in 0..<max(1, written(.call).count) {
                    for cta in 0..<max(1, written(.cta).count) {
                        for music in 0..<max(1, musics.count) {
                            list.append(VideoVersion(cover: cover, title: title, call: call, cta: cta, music: music))
                        }
                    }
                }
            }
        }
        return list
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

    /// "12 versões (2 capas × 3 títulos × 2 trilhas)", ou vazio quando sai uma só.
    var versionsText: String {
        var parts: [String] = []
        if coverVersions > 1 { parts.append("\(coverVersions) capas") }
        for (slot, name) in [(VideoTextSlot.title, "títulos"), (.call, "chamadas"), (.cta, "CTAs")] where written(slot).count > 1 {
            parts.append("\(written(slot).count) \(name)")
        }
        if musics.count > 1 { parts.append("\(musics.count) trilhas") }
        return parts.isEmpty ? "" : "\(versions) versões (\(parts.joined(separator: " × ")))"
    }

    /// "capa 2 · título 1", para a prévia.
    func versionLabel(_ v: VideoVersion) -> String {
        var parts: [String] = []
        if coverVersions > 1 { parts.append("capa \(v.cover + 1)") }
        for (slot, name) in [(VideoTextSlot.title, "título"), (.call, "chamada"), (.cta, "CTA")] where written(slot).count > 1 { parts.append("\(name) \(v[slot] + 1)") }
        if musics.count > 1 { parts.append("trilha \(v.music + 1)") }
        return parts.joined(separator: " · ")
    }

    var usesEnd: Bool { mode == .edit && endEnabled }
    var usesLogo: Bool { mode == .edit && logoEnabled }
    var usesMusic: Bool { mode == .edit && (sound == .replace || sound == .mix) }

    /// O que ainda falta escolher para o lote poder rodar.
    var missing: String? {
        if mode == .clean { return nil }
        if coverEnabled, coverFiles.isEmpty { return "Falta escolher a imagem da capa." }
        if endEnabled, endFile == nil { return "Falta escolher o vídeo do final." }
        if logoEnabled, logoFile == nil { return "Falta escolher a imagem do logo ou selo." }
        if usesMusic, musicFiles.isEmpty { return "Falta escolher a trilha." }
        for slot in VideoTextSlot.allCases where self[slot].enabled && written(slot).isEmpty { return "Falta escrever o texto em \(slot.label)." }
        if versions > Self.maxVersions { return "São \(versions) versões por vídeo e o limite é \(Self.maxVersions). Tire algumas capas, textos ou trilhas." }
        return nil
    }

    private enum OldKeys: String, CodingKey { case musicFile }

    // Leitura tolerante: campo novo ou desconhecido não apaga o que já estava salvo.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        mode = v(.mode, mode)
        format = v(.format, format)
        fit = v(.fit, fit)
        backColor = v(.backColor, backColor)
        coverEnabled = v(.coverEnabled, coverEnabled)
        coverFiles = v(.coverFiles, coverFiles)
        coverTime = v(.coverTime, coverTime)
        coverUse = v(.coverUse, coverUse)
        coverImage = v(.coverImage, coverImage)
        endEnabled = v(.endEnabled, endEnabled)
        endFile = try? c.decodeIfPresent(String.self, forKey: .endFile)
        endSeconds = v(.endSeconds, endSeconds)
        join = v(.join, join)
        trimStart = v(.trimStart, trimStart)
        trimEnd = v(.trimEnd, trimEnd)
        speed = v(.speed, speed)
        limit = v(.limit, limit)
        brightness = v(.brightness, brightness)
        contrast = v(.contrast, contrast)
        saturation = v(.saturation, saturation)
        gamma = v(.gamma, gamma)
        sharpen = v(.sharpen, sharpen)
        zoom = v(.zoom, zoom)
        mirror = v(.mirror, mirror)
        title = v(.title, title)
        call = v(.call, call)
        cta = v(.cta, cta)
        textSafe = v(.textSafe, textSafe)
        logoEnabled = v(.logoEnabled, logoEnabled)
        logoFile = try? c.decodeIfPresent(String.self, forKey: .logoFile)
        logoPlace = v(.logoPlace, logoPlace)
        logoSize = v(.logoSize, logoSize)
        logoOpacity = v(.logoOpacity, logoOpacity)
        logoSafe = v(.logoSafe, logoSafe)
        sound = v(.sound, sound)
        musicFiles = v(.musicFiles, musicFiles)
        // até a beta.32 era uma trilha só
        if musicFiles.isEmpty, let old = try? decoder.container(keyedBy: OldKeys.self).decodeIfPresent(String.self, forKey: .musicFile) { musicFiles = [old] }
        musicVolume = v(.musicVolume, musicVolume)
        levelSound = v(.levelSound, levelSound)
        voice = v(.voice, voice)
        film = v(.film, film)
        cleanMetadata = v(.cleanMetadata, cleanMetadata)
        quality = v(.quality, quality)
        rate = v(.rate, rate)
        naming = v(.naming, naming)
        prefix = v(.prefix, prefix)
    }
}

/// Uma combinação de capa, textos e trilha (posições a partir de 0).
struct VideoVersion: Equatable, Sendable {
    var cover = 0
    var title = 0
    var call = 0
    var cta = 0
    var music = 0

    subscript(slot: VideoTextSlot) -> Int {
        switch slot {
        case .title: return title
        case .call: return call
        case .cta: return cta
        }
    }
}

/// O que o ffprobe diz de um arquivo de vídeo ou de som.
struct VideoInfo: Equatable {
    /// Tamanho na tela, já com a rotação e a proporção dos pixels.
    var width = 0
    var height = 0
    var fps = 0.0
    var duration = 0.0
    var videoIndex = 0
    var videoCodec = ""
    var audioIndex: Int?
    var audioCodec: String?
    var transfer = ""
    var matrix = ""
    var bytes: Int64 = 0

    var hasVideo: Bool { width > 0 && height > 0 }
    var hasAudio: Bool { audioIndex != nil }
    /// HDR (HLG do iPhone ou PQ): as cores precisam ser convertidas para SDR.
    var isHDR: Bool { transfer == "arib-std-b67" || transfer == "smpte2084" }

    /// Lê a resposta do `ffprobe -of json -show_format -show_streams`. Nil se não for vídeo nem som.
    static func parse(_ json: Data) -> VideoInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let streams = root["streams"] as? [[String: Any]] else { return nil }
        func s(_ d: [String: Any], _ k: String) -> String {
            if let v = d[k] as? String { return v }
            if let v = d[k] as? NSNumber { return v.stringValue }
            return ""
        }
        func n(_ t: String) -> Double { Double(t) ?? 0 }
        func ratio(_ t: String, _ sep: Character) -> Double {
            let p = t.split(separator: sep, omittingEmptySubsequences: false).map { n(String($0)) }
            return p.count == 2 && p[1] != 0 ? p[0] / p[1] : 0
        }
        let format = root["format"] as? [String: Any] ?? [:]
        let total = n(s(format, "duration"))
        var info = VideoInfo()
        info.videoIndex = -1
        info.duration = total
        info.bytes = Int64(n(s(format, "size")))
        for d in streams {
            let type = s(d, "codec_type")
            let index = Int(n(s(d, "index")))
            if type == "audio", info.audioIndex == nil {
                info.audioIndex = index
                info.audioCodec = s(d, "codec_name")
            } else if type == "video", info.videoIndex < 0 {
                // capa embutida em arquivo de música não é vídeo
                if let disp = d["disposition"] as? [String: Any], s(disp, "attached_pic") == "1" { continue }
                var w = n(s(d, "width")), h = n(s(d, "height"))
                let sar = ratio(s(d, "sample_aspect_ratio"), ":")
                if sar > 0 { w = (w * sar).rounded() }
                var rotation = 0.0
                for side in d["side_data_list"] as? [[String: Any]] ?? [] where side["rotation"] != nil { rotation = n(s(side, "rotation")) }
                if Int(abs(rotation)) % 180 == 90 { swap(&w, &h) }
                var fps = ratio(s(d, "avg_frame_rate"), "/")
                if fps <= 0 { fps = ratio(s(d, "r_frame_rate"), "/") }
                let own = n(s(d, "duration"))
                info.videoIndex = index
                info.width = Int(w)
                info.height = Int(h)
                info.fps = fps
                info.duration = own > 0 ? own : total
                info.videoCodec = s(d, "codec_name")
                info.transfer = s(d, "color_transfer")
                info.matrix = s(d, "color_space")
            }
        }
        return info.hasVideo || info.hasAudio ? info : nil
    }
}
