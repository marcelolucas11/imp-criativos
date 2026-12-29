// 1.0.0-beta.27: gera windows/tests/IMPCriativos.Tests/fixtures/paridade-mac.json a partir do código Swift do Mac.
// O teste ParidadeMacTests da versão Windows gera os mesmos textos e sorteios em C# e compara um por um.
// Rodado pelo CI do Mac (ci.yml): compila todo o Sources/IMPCriativos (menos o @main) junto com este arquivo.
// Uso: scripts/paridade/gerar.sh   (precisa de macOS e da libjpeg-turbo compilada)
import Foundation

var out: [String: String] = [:]

func put(_ key: String, _ value: String) { out[key] = value }
func d(_ v: Double) -> String { "\(v)" }

for keep in [false, true] {
    UserDefaults.standard.set(keep, forKey: Niche.keepNoticesKey)
    let k = keep ? "manter" : "remover"
    put("niche.noticesRule.\(k)", Niche.noticesRule)
    let plan = CreativePlan(forbiddenTerms: ["AVIATOR", "@marca"], originalText: "AVIATOR\nGANHE GIROS",
                            finalText: "GANHE GIROS", cleanInstruction: "Erase the AVIATOR logo at the top.",
                            variationRules: "Keep the red plane.", doubts: "", model: "m", needsCleaning: true)
    put("prompts.cleanFromPlan.\(k)", Prompts.cleanFromPlan(plan, extra: "  tirar o selo ", redoNote: "ficou borrado"))
    put("prompts.cleanFromPlan.vazio.\(k)", Prompts.cleanFromPlan(CreativePlan(forbiddenTerms: [], originalText: "", finalText: "",
        cleanInstruction: "x", variationRules: "", doubts: "", model: nil, needsCleaning: nil), extra: "", redoNote: nil))
    put("prompts.clean.\(k)", Prompts.clean(removeItems: ["Logotipo da empresa", "CNPJ"], extra: "sem o selo",
                                            textChanges: "Trocar \"R$ 10\" por \"R$ 5\"", forbidden: ["MARCA"], redoNote: "refazer"))
    put("prompts.clean.min.\(k)", Prompts.clean(removeItems: ["Logo"], extra: "", redoNote: nil))
    put("prompts.analysis.\(k)", Prompts.analysis(removeItems: ["Logo"], textChanges: "", forbidden: ["X1"]))
    put("prompts.analysis.changes.\(k)", Prompts.analysis(removeItems: ["Logo", "Site"], textChanges: "Incluir \"Nome\"", forbidden: []))
    let axis = VariationAxis(name: "Neon", instruction: "Complete redesign with neon.")
    put("prompts.variation.\(k)", Prompts.variation(axis: axis, transcript: "  GANHE GIROS\nSÓ HOJE ", extra: "extra", direction: "mais escuro",
                                                    textChanges: "", forbidden: ["AVIATOR"], rules: "Keep the plane.", redoNote: "a b"))
    put("prompts.variation.changes.\(k)", Prompts.variation(axis: axis, transcript: nil, extra: "", textChanges: "Incluir \"Y\"", redoNote: nil))
    put("prompts.variation.semtexto.\(k)", Prompts.variation(axis: axis, transcript: "", extra: "", redoNote: nil))
    put("prompts.textCheck.\(k)", Prompts.textCheck(expected: "GANHE GIROS", removeItems: ["Logo"], forbidden: ["AVIATOR"]))
    // 1.0.0-beta.36: limpeza desligada (texto copiado da imagem; checagem com a leitura do computador)
    put("prompts.variation.referencia.\(k)", Prompts.variation(axis: axis, transcript: nil, extra: "", forbidden: ["AVIATOR"],
                                                               textFromReference: true, redoNote: nil))
    put("prompts.textCheck.ocr.\(k)", Prompts.textCheck(expected: "GANHE GIROS", removeItems: ["Logo"], fromOCR: true))
    put("prompts.textCheck.ocr.changes.\(k)", Prompts.textCheck(expected: "GANHE GIROS", removeItems: ["Logo"], forbidden: ["AVIATOR"],
                                                                fromOCR: true, textChanges: " Trocar A por B "))
    put("prompts.neutral.\(k)", Prompts.neutral("PROMPT"))
    let ins = BatchInstructions(raw: " tirar aviator ", removeItems: ["Palavra \"Aviator\""], textChanges: "Trocar A por B", direction: "noite")
    put("planner.prompt.\(k)", CreativePlanner.prompt(removeItems: ["Logo", "@x"], extra: " fixo ", instructions: ins))
    put("planner.prompt.vazio.\(k)", CreativePlanner.prompt(removeItems: [], extra: "", instructions: nil))
}
UserDefaults.standard.removeObject(forKey: Niche.keepNoticesKey)
put("niche.promptContext", Niche.promptContext)
put("niche.mainSubject", Niche.mainSubject)
put("niche.characterRules", Niche.characterRules)
put("niche.coherenceRules", Niche.coherenceRules)
put("instructions.prompt", InstructionInterpreter.prompt(for: "tirar o nome Aviator\ne deixar à noite"))
put("forbidden.fallback", ForbiddenTerms.fallback(from: ["Nome da empresa (escrito em qualquer lugar da imagem)", "Palavra \"Aviator\"",
    "nome Fortune Tiger", "Logotipo da empresa", "Blaze, Stake e KTO", "o @minhabet"]).joined(separator: "|"))
