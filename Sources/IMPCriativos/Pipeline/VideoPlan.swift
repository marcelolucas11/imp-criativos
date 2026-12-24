import Foundation

/// Erro que aparece na miniatura do vídeo, já em português.
struct VideoFailure: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Arquivos de um trabalho. Capa, logo e final em imagem já chegam como PNG (com a rotação aplicada).
struct VideoSources {
    struct Size: Equatable { var w = 0, h = 0 }

    var main = ""
    var info = VideoInfo()
    var cover: String?
    var coverSize = Size()
    var end: String?
    /// Nil quando o final é uma imagem.
    var endInfo: VideoInfo?
    var endSize = Size()
    var logo: String?
    /// Textos desta versão, já desenhados.
    var texts: [VideoTextPicture] = []
    /// Imagem da textura do Visual de filme.
    var film: String?
    var music: String?
}

enum VideoMoment: String, CaseIterable, Identifiable {
    case cover, main, end
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cover: return "Capa"
        case .main: return "Vídeo"
        case .end: return "Final"
        }
    }
}

/// 1.0.0-beta.32: transforma as opções do Editor de vídeo nos argumentos do FFmpeg. Não lê disco nem abre programa:
/// a mesma entrada dá a mesma lista de argumentos no Windows (`VideoPlan.cs`) e aqui, conferida na paridade.
///
/// Cada trecho (capa, principal, final) passa para o mesmo tamanho, quadros por segundo, cor (BT.709) e som (48 kHz estéreo),
/// com a duração contada em quadros, e só depois é emendado. Assim a emenda não perde sincronia.
enum VideoPlan {
    typealias Size = VideoSources.Size

    // MARK: - Números