put("forbidden.found", ForbiddenTerms.found(in: "Jogue AVI ATOR agora! fera", terms: ["Aviator", "Ferramenta", "fera"]).joined(separator: "|"))
put("forbidden.strip", ForbiddenTerms.strip(["AVIATOR"], from: "GOSTA DE AVIATOR ?\nAVIATOR\nJOGUE  JÁ"))
put("forbidden.normalize", ForbiddenTerms.normalize("Ação — ＡＢＣ @Marca.com!"))

// 1.0.0-beta.36: custo estimado e IAs obrigatórias com a limpeza ligada e desligada
MainActor.assumeIsolated {
    let settings = AppSettings()
    for cleaning in [true, false] {
        for verify in [true, false] {
            let k = "\(cleaning ? "limpeza" : "semlimpeza").\(verify ? "checagem" : "semchecagem")"
            let e = CostEstimator.estimate(items: 3, variations: 4, clean: .openai, variation: .gemini, verifyText: verify,
                                           settings: settings, cleaning: cleaning)
            put("custo.\(k)", "\(e.imageCalls);\(e.analysisCalls);\(e.planningCalls);" + String(format: "%.4f", e.usd))
            let job = Job(name: "x", client: ClientProfile.cleanLogo, inputFolder: "", cleanProvider: .openai, variationProvider: .gemini,
                          analysisProvider: .openai, variationsPerItem: 4, sizeMode: .original, format: .jpg, verifyText: verify,
                          items: [], skipCleaning: cleaning ? nil : true)
            put("ias.\(k)", JobRunner.requiredProviders(job).map(\.rawValue).joined(separator: ","))
        }
    }
}

// 1.0.0-beta.31: tutorial da aba Como usar
put("guia", HelpGuide.plainText)

// 1.0.0-beta.32: Editor de vídeo (os mesmos casos de windows/tests/IMPCriativos.Tests/VideoParity.cs)
func lines(_ a: [String]) -> String { a.joined(separator: "\n") }
do {
    var vertical = VideoInfo()
    vertical.width = 720; vertical.height = 1280; vertical.fps = 29.98; vertical.duration = 12.34; vertical.videoCodec = "h264"
    vertical.audioIndex = 1; vertical.audioCodec = "aac"; vertical.matrix = "bt709"; vertical.bytes = 9_876_543
    var wide = VideoInfo()
    wide.width = 1920; wide.height = 1080; wide.fps = 23.976; wide.duration = 40; wide.videoIndex = 1; wide.videoCodec = "hevc"
    wide.matrix = "bt2020nc"; wide.transfer = "arib-std-b67"; wide.bytes = 123_456_789
    var small = VideoInfo()
    small.width = 426; small.height = 240; small.fps = 12.5; small.duration = 7.77; small.videoCodec = "vp9"; small.audioIndex = 1; small.audioCodec = "opus"
    var full = VideoOptions()
    full.coverEnabled = true; full.coverFiles = ["/c1.png", "/c2.png"]; full.endEnabled = true; full.endFile = "/f.mp4"
    full.logoEnabled = true; full.logoFile = "/l.png"; full.sound = .mix; full.musicFiles = ["/t.mp3"]; full.levelSound = true
    full.brightness = 7; full.contrast = -12; full.saturation = 5; full.sharpen = true; full.trimStart = 0.7; full.trimEnd = 1.3; full.speed = 1.15
    for (name, info) in [("vertical", vertical), ("largo", wide), ("pequeno", small)] {
        var s = VideoSources()
        s.main = "/m.mp4"; s.info = info; s.cover = "/c1.png"; s.coverSize = .init(w: 1200, h: 1500); s.end = "/f.mp4"
        var last = vertical
        last.duration = 3.21
        s.endInfo = last; s.logo = "/l.png"; s.music = "/t.mp3"
        for format in VideoFormat.allCases {
            for fit in VideoFit.allCases {
                for join in VideoJoin.allCases {
                    var x = full
                    x.format = format; x.fit = fit; x.join = join; x.backColor = RGBColor(r: 0.2, g: 0.4, b: 1)
                    x.coverTime = join == .fade ? .one : .frame
                    let key = "\(name).\(format.rawValue).\(fit.rawValue).\(join.rawValue)"
                    put("video.args.\(key)", lines(try VideoPlan.render(x, s, to: "/o.mp4")))
                    put("video.resumo.\(key)", try VideoPlan.describe(x, s) + "\n" + lines(try VideoPlan.notes(x, s)))
                }
            }
        }
        for place in VideoLogoPlace.allCases {
            var x = VideoOptions()
            x.logoEnabled = true; x.logoPlace = place; x.logoSafe = place != .top; x.logoOpacity = 55; x.logoSize = 33
            put("video.logo.\(name).\(place.rawValue)", lines(VideoPlan.resultFrame(.main, x, s, time: 1.5)))
        }
        for sound in VideoSound.allCases {
            for quality in VideoQuality.allCases {
                var x = VideoOptions()
                x.sound = sound; x.quality = quality; x.cleanMetadata = quality != .high; x.limit = .s15; x.rate = quality == .light ? .fps30 : .keep
                var plain = VideoSources()
                plain.main = "/m.mp4"; plain.info = info; plain.music = "/t.mp3"; plain.end = quality == .high ? "/e.png" : nil; plain.endSize = .init(w: 800, h: 600)
                put("video.som.\(name).\(sound.rawValue).\(quality.rawValue)", lines(try VideoPlan.render(x, plain, to: "/o.mp4", preview: quality == .standard)))
            }
        }
        put("video.limpar.\(name)", lines(try VideoPlan.clean(info, input: "/m.mp4", to: "/o")))
        put("video.origem.\(name)", lines(VideoPlan.sourceFrame(info, input: "/m.mp4", time: 100, maxSide: 240)))
        put("video.quadros.\(name)", lines(VideoPlan.resultFrame(.cover, full, s, time: 0)) + "\n--\n" + lines(VideoPlan.resultFrame(.end, full, s, time: 0.5)))
        put("video.capa.\(name)", lines(VideoPlan.coverImage(full, s, to: "/o.jpg")))
        var only = VideoOptions()
        only.mode = .clean
        put("video.dados.\(name)", VideoPlan.describe(info) + "\n" + (try VideoPlan.describe(only, s)))
    }
    func named(_ change: (inout VideoOptions) -> Void) -> VideoOptions {
        var x = VideoOptions()
        change(&x)
        return x
    }
    put("video.nomes", lines([
        VideoNames.base(index: 7, total: 20, options: named { $0.prefix = " Promoção de Verão! " }, original: "x"),
        VideoNames.base(index: 7, total: 2000, options: named { $0.prefix = "" }, original: "x", tail: "_capa3"),
        VideoNames.base(index: 1, total: 1, options: named { $0.naming = .original }, original: "Vídeo (final) 02", tail: "_capa2"),
        VideoNames.base(index: 1, total: 1, options: named { $0.naming = .original }, original: "日本"),
    ]))
    // 1.0.0-beta.33: textos na tela, versões, zoom, espelho, tons médios, presets e relatório
    func layer(_ slot: VideoTextSlot, _ change: (inout VideoTextLayer) -> Void) -> VideoTextLayer {
        var l = VideoTextLayer.standard(slot)
        l.enabled = true
        change(&l)
        return l
    }
    let title = layer(.title) { $0.texts = ["GANHE", " ", "JOGUE\nJÁ"] }
    let call = layer(.call) { $0.texts = ["Só hoje"]; $0.start = 1.5; $0.seconds = 2; $0.fade = true; $0.position = 37 }
    let cta = layer(.cta) { $0.texts = ["Entrar"]; $0.start = 5; $0.fade = true }
    let late = layer(.cta) { $0.texts = ["Entrar"]; $0.start = 29 }
    for (name, info) in [("vertical", vertical), ("largo", wide), ("pequeno", small)] {
        for format in VideoFormat.allCases {
            var x = VideoOptions()
            x.format = format; x.fit = format == .square ? .cover : .blurFit; x.textSafe = format != .feed
            x.zoom = 118; x.mirror = format != .wide; x.gamma = format == .story ? 0 : -9; x.speed = 1.3
            x.title = title; x.call = call; x.cta = cta
            var s = VideoSources()
            s.main = "/m.mp4"; s.info = info; s.logo = format == .wide ? "/l.png" : nil
            s.texts = [VideoTextPicture(path: "/t1.png", size: .init(w: 901, h: 233), layer: title, slot: .title),
                       VideoTextPicture(path: "/t2.png", size: .init(w: 500, h: 80), layer: call, slot: .call),
                       VideoTextPicture(path: "/t3.png", size: .init(w: 333, h: 90), layer: format == .square ? late : cta, slot: .cta)]
            put("video.textos.\(name).\(format.rawValue)", lines(try VideoPlan.render(x, s, to: "/o.mp4", preview: format == .feed)) + "\n--\n"
                + lines(VideoPlan.resultFrame(.main, x, s, time: 1.6)) + "\n--\n" + lines(VideoPlan.resultFrame(.main, x, s, time: 4)) + "\n--\n"
                + (try VideoPlan.describe(x, s)) + "\n" + lines(try VideoPlan.notes(x, s)))
        }
    }
    var many = VideoOptions()
    many.coverEnabled = true; many.coverFiles = ["/a.png", "/b.png"]; many.title = title; many.call = call; many.cta = layer(.cta) { $0.texts = ["A", "B"] }
    many.sound = .mix; many.musicFiles = ["/1.mp3", "/2.mp3", "/3.mp3"]
    put("video.versoes", many.versionsText + "\n" + lines(many.versionList.map { v in
        [VideoNames.tail(many, v), VideoNames.coverTail(many, v), many.versionLabel(v), many.cover(v, index: 3) ?? "", many.text(v, .title) ?? "", many.text(v, .cta) ?? "", many.music(v) ?? ""].joined(separator: "|")
    }))
    var paired = many
    paired.coverUse = .paired; paired.sound = .keep; paired.title.enabled = false
    put("video.versoes.ordem", paired.versionsText + "\n" + lines(paired.versionList.map { VideoNames.tail(paired, $0) + "|" + (paired.cover($0, index: 3) ?? "") }))
    let sentence = "Uma frase comprida para quebrar em várias linhas\n\ne umapalavramuitocompridaquenaocabe"
    for font in VideoFont.allCases {
        for (w, h) in [(1080, 1920), (1920, 1080), (600, 480)] {
            var l = VideoTextLayer()
            l.font = font; l.size = 14; l.box = font == .fun; l.stroke = 8; l.angle = font == .hand ? 12 : -4
            let m = VideoText.layout(sentence, l, .init(w: w, h: h), safe: font != .tall) { Double($0.count) * $1 * 0.5 }
            put("video.quebra.\(font.rawValue).\(w)", lines(m.lines) + "\n" + [m.size, m.width, m.height, m.padX, m.padY].map(VideoPlan.n).joined(separator: " "))
        }
    }
    let probe = #"{"format":{"tags":{"major_brand":"isom","creation_time":"2026-01-01","COMMENT":"x","encoder":"Lavf"}},"streams":[{"codec_type":"video","tags":{"language":"por","handler_name":"VideoHandler","vendor_id":"[0][0][0][0]"}},{"codec_type":"audio","tags":{"language":"und","handler_name":"Core Media Audio"}},{"codec_type":"data"}],"chapters":[{"id":1}]}"#
    var good = VideoReportRow()
    good.source = "a;b \"c\".mov"; good.output = "video_001.mp4"; good.before = VideoHashes(sha256: "aa", md5: "bb"); good.after = VideoHashes(sha256: "cc", md5: "dd")
    var kept = good
    kept.cleaned = false
    var bad = good
    bad.leftovers = VideoReport.leftovers(Data(probe.utf8))
    var broken = good
    broken.problem = "sumiu"
    put("video.relatorio", lines([lines(bad.leftovers), lines(VideoReport.leftovers(Data("x".utf8))), VideoReport.csv([good, kept, bad, broken]), VideoReport.summary([]), VideoReport.summary([good]),
                                  VideoReport.summary([good, good]), VideoReport.summary([kept, kept]), VideoReport.summary([good, bad, broken])]))
    var stored = full
    let gone = VideoPresets.forgetMissing(&stored) { $0 == "/c2.png" || $0 == "/l.png" }
    let one = VideoPresets.save([], "  Cliente A ", full)
    let two = VideoPresets.save(VideoPresets.save(one, "B", full), "cliente a", many)
    let crowd = (0..<30).map { VideoPreset(name: "p\($0)", options: VideoOptions()) }
    put("video.presets", lines([gone.joined(separator: ","), stored.coverFiles.joined(separator: ","), stored.endFile ?? "-", stored.logoFile ?? "-", stored.musicFiles.joined(separator: ","),
                                two.map(\.name).joined(separator: ","), VideoPresets.remove(two, "CLIENTE A").map(\.name).joined(separator: ","),
                                VideoPresets.problem([], "  ") ?? "", VideoPresets.problem(crowd, "novo") ?? "", VideoPresets.problem(crowd, "P3") ?? "pode"]))
    let old = try JSONDecoder().decode(VideoOptions.self, from: Data(#"{"sound":"mix","musicFile":"/velha.mp3","title":{"enabled":true,"texts":["Oi"],"font":"hand"}}"#.utf8))
    put("video.leitura", lines([old.musics.joined(separator: ","), old.written(.title).joined(separator: ","), old.title.font.rawValue, VideoPlan.n(old.title.size), "\(old.textSafe)", VideoPlan.n(old.zoom)]))

    // 1.0.0-beta.34: acabamento (voz, filme e textura das letras)
    for level in VideoLevel.allCases {
        var voice = VideoVoice()
        voice.level = level; voice.denoise = 33; voice.clarity = 0; voice.duck = 140
        var film = VideoFilm()
        film.level = level; film.tintAmount = 12; film.vignette = 100; film.textureAmount = 71; film.grain = 9
        put("video.acabamento.\(level.rawValue)", lines([level.label, voice.filters, voice.ducking] + VideoTint.allCases.map { tint in
            film.tint = tint
            return tint.label + "|" + film.before + "|" + film.after
        }))
        for texture in VideoFilmTexture.allCases {
            for format in [VideoFormat.story, .wide, .square] {
                var x = VideoOptions()
                x.format = format; x.sound = format == .wide ? .keep : .mix; x.musicFiles = ["/t.mp3"]; x.voice = voice; x.film = film; x.title = title; x.speed = 1.2
                x.film.texture = texture; x.film.tint = .cold; x.contrast = 5
                var s = VideoSources()
                s.main = "/m.mp4"; s.info = vertical; s.logo = format == .story ? "/l.png" : nil; s.music = "/t.mp3"; s.film = x.film.usedTexture.map { "/" + $0.file + ".png" }
                s.cover = format == .square ? "/c.png" : nil; s.coverSize = .init(w: 100, h: 100)
                if format == .square { x.coverEnabled = true; x.coverFiles = ["/c.png"] }
                s.texts = [VideoTextPicture(path: "/t1.png", size: .init(w: 901, h: 233), layer: title, slot: .title)]
                put("video.filme.\(level.rawValue).\(texture.rawValue).\(format.rawValue)", lines(try VideoPlan.render(x, s, to: "/o.mp4", preview: format == .wide)) + "\n--\n"
                    + lines(VideoPlan.resultFrame(.main, x, s, time: 1)) + "\n--\n" + (try VideoPlan.describe(x, s)))
            }
        }
    }
    var both = VideoOptions()
    both.finish = .intense
    var apart = both
    apart.film.level = .light
    let kept34 = try JSONDecoder().decode(VideoOptions.self, from: Data(#"{"voice":{"level":"custom","duck":7},"film":{"level":"light","tint":"mono","grain":3},"title":{"textureLevel":"intense","texture":"glitter"}}"#.utf8))
    put("video.acabamento.regras", lines([both.voice.level.rawValue, both.film.level.rawValue, both.finish.rawValue, apart.finish.rawValue, VideoOptions().finish.rawValue, "\(both.usesVoice)",
                                          kept34.voice.level.rawValue, VideoPlan.n(kept34.voice.duck), VideoPlan.n(kept34.voice.denoise), kept34.film.tint.rawValue, VideoPlan.n(kept34.film.grain),
                                          kept34.film.texture.rawValue, kept34.title.textureLevel.rawValue, kept34.title.texture.rawValue, kept34.finish.rawValue]))

    // 1.0.0-beta.35: aberturas, ritmos, sorteio de combinações, entrada animada dos textos e colunas do relatório
    func numbers(_ a: [Double]) -> String { a.map(VideoPlan.n).joined(separator: " ") }
    func commas(_ a: [Int]) -> String { a.map { "\($0)" }.joined(separator: ",") }
    put("video.sorteio.base", lines(["", "  ", " 42 ", "Promoção de Natal", String(repeating: "x", count: 60)].map { (s: String) -> String in
        var g = VideoDraw.generator(s, index: 2)
        return VideoDraw.clean(s) + "|\(VideoDraw.hash(s))|\(g.next())"
    }))
    for seed in ["1", "2026", "ação"] {
        put("video.sorteio.\(seed)", lines([0, 1, 49].flatMap { (index: Int) -> [String] in
            [commas(VideoDraw.pick([2, 3, 1, 5], count: 7, seed: seed, index: index)), commas(VideoDraw.pick([10, 5, 3, 5, 5, 5, 5], count: 50, seed: seed, index: index)),
             commas(VideoDraw.pick([51], count: 50, seed: seed, index: index)), commas(VideoDraw.pick([2, 2], count: 9, seed: seed, index: index))]
        }))
    }
    var many35 = VideoOptions()
    many35.coverEnabled = true; many35.coverFiles = ["/pasta/a.png", "/pasta/b.png", "/pasta/c.png"]
    many35.trimStart = 0.5; many35.moreStarts = [3.5, 0.8, 7, 12, 20, 25]; many35.speed = 1; many35.moreSpeeds = [1.05, 1.3, 1.5]
    many35.title = layer(.title) { $0.texts = ["=GANHE\nJÁ", "+100 giros", "Só hoje; aproveite"]; $0.entry = .bounce }
    many35.call = layer(.call) { $0.texts = ["Entre"] }
    many35.sound = .mix; many35.musicFiles = ["/m/1.mp3", "/m/2.mp3"]; many35.endEnabled = true; many35.endFile = "/f/final.mp4"; many35.seed = " natal "
    put("video.beta35.versoes", lines([many35.versionsText, many35.missing ?? "", "\(many35.combinations) \(many35.versions)", numbers(many35.openings), numbers(many35.paces),
                                       VideoPlan.n(many35.nextStart), VideoPlan.n(many35.nextSpeed), VideoNames.tail(many35, many35.version(77, index: 0))]))
    var drawn = many35
    drawn.draw = true; drawn.drawCount = 9
    for index in [0, 1] {
        var made: [String] = []
        for (i, v) in drawn.versionsFor(index).enumerated() {
            let same = drawn.version(i + 1, index: index) == v ? "igual" : "diferente"
            made.append([VideoNames.tail(drawn, v), drawn.versionLabel(v), same, VideoReport.applied(drawn, v, index: index).joined(separator: "|")].joined(separator: "|"))
        }
        put("video.beta35.sorteadas.\(index)", drawn.versionsText + "\n" + lines(made))
    }
    var single = drawn
    single.drawCount = 1
    var enough = drawn
    enough.coverEnabled = false; enough.moreStarts = []; enough.moreSpeeds = []; enough.drawCount = 6
    var clean35 = drawn
    clean35.mode = .clean
    var cases35: [String] = [single.versionsText, enough.versionsText, enough.drawing ? "sorteia" : "todas", clean35.versionsText]
    cases35.append(VideoReport.applied(clean35, clean35.version(1, index: 0), index: 0).joined(separator: "|"))
    cases35.append(VideoPlan.n(named { $0.trimStart = 29.5 }.nextStart))
    cases35.append(VideoPlan.n(named { $0.trimStart = 0.2; $0.moreStarts = [29] }.nextStart))
    cases35.append(VideoPlan.n(named { $0.speed = 1.15 }.nextSpeed))
    cases35.append(VideoPlan.n(VideoOptions().nextSpeed))
    cases35.append([0, -0.0004, 1.15, 0.5, 2, 10, 0.125].map(VideoPlan.plain).joined(separator: " "))
    put("video.beta35.casos", lines(cases35))
    for entry in VideoTextEntry.allCases {
        for fade in [false, true] {
            let x = many35.resolved(many35.version(200, index: 0))
            let first = layer(.title) { $0.texts = ["A"]; $0.entry = entry; $0.fade = fade }
            let second = layer(.call) { $0.texts = ["B"]; $0.entry = entry; $0.fade = fade; $0.start = 1.5; $0.seconds = 2; $0.position = 37 }
            var s = VideoSources()
            s.main = "/m.mp4"; s.info = vertical
            s.texts = [VideoTextPicture(path: "/t1.png", size: .init(w: 901, h: 233), layer: first, slot: .title), VideoTextPicture(path: "/t2.png", size: .init(w: 500, h: 80), layer: second, slot: .call)]
            put("video.entrada.\(entry.rawValue).\(fade ? "suave" : "seca")", lines(try VideoPlan.render(x, s, to: "/o.mp4")) + "\n--\n"
                + lines(VideoPlan.resultFrame(.main, x, s, time: 2)) + "\n--\n" + (try VideoPlan.describe(x, s)))
        }
    }
    var custom = VideoOptions()
    custom.mirror = true; custom.sharpen = true; custom.zoom = 112; custom.brightness = 7; custom.contrast = -12; custom.gamma = 3; custom.trimEnd = 1.3; custom.limit = .s30
    custom.logoEnabled = true; custom.rate = .fps30; custom.cleanMetadata = false; custom.levelSound = true
    custom.voice.level = .custom; custom.voice.denoise = 10; custom.voice.clarity = 20; custom.voice.duck = 30
    custom.film.level = .custom; custom.film.tint = .cold; custom.film.texture = .paper; custom.film.tintAmount = 1; custom.film.vignette = 2; custom.film.textureAmount = 3; custom.film.grain = 4
    var preset35 = custom
    preset35.finish = .light; preset35.sound = .mute
    put("video.beta35.ajustes", lines([VideoOptions(), custom, preset35, many35].map(VideoPlan.adjustments)))
    let rows35 = [1, 4].map { (n: Int) -> VideoReportRow in
        var row = VideoReportRow()
        row.source = "a.mov"; row.output = "video_00\(n).mp4"; row.before = VideoHashes(sha256: "aa", md5: "bb"); row.after = VideoHashes(sha256: "cc", md5: "dd")
        row.applied = VideoReport.applied(drawn, drawn.version(n, index: 0), index: 0)
        return row
    }
    put("video.beta35.relatorio", VideoReport.csv(rows35) + rows35[1].choices)
    let kept35 = try JSONDecoder().decode(VideoOptions.self, from: Data(#"{"moreStarts":[2,5.5],"moreSpeeds":[1.5],"draw":true,"drawCount":3,"seed":"x","title":{"entry":"bounce"},"call":{"entry":"giro"}}"#.utf8))
    put("video.beta35.leitura", lines([numbers(kept35.moreStarts), numbers(kept35.moreSpeeds), "\(kept35.draw)", "\(kept35.drawCount)", kept35.seed, kept35.title.entry.rawValue, kept35.call.entry.rawValue, kept35.versionsText]))

    var texts = [VideoLabels.finishHint, VideoLabels.voiceHint, VideoLabels.voiceOffHint, VideoLabels.duckHint, VideoLabels.filmHint, VideoLabels.letterHint, VideoLabels.openingHint, VideoLabels.paceHint, VideoLabels.entryHint, VideoLabels.versionsHint, VideoLabels.drawHint, VideoLabels.seedHint, VideoLabels.textHint, VideoLabels.textSafeHint, VideoLabels.textTimeHint, VideoLabels.mirrorHint, VideoLabels.zoomHint, VideoLabels.musicHint, VideoLabels.presetHint,
                 VideoLabels.reportHint, VideoLabels.coverHint, VideoLabels.coverImageHint, VideoLabels.endHint, VideoLabels.logoHint, VideoLabels.logoSafeHint, VideoLabels.limitHint,
                 VideoLabels.levelHint, VideoLabels.cleanOnHint, VideoLabels.cleanOffHint, VideoLabels.safeAreaHint]
    texts += VideoMode.allCases.flatMap { [$0.label, $0.hint] }
    texts += VideoFormat.allCases.flatMap { [$0.label, $0.hint] }
    texts += VideoFit.allCases.flatMap { [$0.label, $0.hint] }
    texts += VideoCoverTime.allCases.map(\.label)
    texts += VideoCoverUse.allCases.flatMap { [$0.label, $0.hint] }
    texts += VideoJoin.allCases.map(\.label)
    texts += VideoLimit.allCases.map(\.label)
    texts += VideoLogoPlace.allCases.map(\.label)
    texts += VideoSound.allCases.flatMap { [$0.label, $0.hint] }
    texts += VideoQuality.allCases.flatMap { [$0.label, $0.hint] }
    texts += VideoRate.allCases.map(\.label)
    texts += VideoNaming.allCases.map(\.label)
    texts += VideoFont.allCases.flatMap { [$0.label, $0.file, VideoPlan.n($0.cap), VideoPlan.n($0.pitch)] }
    texts += VideoFilmTexture.allCases.flatMap { [$0.label, $0.file] } + VideoTextTexture.allCases.flatMap { [$0.label, $0.file] }
    texts += VideoTextSlot.allCases.flatMap { [$0.label, $0.hint, $0.tag] }
    texts += VideoTextEntry.allCases.map(\.label)
    put("video.textos", lines(texts))
    func failure(_ change: (inout VideoOptions, inout VideoSources) -> Void) -> String {
        var x = VideoOptions()
        var s = VideoSources()
        s.main = "/m.mp4"
        s.info = vertical
        change(&x, &s)
        do {
            _ = try VideoPlan.plan(x, s)
            return "sem erro"
        } catch { return error.localizedDescription }
    }
    var av1 = vertical
    av1.videoCodec = "av1"
    var problems = [
        failure { x, _ in x.trimStart = 9; x.trimEnd = 9 },
        failure { x, s in x.limit = .s30; s.end = "/f.mp4"; s.endInfo = wide },
        failure { _, s in s.info = VideoInfo() },
        VideoPlan.problem(av1, .edit) ?? "",
    ]
    problems += ["No space left on device", "x: Permission denied", "moov atom not found", "no decoder found for: av1", "No such file or directory", "a\nfalha estranha\n"].map(VideoTools.explain)
    put("video.erros", lines(problems))
    put("video.falta", lines([named { $0.coverEnabled = true }, named { $0.endEnabled = true }, named { $0.logoEnabled = true }, named { $0.sound = .replace },
                               named { $0.call.enabled = true },
                               named { x in x.coverEnabled = true; x.coverFiles = (0..<9).map { "/\($0).png" }; x.title = layer(.title) { $0.texts = ["1", "2", "3", "4", "5", "6"] }; x.cta = layer(.cta) { $0.texts = ["1", "2"] } }].map { $0.missing ?? "" }))
} catch {
    fatalError("paridade do Editor de vídeo: \(error)")
}

// 1.0.0-beta.37: formato de saída do Camuflador (textos, tamanhos e final da pasta)
for size in StorySize.allCases {
    let sizes: [String] = [(1080, 1350), (1920, 1080), (333, 517), (0, 0)].map { (w: Int, h: Int) -> String in
        let r = size.pixels(sourceWidth: w, sourceHeight: h)
        return "\(r.width)x\(r.height)"
    }
    put("camuflador.formato.\(size.rawValue)", lines([size.label, size.hint, size.folderSuffix, sizes.joined(separator: " ")]))
}
put("camuflador.enquadramento", lines(StoryFit.allCases.map { "\($0.label): \($0.hint)" }))
put("camuflador.textos", lines([StoryIntensity.offHint, StoryIntensity.zoomHint, StoryIntensity.zoomOffCustomNote,
                                StoryIntensity.cleanMetadataOnHint, StoryIntensity.cleanMetadataOffHint]))

// sorteio do Camuflador
var cases: [(String, StoryOptions)] = []
for i in StoryIntensity.allCases {
    var o = StoryOptions(); o.intensity = i
    cases.append(("int-\(i.rawValue)", o))
    // 1.0.0-beta.29: com o Zoom ligado
    var z = StoryOptions(); z.intensity = i; z.zoom = true
    cases.append(("zoom-\(i.rawValue)", z))
}
// 1.0.0-beta.29: sem a limpeza de hash e metadados
var keep = StoryOptions(); keep.intensity = .normal; keep.zoom = true; keep.cleanMetadata = false
cases.append(("limpeza-off", keep))
for preset in StoryTexturePreset.allCases {
    for style in StoryLineStyle.allCases {
        var o = StoryOptions(); o.intensity = .normal
        o.selectTexturePreset(preset); o.setLinesEnabled(true); o.lineStyle = style
        o.lineDirection = style == .ink ? .cross : .random
        cases.append(("tex-\(preset.rawValue)-\(style.rawValue)", o))
    }
}
var png = StoryOptions(); png.format = .png; png.intensity = .aggressive; png.mirror = true
cases.append(("png-agressivo", png))
for (name, o) in cases {
    for seed: UInt64 in [1, 42, 123_456_789, 18_446_744_073_709_551_557] {
        for v in [1, 3] {
            let p = StoryParams.sample(o, seed: StoryVersions.seed(seed, version: v))
            let fields: [String] = [
                d(p.cropFraction), d(p.cropShiftX), d(p.cropShiftY), d(p.rotationDegrees), d(p.brightness), d(p.contrast),
                d(p.saturation), d(p.noiseAmplitude), d(p.noiseOffsetX), d(p.noiseOffsetY), p.chromaticChannel?.rawValue ?? "nil",
                "\(p.chromaticDX)", "\(p.chromaticDY)", d(p.grainOpacity), "\(p.grainSoftLight)", d(p.grainOffsetX), d(p.grainOffsetY),
                d(p.sharpenIntensity), d(p.softenRadius), "\(p.mirror)", p.perspective.map(d).joined(separator: ","), d(p.perspectiveMax),
                d(p.temperatureKelvin), d(p.diagonalAmplitude), "\(p.diagonalPeriod)", "\(p.diagonalAnti)", "\(p.diagonalPhase)",
                d(p.vignette), d(p.lineOpacity), "\(p.lineSpacing)", "\(p.lineThickness)", p.lineDirection.rawValue, p.lineBlend.rawValue,
                "\(p.linePhase)", "\(p.linePhase2)", p.lineStyle.rawValue, d(p.lineAngle), d(p.lineIrregularity), "\(p.lineSeed)",
                d(p.jitterLevel), "\(p.jitterSeed)", "\(p.aberrationDX)", "\(p.aberrationDY)", d(p.bloomLevel), d(p.blurAngle),
                "\(p.quality)", "\(p.progressive)", "\(p.chroma444)", p.code, "\(p.hashSeed)",
            ]
            put("params.\(name).\(seed).v\(v)", fields.joined(separator: ";"))
            put("summary.\(name).\(seed).v\(v)", p.summary)
        }
    }
}

let data = try! JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "paridade-mac.json"
try! data.write(to: URL(fileURLWithPath: path))
print("paridade: \(out.count) itens em \(path)")