    private static let posix = Locale(identifier: "en_US_POSIX")
    static func n(_ v: Double) -> String { String(format: "%.3f", locale: posix, v) }
    /// Número curto para textos: 1,15 · 0,5 · 2.
    static func plain(_ v: Double) -> String {
        var s = n(v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s.replacingOccurrences(of: ".", with: ",")
    }
    static func t(_ v: Double) -> String { String(format: "%.6f", locale: posix, v) }
    static func round(_ v: Double) -> Int { Int(v.rounded()) }
    private static func even(_ v: Double) -> Int { max(2, round(v / 2) * 2) }
    private static func evenUp(_ v: Double) -> Int { max(2, Int((v / 2 - 0.001).rounded(.up)) * 2) }

    private static let rates: [(text: String, value: Double)] = [
        ("24000/1001", 24000.0 / 1001), ("24", 24), ("25", 25), ("30000/1001", 30000.0 / 1001), ("30", 30),
        ("50", 50), ("60000/1001", 60000.0 / 1001), ("60", 60),
    ]

    /// Quadros por segundo da saída: o padrão mais próximo do original (até 60), ou um número inteiro.
    static func rate(_ info: VideoInfo, _ rate: VideoRate) -> (text: String, value: Double) {
        if rate == .fps30 || info.fps <= 0 { return ("30", 30) }
        var best = rates[0]
        for r in rates where abs(r.value - info.fps) < abs(best.value - info.fps) { best = r }
        if abs(best.value - info.fps) < 0.6 || info.fps > 60 { return best }
        let v = max(10, round(info.fps))
        return ("\(v)", Double(v))
    }

    /// Tamanho da saída.
    static func size(_ o: VideoOptions, _ info: VideoInfo) -> Size {
        switch o.format {
        case .story: return Size(w: 1080, h: 1920)
        case .feed: return Size(w: 1080, h: 1350)
        case .square: return Size(w: 1080, h: 1080)
        case .wide: return Size(w: 1920, h: 1080)
        case .original:
            let s = min(1, 1920.0 / Double(max(max(info.width, info.height), 1)))
            return Size(w: even(Double(info.width) * s), h: even(Double(info.height) * s))
        }
    }

    /// A saída é em pé, com os botões da Meta por cima?
    static func hasSafeArea(_ size: Size) -> Bool { size.w * 100 <= size.h * 60 }

    private static let decodable: Set<String> = ["h264", "hevc", "vp8", "vp9", "mpeg4", "msmpeg4v3", "mpeg2video", "mjpeg", "prores"]

    /// Por que este arquivo não dá para usar, ou nil.
    static func problem(_ info: VideoInfo, _ mode: VideoMode) -> String? {
        if !info.hasVideo { return "Este arquivo não tem imagem de vídeo." }
        if mode == .edit, !decodable.contains(info.videoCodec) {
            return "O vídeo usa o codec \(info.videoCodec.uppercased()), que o editor ainda não abre. Converta para H.264 ou use Só limpar."
        }
        return nil
    }

    // MARK: - Linha do tempo

    struct Timeline: Equatable {
        var w = 0
        var h = 0
        var rate = "30"
        var fps = 30.0
        var coverFrames = 0
        var mainFrames = 0
        var endFrames = 0
        /// Quadros em que o principal e o final aparecem juntos (Dissolver).
        var overlap = 0
        var join: VideoJoin = .cut
        /// O limite de duração encurtou o vídeo principal.
        var shortened = false

        var bodyFrames: Int { coverFrames + mainFrames }
        var totalFrames: Int { bodyFrames + endFrames - overlap }
        /// Base de tempo da saída (1 quadro). Depois de emendar, os quadros são renumerados com ela (um `fps` ali comeria o último).
        var timeBase: String {
            let p = rate.split(separator: "/")
            return p.count == 2 ? "\(p[1])/\(p[0])" : "1/\(rate)"
        }
        func seconds(_ frames: Int) -> Double { Double(frames) / fps }
        var duration: Double { Double(totalFrames) / fps }
    }

    static func plan(_ o: VideoOptions, _ s: VideoSources) throws -> Timeline {
        guard s.info.hasVideo else { throw VideoFailure("Este arquivo não tem imagem de vídeo.") }
        let out = size(o, s.info)
        let (rateText, fps) = rate(s.info, o.rate)
        let available = s.info.duration - o.trimStart - o.trimEnd
        if available < 0.2 { throw VideoFailure("O corte é maior que o vídeo, que tem \(clock(s.info.duration)).") }
        var main = max(1, round(available / o.speed * fps))
        var cover = 0
        if s.cover != nil {
            switch o.coverTime {
            case .frame: cover = 1
            case .half: cover = round(fps * 0.5)
            case .one: cover = round(fps)
            case .two: cover = round(fps * 2)
            }
        }
        var end = 0
        if s.end != nil { end = max(1, round((s.endInfo?.duration ?? Double(o.endSeconds)) * fps)) }
        // passagens precisam de pelo menos 1 segundo de cada lado
        let join: VideoJoin = end >= round(fps) && main >= round(fps) ? o.join : .cut
        let overlap = end > 0 && join == .fade ? round(fps * 0.5) : 0
        var shortened = false
        if let limit = o.limit.seconds {
            let room = Int((limit * fps + 0.001).rounded(.down)) - cover - end + overlap
            if room < round(fps) { throw VideoFailure("A capa e o vídeo final já ocupam o limite de \(o.limit.label).") }
            if main > room {
                main = room
                shortened = true
            }
        }
        return Timeline(w: out.w, h: out.h, rate: rateText, fps: fps, coverFrames: cover, mainFrames: main, endFrames: end,
                        overlap: overlap, join: end > 0 ? join : .cut, shortened: shortened)
    }

    // MARK: - Filtros

    private static let soundShape = "aresample=48000:async=1:first_pts=0,aformat=sample_fmts=fltp:channel_layouts=stereo"

    /// Conversão de cor da entrada para BT.709 SDR. Vídeo sem marcação: HD é BT.709, menor que isso é BT.601.
    private static func color(_ info: VideoInfo?) -> String {
        var c = ""
        if let info, ["", "unknown", "unspecified", "reserved"].contains(info.matrix) {
            c += max(info.width, info.height) >= 1280 ? ":in_color_matrix=bt709" : ":in_color_matrix=smpte170m"
        }
        c += ":out_color_matrix=bt709:out_range=tv"
        if let info, info.isHDR { c += ":out_primaries=bt709:out_transfer=bt709:intent=perceptual" }
        return c
    }

    private static func hex(_ c: RGBColor) -> String {
        func b(_ v: Double) -> Int { min(max(round(v * 255), 0), 255) }
        return String(format: "0x%02X%02X%02X", b(c.r), b(c.g), b(c.b))
    }

    /// Encaixa uma entrada (vídeo ou imagem) no quadro, do jeito escolhido em Enquadramento.
    /// `before`: filtros aplicados antes (zoom e espelho do vídeo principal), que não mudam a proporção.
    private static func fit(_ input: String, _ output: String, _ source: Size, _ info: VideoInfo?, _ o: VideoOptions, _ w: Int, _ h: Int,
                            before: String = "") -> String {
        let sw = Double(max(source.w, 1)), sh = Double(max(source.h, 1))
        let dw = Double(w), dh = Double(h)
        let c = color(info)
        let done = ",setsar=1,format=yuv420p[\(output)]"
        // mesma proporção (até 1% de diferença): só redimensiona
        if abs(sw / sh / (dw / dh) - 1) < 0.01 {
            return "[\(input)]\(before)scale=\(w):\(h):flags=lanczos\(c)\(done)"
        }
        if o.fit == .cover {
            let k = max(dw / sw, dh / sh)
            return "[\(input)]\(before)scale=\(evenUp(sw * k)):\(evenUp(sh * k)):flags=lanczos\(c),crop=\(w):\(h)\(done)"
        }
        let m = min(dw / sw, dh / sh)
        let fw = min(w, even(sw * m)), fh = min(h, even(sh * m))
        if o.fit == .solid {
            return "[\(input)]\(before)scale=\(fw):\(fh):flags=lanczos\(c),format=yuv420p,pad=\(w):\(h):(ow-iw)/2:(oh-ih)/2:color=\(hex(o.backColor))\(done)"
        }
        // o fundo é feito num quarto do tamanho: fica igual e é bem mais rápido
        let bw = even(dw / 4), bh = even(dh / 4)
        let z = max(Double(bw) / Double(fw), Double(bh) / Double(fh))
        let front = "[\(input)]\(before)scale=\(fw):\(fh):flags=lanczos\(c),format=yuv420p,split=2[\(output)f][\(output)b];"
        let back = "[\(output)b]scale=\(evenUp(Double(fw) * z)):\(evenUp(Double(fh) * z)),crop=\(bw):\(bh),gblur=sigma=\(n(Double(bw) * 0.04)),"
            + "scale=\(w):\(h):flags=bicubic,eq=brightness=-0.060[\(output)g];"
        return front + back + "[\(output)g][\(output)f]overlay=(W-w)/2:(H-h)/2\(done)"
    }

    /// Zoom pelo centro e espelho do vídeo principal.
    private static func turn(_ o: VideoOptions) -> String {
        let z = n(o.zoom / 100)
        return (o.zoom > 100 ? "crop=iw/\(z):ih/\(z)," : "") + (o.mirror ? "hflip," : "")
    }

    /// Brilho, contraste, saturação, tons médios e nitidez (valores fixos, iguais em todos os vídeos).
    private static func adjust(_ o: VideoOptions) -> String {
        var parts: [String] = []
        if o.brightness != 0 || o.contrast != 0 || o.saturation != 0 || o.gamma != 0 {
            parts.append("eq=brightness=\(n(o.brightness / 200)):contrast=\(n(1 + o.contrast / 100)):saturation=\(n(1 + o.saturation / 100))"
                + (o.gamma != 0 ? ":gamma=\(n(1 + o.gamma / 100))" : ""))
        }
        if o.sharpen { parts.append("unsharp=5:5:0.600:5:5:0.000") }
        return parts.joined(separator: ",")
    }

    private static func logo(_ video: String, _ input: String, _ output: String, _ o: VideoOptions, _ w: Int, _ h: Int) -> String {
        let safe = o.logoSafe && hasSafeArea(Size(w: w, h: h))
        let side = round(Double(w) * (safe ? 0.06 : 0.04))
        let top = safe ? round(Double(h) * 0.14) : side
        let bottom = safe ? round(Double(h) * 0.35) : side
        let lw = even(Double(w) * o.logoSize / 100)
        let x: String
        switch o.logoPlace {
        case .topLeft, .bottomLeft: x = "\(side)"
        case .topRight, .bottomRight: x = "W-w-\(side)"
        case .top, .center, .bottom: x = "(W-w)/2"
        }
        let y: String
        switch o.logoPlace {
        case .topLeft, .top, .topRight: y = "\(top)"
        case .center: y = "(H-h)/2"
        case .bottomLeft, .bottom, .bottomRight: y = "H-h-\(bottom)"
        }
        let shape = "[\(input)]format=rgba,colorchannelmixer=aa=\(n(o.logoOpacity / 100)),scale=\(lw):\(even(Double(h) * 0.4)):force_original_aspect_ratio=decrease"
            + ":flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuva420p[\(output)l];"
        return shape + "[\(video)][\(output)l]overlay=\(x):\(y)[\(output)]"
    }

    /// Quando um texto fica na tela, em segundos do trecho principal. Nil se ele só entraria depois do fim.
    static func span(_ l: VideoTextLayer, _ duration: Double) -> (from: Double, to: Double)? {
        if l.start >= duration { return nil }
        return (l.start, l.seconds > 0 ? min(l.start + l.seconds, duration) : duration)
    }

    /// Um texto por cima do vídeo. `clock` é nil no quadro solto da prévia, que já sabe que o texto está na tela.
    private static func text(_ video: String, _ input: Int, _ output: String, _ p: VideoTextPicture, _ o: VideoOptions, _ w: Int, _ h: Int, _ full: Size,
                             clock: Timeline?) -> String {
        let k = Double(w) / Double(max(full.w, 1))
        let room = VideoText.area(Size(w: w, h: h), safe: o.textSafe)
        var shape = "[\(input):v]format=rgba,scale=\(even(Double(p.size.w) * k)):\(even(Double(p.size.h) * k)):flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuva420p"
        var enable = "", x = "(W-w)/2", y = "\(n(room.top))+(\(n(room.height))-h)*\(n(p.layer.position / 100))"
        if let clock, let s = span(p.layer, clock.seconds(clock.mainFrames)) {
            let ends = p.layer.seconds > 0 && s.to < clock.seconds(clock.mainFrames)
            // o salto surge no meio da tela: uma passagem curta tira o aparecimento seco
            let soft = p.layer.fade ? 0.3 : p.layer.entry == .bounce ? 0.15 : 0
            if soft > 0 {
                shape += ",loop=loop=-1:size=1:start=0,fps=\(clock.rate),trim=end_frame=\(clock.mainFrames),fade=t=in:st=\(t(s.from)):d=\(n(soft)):alpha=1"
                if ends, p.layer.fade { shape += ",fade=t=out:st=\(t(max(s.from, s.to - 0.3))):d=0.300:alpha=1" }
            }
            if s.from > 0 || ends { enable = ":enable='gte(t,\(t(s.from)))" + (ends ? "*lt(t,\(t(s.to)))'" : "'") }
            let u = "(t-\(t(s.from)))"
            // meio segundo, freando até parar no lugar
            if p.layer.entry == .slide { x = "'(W-w)/2-(W+w)/2*pow(1-clip(\(u)/0.500,0,1),3)'" }
            // cai de 12% da altura e quica duas vezes, cada vez menos, até 0,833 s
            if p.layer.entry == .bounce { y = "'\(y)-\(n(Double(h) * 0.12))*between(\(u),0,0.833)*exp(-4*\(u))*abs(cos(9.425*\(u)))'" }
        }
        return shape + "[\(output)t];[\(video)][\(output)t]overlay=\(x):\(y)\(enable)[\(output)]"
    }

    /// Visual de filme: cor e vinheta, textura e grão. A poeira muda de lugar 12 vezes por segundo, num passeio fixo.
    private static func film(_ video: String, _ input: Int, _ output: String, _ f: VideoFilm, _ textured: Bool, _ w: Int, _ h: Int) -> (graph: String, last: String) {
        var g = "", last = video
        func step(_ filters: String, _ name: String) {
            if filters.isEmpty { return }
            g += ";[\(last)]\(filters)[\(output)\(name)]"
            last = output + name
        }
        step(f.before, "f")
        if textured, let kind = f.usedTexture {
            let v = f.level.amount(f.textureAmount) / 100
            var shape = "[\(input):v]format=rgba,colorchannelmixer=aa=\(n(kind == .dust ? 0.4 + 0.6 * v : 0.1 + 0.3 * v)),", place = "0:0"
            if kind == .dust {
                // a imagem (1440×2160) é maior que a tela, para sobrar espaço para o passeio
                let k = max(Double(w) * 1.3 / 1440, Double(h) * 1.1 / 2160)
                let tw = evenUp(1440 * k), th = evenUp(2160 * k)
                shape += "scale=\(tw):\(th):flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuva420p"
                place = "x='-mod(floor(t*12)*137,\(tw - w))':y='-mod(floor(t*12)*331,\(th - h))'"
            } else {
                shape += "scale=\(w):\(h):force_original_aspect_ratio=increase:flags=lanczos:out_color_matrix=bt709:out_range=tv,crop=\(w):\(h),format=yuva420p"
            }
            g += ";\(shape)[\(output)m];[\(last)][\(output)m]overlay=\(place)[\(output)n]"
            last = output + "n"
        }
        step(f.after, "o")
        return (g, last)
    }

    /// Trecho principal enquadrado, com ajustes, visual de filme, logo e textos: `input` → [`output`].
    private static func mainPicture(_ input: String, _ output: String, _ o: VideoOptions, _ s: VideoSources, _ w: Int, _ h: Int, logoInput: Int, filmInput: Int,
                                    texts: [(input: Int, picture: VideoTextPicture)], clock: Timeline?) -> String {
        var g = fit(input, output + "a", Size(w: s.info.width, h: s.info.height), s.info, o, w, h, before: turn(o))
        var last = output + "a"
        let a = adjust(o)
        if !a.isEmpty {
            g += ";[\(last)]\(a)[\(output)c]"
            last = output + "c"
        }
        let look = film(last, filmInput, output, o.film, s.film != nil, w, h)
        g += look.graph
        last = look.last
        if s.logo != nil {
            g += ";" + logo(last, "\(logoInput):v", output + "d", o, w, h)
            last = output + "d"
        }
        let full = size(o, s.info)
        for (i, item) in texts.enumerated() {
            let next = "\(output)x\(i)"
            g += ";" + text(last, item.input, next, item.picture, o, w, h, full, clock: clock)
            last = next
        }
        return g + ";[\(last)]null[\(output)]"
    }

    // MARK: - Vídeo completo

    /// Argumentos para gravar um vídeo editado em `output` (MP4).
    /// `preview`: metade do tamanho e compressão rápida, para assistir antes de processar.
    static func render(_ o: VideoOptions, _ s: VideoSources, to output: String, preview: Bool = false) throws -> [String] {
        let t = try plan(o, s)
        let w = preview ? even(Double(t.w) / 2) : t.w, h = preview ? even(Double(t.h) / 2) : t.h
        var a = ["-hide_banner", "-nostdin", "-y", "-v", "error", "-progress", "pipe:1", "-nostats"]
        var inputs = 0
        func add(_ args: [String]) -> Int {
            a += args
            inputs += 1
            return inputs - 1
        }
        let mainIn = add(["-ss", Self.t(o.trimStart), "-t", Self.t(t.seconds(t.mainFrames) * o.speed + 0.1), "-i", s.main])
        let coverIn = s.cover.map { add(["-framerate", t.rate, "-i", $0]) }
        let endIn = s.end.map { s.endInfo != nil ? add(["-i", $0]) : add(["-framerate", t.rate, "-i", $0]) }
        let logoIn = s.logo.map { add(["-i", $0]) } ?? -1
        let texts = s.texts.filter { span($0.layer, t.seconds(t.mainFrames)) != nil }.map { (input: add(["-i", $0.path]), picture: $0) }
        let filmIn = s.film.map { add(["-i", $0]) } ?? -1
        let musicIn: Int? = o.usesMusic ? s.music.map { add(["-stream_loop", "-1", "-i", $0]) } : nil

        var g: [String] = []
        // imagem
        let speed = o.speed != 1 ? "setpts=PTS/\(n(o.speed))," : ""
        g.append("[\(mainIn):\(s.info.videoIndex)]\(speed)fps=\(t.rate):start_time=0[m0]")
        g.append(mainPicture("m0", "m1", o, s, w, h, logoInput: logoIn, filmInput: filmIn, texts: texts, clock: t))
        g.append("[m1]tpad=stop=-1:stop_mode=clone,trim=end_frame=\(t.mainFrames)[mv]")
        var body = "mv"
        if let coverIn {
            g.append(fit("\(coverIn):v", "c0", s.coverSize, nil, o, w, h))
            g.append("[c0]loop=loop=-1:size=1:start=0,fps=\(t.rate),trim=end_frame=\(t.coverFrames)[cv]")
            g.append("[cv][mv]concat=n=2:v=1:a=0,settb=\(t.timeBase),setpts=N[bv]")
            body = "bv"
        }
        if let endIn {
            if let e = s.endInfo {
                g.append("[\(endIn):\(e.videoIndex)]fps=\(t.rate):start_time=0[e0]")
                g.append(fit("e0", "e1", Size(w: e.width, h: e.height), e, o, w, h))
                g.append("[e1]tpad=stop=-1:stop_mode=clone,trim=end_frame=\(t.endFrames)[ev]")
            } else {
                g.append(fit("\(endIn):v", "e1", s.endSize, nil, o, w, h))
                g.append("[e1]loop=loop=-1:size=1:start=0,fps=\(t.rate),trim=end_frame=\(t.endFrames)[ev]")
            }
            if t.join == .fade {
                g.append("[\(body)][ev]xfade=transition=fade:duration=\(Self.t(t.seconds(t.overlap))):offset=\(Self.t(t.seconds(t.bodyFrames - t.overlap)))[jv]")
            } else {
                var left = body, right = "ev"
                if t.join == .black {
                    g.append("[\(body)]fade=t=out:st=\(Self.t(t.seconds(t.bodyFrames) - 0.3)):d=0.300[lv]")
                    g.append("[ev]fade=t=in:st=0:d=0.300[rv]")
                    left = "lv"
                    right = "rv"
                }
                g.append("[\(left)][\(right)]concat=n=2:v=1:a=0,settb=\(t.timeBase),setpts=N[jv]")
            }
            body = "jv"
        }
        g.append("[\(body)]format=yuv420p,setsar=1[v]")

        // som
        let ownSound = s.info.hasAudio && (o.sound == .keep || o.sound == .mix)
        let endSound = endIn != nil && s.endInfo?.hasAudio == true
        let sound = o.sound != .mute && (ownSound || endSound || musicIn != nil)
        if sound {
            let bodyTime = Self.t(t.seconds(t.bodyFrames))
            if ownSound, let audio = s.info.audioIndex {
                let tempo = o.speed != 1 ? ",atempo=\(n(o.speed))" : ""
                let voice = o.usesVoice && !o.voice.filters.isEmpty ? "," + o.voice.filters : ""
                g.append("[\(mainIn):\(audio)]\(soundShape)\(tempo)\(voice),apad,atrim=end=\(Self.t(t.seconds(t.mainFrames)))[ma]")
            } else {
                g.append("anullsrc=r=48000:cl=stereo,atrim=end=\(Self.t(t.seconds(t.mainFrames)))[ma]")
            }
            var ba = "ma"
            if coverIn != nil {
                g.append("anullsrc=r=48000:cl=stereo,atrim=end=\(Self.t(t.seconds(t.coverFrames)))[ca]")
                g.append("[ca][ma]concat=n=2:v=0:a=1[ba]")
                ba = "ba"
            }
            if let musicIn {
                let fadeAt = Self.t(max(0, t.seconds(t.bodyFrames) - 0.8))
                g.append("[\(musicIn):a:0]\(soundShape),atrim=end=\(bodyTime),volume=\(n(o.musicVolume / 100)),afade=t=out:st=\(fadeAt):d=0.800[mu]")
                var music = "mu"
                if ownSound, o.usesVoice, !o.voice.ducking.isEmpty {
                    g.append("[\(ba)]asplit=2[vo][vk]")
                    g.append("[mu][vk]\(o.voice.ducking)[md]")
                    ba = "vo"
                    music = "md"
                }
                g.append("[\(ba)][\(music)]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.950:level=disabled[xa]")
                ba = "xa"
            }
            if let endIn {
                let endTime = Self.t(t.seconds(t.endFrames))
                if endSound, let audio = s.endInfo?.audioIndex {
                    g.append("[\(endIn):\(audio)]\(soundShape),apad,atrim=end=\(endTime)[ea]")
                } else {
                    g.append("anullsrc=r=48000:cl=stereo,atrim=end=\(endTime)[ea]")
                }
                if t.join == .fade {
                    g.append("[\(ba)][ea]acrossfade=d=\(Self.t(t.seconds(t.overlap)))[ja]")
                } else {
                    var left = ba, right = "ea"
                    if t.join == .black {
                        g.append("[\(ba)]afade=t=out:st=\(Self.t(t.seconds(t.bodyFrames) - 0.3)):d=0.300[la]")
                        g.append("[ea]afade=t=in:st=0:d=0.300[ra]")
                        left = "la"
                        right = "ra"
                    }
                    g.append("[\(left)][\(right)]concat=n=2:v=0:a=1[ja]")
                }
                ba = "ja"
            }
            g.append("[\(ba)]\(o.levelSound ? "loudnorm=I=-14:TP=-1.5:LRA=11," : "")aresample=48000,atrim=end=\(Self.t(t.duration))[a]")
        }

        a += ["-filter_complex", g.joined(separator: ";"), "-map", "[v]"]
        a += sound ? ["-map", "[a]"] : ["-an"]

        let crf = o.quality == .light ? 26 : o.quality == .standard ? 21 : 17
        let top = o.quality == .light ? 4 : o.quality == .standard ? 10 : 20
        a += ["-c:v", "libx264", "-preset", preview ? "ultrafast" : "medium", "-crf", preview ? "28" : "\(crf)"]
        if !preview { a += ["-profile:v", "high", "-maxrate", "\(top)M", "-bufsize", "\(top * 2)M"] }
        a += ["-pix_fmt", "yuv420p", "-g", "\(round(t.fps * 2))", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv"]
        if sound { a += ["-c:a", "aac", "-b:a", "160k", "-ar", "48000", "-ac", "2"] }
        a += ["-map_chapters", "-1"]
        if o.cleanMetadata || preview {
            a += cleanFlags
            // o nome do codificador e as mensagens SEI da x264 também saem
            a += ["-metadata:s:v:0", "encoder=H.264", "-bsf:v", "filter_units=remove_types=6", "-movflags", "+faststart"]
        } else {
            a += ["-map_metadata", "\(mainIn)", "-movflags", "+faststart+use_metadata_tags"]
        }
        a += ["-f", "mp4", output]
        return a
    }

    private static let cleanFlags = ["-map_metadata", "-1", "-fflags", "+bitexact", "-flags:v", "+bitexact", "-flags:a", "+bitexact"]

    // MARK: - Só limpar

    /// Contêiner da cópia sem recodificar: MP4 quando o conteúdo cabe nele; senão, o do próprio formato.
    static func cleanContainer(_ info: VideoInfo) -> (ext: String, muxer: String) {
        let audio = info.audioCodec
        func has(_ set: [String]) -> Bool { audio.map { set.contains($0) } ?? true }
        if ["h264", "hevc", "mpeg4"].contains(info.videoCodec), has(["aac", "mp3", "ac3", "eac3", "alac"]) { return ("mp4", "mp4") }
        if ["vp8", "vp9", "av1"].contains(info.videoCodec), has(["opus", "vorbis"]) { return ("webm", "webm") }
        if ["h264", "hevc", "mpeg4", "prores", "mjpeg"].contains(info.videoCodec) { return ("mov", "mov") }
        return ("mkv", "matroska")
    }

    /// Copia imagem e som sem recodificar, só trocando o contêiner e deixando os metadados para trás.
    static func clean(_ info: VideoInfo, input: String, to output: String) throws -> [String] {
        guard info.hasVideo else { throw VideoFailure("Este arquivo não tem imagem de vídeo.") }
        var a = ["-hide_banner", "-nostdin", "-y", "-v", "error", "-progress", "pipe:1", "-nostats", "-i", input, "-map", "0:\(info.videoIndex)"]
        if let audio = info.audioIndex { a += ["-map", "0:\(audio)"] }
        a += ["-c", "copy", "-map_chapters", "-1"]
        a += cleanFlags
        if info.videoCodec == "h264" { a += ["-bsf:v", "filter_units=remove_types=6"] }
        let muxer = cleanContainer(info).muxer
        let apple = muxer == "mp4" || muxer == "mov"
        if info.videoCodec == "hevc", apple { a += ["-tag:v", "hvc1"] }
        if apple { a += ["-movflags", "+faststart"] }
        a += ["-f", muxer, output]
        return a
    }

    // MARK: - Quadros soltos

    private static let pngOut = ["-frames:v", "1", "-c:v", "png", "-f", "image2pipe", "pipe:1"]

    /// Um quadro do original, para a miniatura e para o "Antes".
    static func sourceFrame(_ info: VideoInfo, input: String, time: Double, maxSide: Int) -> [String] {
        let k = min(1, Double(maxSide) / Double(max(max(info.width, info.height), 1)))
        let graph = "[0:\(info.videoIndex)]scale=\(even(Double(info.width) * k)):\(even(Double(info.height) * k))\(color(info)),setsar=1,format=yuv420p,"
            + "scale=in_color_matrix=bt709:in_range=tv,format=rgb24[v]"
        return ["-hide_banner", "-nostdin", "-v", "error", "-ss", t(max(0, min(time, info.duration - 0.1))), "-i", input,
                "-filter_complex", graph, "-map", "[v]"] + pngOut
    }

    /// Um quadro do resultado, com o mesmo caminho do arquivo final. `time` conta do começo do trecho.
    static func resultFrame(_ moment: VideoMoment, _ o: VideoOptions, _ s: VideoSources, time: Double, divide: Int = 2) -> [String] {
        let full = size(o, s.info)
        let w = even(Double(full.w) / Double(divide)), h = even(Double(full.h) / Double(divide))
        var a = ["-hide_banner", "-nostdin", "-v", "error"]
        let g: String
        if moment == .cover, let cover = s.cover {
            a += ["-i", cover]
            g = fit("0:v", "p", s.coverSize, nil, o, w, h)
        } else if moment == .end, let end = s.end {
            if let e = s.endInfo {
                a += ["-ss", t(max(0, min(time, e.duration - 0.1))), "-i", end]
                g = fit("0:\(e.videoIndex)", "p", Size(w: e.width, h: e.height), e, o, w, h)
            } else {
                a += ["-i", end]
                g = fit("0:v", "p", s.endSize, nil, o, w, h)
            }
        } else {
            let at = max(0, min(o.trimStart + time * o.speed, s.info.duration - 0.1))
            a += ["-ss", t(at), "-i", s.main]
            if let logo = s.logo { a += ["-i", logo] }
            let length = max(0.1, (s.info.duration - o.trimStart - o.trimEnd) / o.speed)
            var texts: [(input: Int, picture: VideoTextPicture)] = []
            for p in s.texts {
                guard let on = span(p.layer, length), time >= on.from, time < on.to || on.to >= length else { continue }
                a += ["-i", p.path]
                texts.append((input: (s.logo == nil ? 1 : 2) + texts.count, picture: p))
            }
            let filmIn = (s.logo == nil ? 1 : 2) + texts.count
            if let film = s.film { a += ["-i", film] }
            g = mainPicture("0:\(s.info.videoIndex)", "p", o, s, w, h, logoInput: 1, filmInput: filmIn, texts: texts, clock: nil)
        }
        a += ["-filter_complex", g + ";[p]scale=in_color_matrix=bt709:in_range=tv,format=rgb24[v]", "-map", "[v]"]
        return a + pngOut
    }

    /// A capa enquadrada, em JPG, para subir como miniatura do anúncio.
    static func coverImage(_ o: VideoOptions, _ s: VideoSources, to output: String) -> [String] {
        let out = size(o, s.info)
        let graph = fit("0:v", "p", s.coverSize, nil, o, out.w, out.h)
            + ";[p]scale=in_color_matrix=bt709:in_range=tv:out_color_matrix=smpte170m:out_range=pc,format=yuvj420p[v]"
        return ["-hide_banner", "-nostdin", "-y", "-v", "error", "-i", s.cover ?? "", "-filter_complex", graph,
                "-map", "[v]", "-frames:v", "1", "-c:v", "mjpeg", "-q:v", "2", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:v", "+bitexact",
                "-f", "image2", "-update", "1", output]
    }

    // MARK: - Textos

    /// 0:07, 1:23.
    static func clock(_ seconds: Double) -> String {
        let s = max(0, round(seconds))
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    static func megabytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576
        return String(format: mb >= 10 ? "%.0f" : "%.1f", locale: posix, mb).replacingOccurrences(of: ".", with: ",") + " MB"
    }

    /// Dados do arquivo original em uma linha.
    static func describe(_ info: VideoInfo) -> String {
        var parts = ["\(info.width)×\(info.height)", clock(info.duration)]
        if info.fps > 0 { parts.append("\(round(info.fps)) fps") }
        if info.bytes > 0 { parts.append(megabytes(info.bytes)) }
        parts.append(info.hasAudio ? "com som" : "sem som")
        return parts.joined(separator: " · ")
    }

    /// O que vai sair, em uma linha.
    static func describe(_ o: VideoOptions, _ s: VideoSources) throws -> String {
        if o.mode == .clean {
            return "Cópia sem recodificar em \(cleanContainer(s.info).ext.uppercased()), sem metadados e com hash novo."
        }
        let t = try plan(o, s)
        var parts = ["\(t.w)×\(t.h)", clock(t.duration), "\(round(t.fps)) fps"]
        if t.coverFrames > 0 { parts.append("capa de \(o.coverTime.label)") }
        if t.endFrames > 0 { parts.append("final de \(clock(t.seconds(t.endFrames)))") }
        if !s.texts.isEmpty { parts.append(s.texts.count == 1 ? "1 texto" : "\(s.texts.count) textos") }
        if o.film.level != .off { parts.append("visual de filme") }
        if o.usesVoice, s.info.hasAudio { parts.append("voz tratada") }
        if o.speed != 1 { parts.append(plain(o.speed) + "×") }
        parts.append(o.cleanMetadata ? "sem metadados" : "com os metadados do original")
        return parts.joined(separator: " · ")
    }

    /// 1.0.0-beta.35: o que foi ajustado, com os valores, em uma linha do relatório. Recebe as opções já com a abertura e o ritmo da versão.
    static func adjustments(_ o: VideoOptions) -> String {
        if o.mode == .clean { return "só limpeza, sem recodificar" }
        func signed(_ v: Double) -> String { (v > 0 ? "+" : "−") + plain(abs(v)) + "%" }
        var parts = ["formato \(o.format.label)", o.fit.label.lowercased()]
        if o.trimEnd > 0 { parts.append("\(plain(o.trimEnd)) s a menos no fim") }
        if o.limit != .none { parts.append("até \(o.limit.label)") }
        for (name, v) in [("brilho", o.brightness), ("contraste", o.contrast), ("saturação", o.saturation), ("tons médios", o.gamma)] where v != 0 {
            parts.append("\(name) \(signed(v))")
        }
        if o.sharpen { parts.append("mais nitidez") }
        if o.zoom > 100 { parts.append("zoom \(plain(o.zoom))%") }
        if o.mirror { parts.append("espelhado") }
        let f = o.film
        if f.level != .off {
            let own = f.level == .custom ? ", cor \(plain(f.tintAmount)), vinheta \(plain(f.vignette)), textura \(plain(f.textureAmount)), grão \(plain(f.grain))" : ""
            parts.append("visual de filme \(f.level.label) (\(f.tint.label), \(f.texture.label)\(own))")
        }
        if o.usesVoice {
            let own = o.voice.level == .custom ? " (chiado \(plain(o.voice.denoise)), clareza \(plain(o.voice.clarity)), trilha \(plain(o.voice.duck)))" : ""
            parts.append("voz e som \(o.voice.level.label)\(own)")
        }
        for slot in VideoTextSlot.allCases where !o.written(slot).isEmpty && o[slot].entry != .none { parts.append("\(slot.label) com entrada \(o[slot].entry.label)") }
        if o.usesLogo { parts.append("logo ou selo") }
        parts.append(o.sound == .mute ? "sem som" : "som: \(o.sound.label)" + (o.usesMusic ? " a \(plain(o.musicVolume))%" : ""))
        if o.levelSound, o.sound != .mute { parts.append("volume nivelado") }
        if o.rate == .fps30 { parts.append("30 fps") }
        parts.append("qualidade \(o.quality.label)")
        parts.append(o.cleanMetadata ? "sem metadados" : "metadados mantidos")
        return parts.joined(separator: " · ")
    }

    /// Avisos sobre um vídeo com as opções atuais.
    static func notes(_ o: VideoOptions, _ s: VideoSources) throws -> [String] {
        if o.mode == .clean { return [] }
        let t = try plan(o, s)
        var notes: [String] = []
        let kw = Double(t.w) / Double(s.info.width), kh = Double(t.h) / Double(s.info.height)
        let k = o.fit == .cover ? max(kw, kh) : min(kw, kh)
        if k > 1.6 { notes.append("Resolução baixa (\(s.info.width)×\(s.info.height)): a imagem vai ser ampliada e pode ficar borrada.") }
        if s.info.isHDR { notes.append("Vídeo em HDR: as cores passam para SDR, o padrão dos anúncios.") }
        if t.shortened { notes.append("Passa do limite de \(o.limit.label): o vídeo principal fica com \(clock(t.seconds(t.mainFrames))).") }
        for p in s.texts where span(p.layer, t.seconds(t.mainFrames)) == nil {
            notes.append("O texto de \(p.slot.label) não aparece: ele entra em \(clock(p.layer.start)) e o vídeo principal tem \(clock(t.seconds(t.mainFrames))).")
        }
        if !s.info.hasAudio, o.sound == .keep { notes.append("O original não tem som.") }
        return notes
    }
}

enum VideoNames {
    /// O que diferencia uma versão das outras: `_capa2_titulo1_trilha3`. Só entra o que tem mais de uma opção.
    static func tail(_ o: VideoOptions, _ v: VideoVersion) -> String {
        var tail = coverTail(o, v)
        if o.openings.count > 1 { tail += "_abertura\(v.opening + 1)" }
        if o.paces.count > 1 { tail += "_ritmo\(v.pace + 1)" }
        for slot in VideoTextSlot.allCases where o.written(slot).count > 1 { tail += "_\(slot.tag)\(v[slot] + 1)" }
        if o.musics.count > 1 { tail += "_trilha\(v.music + 1)" }
        return tail
    }

    /// Só a parte da capa, para o JPG dela.
    static func coverTail(_ o: VideoOptions, _ v: VideoVersion) -> String {
        o.coverUse == .all && o.covers.count > 1 ? "_capa\(v.cover + 1)" : ""
    }

    /// Nome de um arquivo, sem extensão: `video_001`, `video_001_capa2` ou o nome original.
    static func base(index: Int, total: Int, options o: VideoOptions, original: String, tail: String = "") -> String {
        if o.naming == .original { return StoryNames.cleanPrefix(original, fallback: "video") + tail }
        let width = max(3, String(max(total, 1)).count)
        var number = String(max(index, 0))
        while number.count < width { number = "0" + number }
        return "\(StoryNames.cleanPrefix(o.prefix, fallback: "video"))_\(number)\(tail)"
    }

    /// Dois arquivos com o mesmo nome (de pastas diferentes): o segundo ganha _2.
    static func unique(_ name: String, _ used: inout Set<String>) -> String {
        var o = name
        var n = 2
        while !used.insert(o).inserted {
            o = "\(name)_\(n)"
            n += 1
        }
        return o
    }
}
