import XCTest
import CoreGraphics
import CryptoKit

/// 1.0.0-beta.32: Editor de vídeo. As regras e, com o FFmpeg compilado em Vendor/ffmpeg, vídeos de verdade conferidos quadro a quadro.
/// Os casos são os mesmos de VideoTests.cs (Windows).
final class VideoTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("imp-video-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private var info: VideoInfo {
        var i = VideoInfo()
        i.width = 720; i.height = 1280; i.fps = 30; i.duration = 10; i.videoCodec = "h264"; i.audioIndex = 1; i.audioCodec = "aac"; i.matrix = "bt709"
        return i
    }

    private func options(_ change: (inout VideoOptions) -> Void) -> VideoOptions {
        var o = VideoOptions()
        change(&o)
        return o
    }

    // MARK: regras

    func testReadsProbeWithRotationAndEmbeddedPicture() throws {
        let json = """
        {"streams":[
          {"index":0,"codec_name":"mjpeg","codec_type":"video","width":500,"height":500,"disposition":{"attached_pic":1}},
          {"index":1,"codec_name":"hevc","codec_type":"video","width":1920,"height":1080,"sample_aspect_ratio":"1:1","avg_frame_rate":"30000/1001",
           "duration":"7.5","color_space":"bt2020nc","color_transfer":"arib-std-b67","disposition":{"attached_pic":0},"side_data_list":[{"side_data_type":"Display Matrix","rotation":-90}]},
          {"index":2,"codec_name":"aac","codec_type":"audio"}],
         "format":{"duration":"8.0","size":"1048576"}}
        """
        let i = try XCTUnwrap(VideoInfo.parse(Data(json.utf8)))
        XCTAssertEqual([i.width, i.height, i.videoIndex, i.audioIndex], [1080, 1920, 1, 2])
        XCTAssertEqual(i.duration, 7.5)
        XCTAssertTrue(i.isHDR)
        XCTAssertEqual(VideoPlan.rate(i, .keep).text, "30000/1001")
        XCTAssertEqual(VideoPlan.describe(i), "1080×1920 · 0:08 · 30 fps · 1,0 MB · com som")
        XCTAssertNil(VideoInfo.parse(Data("nada".utf8)))
    }

    func testTimeline() throws {
        var s = VideoSources()
        s.info = info
        s.cover = "c.png"
        let t = try VideoPlan.plan(VideoOptions(), s)
        XCTAssertEqual([t.coverFrames, t.mainFrames, t.totalFrames], [1, 300, 301])
        // o limite só encurta o vídeo principal
        s.info.duration = 40
        s.end = "f.mp4"
        s.endInfo = info
        s.endInfo?.duration = 3
        let limited = try VideoPlan.plan(options { $0.limit = .s15; $0.coverTime = .one; $0.join = .fade }, s)
        XCTAssertTrue(limited.shortened)
        XCTAssertEqual([limited.coverFrames, limited.endFrames, limited.totalFrames], [30, 90, 450])
        s.endInfo?.duration = 20
        XCTAssertThrowsError(try VideoPlan.plan(options { $0.limit = .s15 }, s)) { XCTAssertTrue($0.localizedDescription.contains("limite de 15 s")) }
        XCTAssertThrowsError(try VideoPlan.plan(options { $0.trimStart = 30; $0.trimEnd = 10 }, s)) { XCTAssertTrue($0.localizedDescription.contains("0:40")) }
    }

    func testOptionsSurviveSavingAndUnknownFields() throws {
        let o = options { $0.format = .feed; $0.coverFiles = ["a.png"]; $0.limit = .s30; $0.speed = 1.25; $0.endFile = "f.mp4" }
        XCTAssertEqual(try JSONDecoder().decode(VideoOptions.self, from: JSONEncoder().encode(o)), o)
        let old = try JSONDecoder().decode(VideoOptions.self, from: Data(#"{"format":"square","campoNovo":1,"join":"giro"}"#.utf8))
        XCTAssertEqual(old.format, .square)
        XCTAssertEqual(old.join, .cut)
        XCTAssertTrue(old.cleanMetadata)
    }

    func testNamesAreUnique() {
        var used = Set<String>()
        XCTAssertEqual([VideoNames.unique("a", &used), VideoNames.unique("a", &used), VideoNames.unique("a", &used)], ["a", "a_2", "a_3"])
    }

    // MARK: 1.0.0-beta.33, textos, versões e relatório

    private func layer(_ slot: VideoTextSlot, _ change: (inout VideoTextLayer) -> Void) -> VideoTextLayer {
        var l = VideoTextLayer.standard(slot)
        l.enabled = true
        change(&l)
        return l
    }

    func testVersionsCombineCoversTextsAndMusic() {
        var o = options { $0.coverEnabled = true; $0.coverFiles = ["a.png", "b.png"]; $0.title = layer(.title) { $0.texts = ["Um", "", "Dois"] } }
        XCTAssertEqual(o.versions, 4)
        XCTAssertEqual(o.versionList.map { VideoNames.tail(o, $0) }, ["_capa1_titulo1", "_capa1_titulo2", "_capa2_titulo1", "_capa2_titulo2"])
        XCTAssertEqual(o.versionsText, "4 versões (2 capas × 2 títulos)")
        XCTAssertEqual(o.text(o.versionList[3], .title), "Dois")
        o.mode = .clean
        XCTAssertEqual(o.versions, 1)
        XCTAssertNil(o.text(o.versionList[0], .title))
    }

    func testTooManyVersionsBlockTheBatch() {
        let five = ["1", "2", "3", "4", "5"]
        var o = options { $0.title = layer(.title) { $0.texts = five }; $0.call = layer(.call) { $0.texts = five }; $0.cta = layer(.cta) { $0.texts = ["1", "2"] } }
        XCTAssertNil(o.missing)
        o.sound = .mix
        o.musicFiles = ["a.mp3", "b.mp3"]
        XCTAssertTrue(o.missing?.contains("100 versões") ?? false, o.missing ?? "nil")
        // 1.0.0-beta.35: o sorteio resolve o excesso
        o.draw = true
        XCTAssertNil(o.missing)
        XCTAssertEqual([o.versionList.count, o.combinations], [10, 100])
    }

    // MARK: 1.0.0-beta.35, aberturas, ritmos e sorteio

    func testDrawRepeatsWithTheSameSeedAndShowsEveryOption() {
        let sizes = [3, 4, 2, 3, 1, 1, 2]
        var different = 0
        for i in 0..<40 {
            let picked = VideoDraw.pick(sizes, count: 9, seed: "s\(i)", index: i)
            XCTAssertEqual(picked, VideoDraw.pick(sizes, count: 9, seed: "s\(i)", index: i))
            XCTAssertEqual(Set(picked).count, 9)
            XCTAssertTrue(picked.allSatisfy { (0..<144).contains($0) })
            if picked != VideoDraw.pick(sizes, count: 9, seed: "s\(i)", index: i + 1) { different += 1 }
            var step = 1
            for size in sizes.reversed() {
                let shown = Set(picked.map { $0 / step % size })
                XCTAssertEqual(shown.count, size)
                step *= size
            }
        }
        // cada vídeo da lista tem o seu sorteio
        XCTAssertGreaterThan(different, 35)
        XCTAssertEqual(VideoDraw.pick([2, 3], count: 50, seed: "x", index: 0), Array(0..<6))
        // 2 capas × 2 aberturas × 2 títulos em 4 versões: cada opção sai com todas as outras
        for i in 0..<50 { XCTAssertEqual(VideoDraw.mixed(VideoDraw.pick([2, 2, 1, 2], count: 4, seed: "2026", index: i), [2, 2, 1, 2]), 12) }
        XCTAssertEqual(VideoDraw.newSeed().count, 6)
    }

    func testOpeningsAndPacesBecomeVersions() {
        var o = options { $0.trimStart = 1; $0.moreStarts = [1.2, 4]; $0.speed = 1; $0.moreSpeeds = [1.3] }
        XCTAssertEqual(o.versionsText, "4 versões (2 aberturas × 2 ritmos)")
        XCTAssertEqual(o.versionList.map { VideoNames.tail(o, $0) }, ["_abertura1_ritmo1", "_abertura1_ritmo2", "_abertura2_ritmo1", "_abertura2_ritmo2"])
        let last = o.resolved(o.version(4, index: 0))
        XCTAssertEqual([last.trimStart, last.speed, Double(last.versions)], [4, 1.3, 1])
        XCTAssertEqual([o.trimStart, o.nextStart], [1, 6])
        o.mode = .clean
        XCTAssertEqual(o.versions, 1)
    }

    func testTextsFitTheScreenInEveryFont() throws {
        for font in VideoFont.allCases {
            for (w, h) in [(1080, 1920), (1920, 1080), (1080, 1080), (480, 852)] {
                for text in ["GANHE 100 GIROS GRÁTIS", "Ação só hoje: promoção\ncom bônus de R$ 50 no primeiro depósito", "É!", "Só hoje 🎰🔥"] {
                    let l = layer(.title) { $0.font = font; $0.angle = 8; $0.spacing = 10; $0.gradient = true }
                    let frame = VideoSources.Size(w: w, h: h)
                    let b = try XCTUnwrap(VideoText.draw(text, l, frame: frame, safe: true))
                    let what = "\(font) \(w)×\(h) \(text): \(b.width)×\(b.height)"
                    XCTAssertTrue(b.width <= w && Double(b.height) <= VideoText.area(frame, safe: true).height, what)
                    XCTAssertEqual([b.width % 2, b.height % 2], [0, 0], what)
                    XCTAssertTrue(Double(b.width) > Double(w) * 0.03 && b.height > 20, what)
                }
            }
        }
        XCTAssertNil(try VideoText.draw("  \n ", VideoTextLayer(), frame: .init(w: 1080, h: 1920), safe: true))
    }

    // MARK: vídeos de verdade

    private func path(_ name: String) -> String { dir.appendingPathComponent(name).path }

    private func needsFFmpeg() throws { try XCTSkipUnless(VideoTools.available, "FFmpeg não compilado (scripts/build_ffmpeg.sh)") }

    private func video(_ name: String, _ color: String, _ size: String, _ seconds: Double, sound: Bool, rate: String = "30") async throws -> String {
        var a = ["-v", "error", "-y", "-f", "lavfi", "-i", "color=\(color):s=\(size):r=\(rate):d=\(VideoPlan.n(seconds))"]
        if sound { a += ["-f", "lavfi", "-i", "sine=440:d=\(VideoPlan.n(seconds))"] }
        a += ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p"]
        if sound { a += ["-c:a", "aac"] }
        try await VideoTools.run("ffmpeg", a + ["-metadata", "title=SEGREDO", "-metadata", "comment=SEGREDO", path(name)])
        return path(name)
    }

    private func picture(_ name: String, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, w: Int = 400, h: Int = 400) throws -> String {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        try XCTUnwrap(ImageTools.encode(try XCTUnwrap(ctx.makeImage()), as: .png)).write(to: URL(fileURLWithPath: path(name)))
        return path(name)
    }

    /// Cor de cada quadro, pelo nome.
    private func frames(_ file: String) async throws -> [String] {
        let raw = [UInt8](try await VideoTools.run("ffmpeg", ["-v", "error", "-i", file, "-map", "0:v", "-vf", "scale=1:1:in_color_matrix=bt709,format=rgb24", "-c:v", "rawvideo", "-f", "image2pipe", "pipe:1"]))
        return stride(from: 0, to: raw.count - 2, by: 3).map { i in
            let (r, g, b) = (raw[i], raw[i + 1], raw[i + 2])
            if r > 170, g < 90, b < 90 { return "vermelho" }
            if g > 90, r < 90, b < 90 { return "verde" }
            if b > 170, r < 90, g < 90 { return "azul" }
            return "\(r),\(g),\(b)"
        }
    }

    @discardableResult
    private func render(_ o: VideoOptions, main: String, cover: String? = nil, end: String? = nil, music: String? = nil, texts: [VideoTextPicture] = [], film: String? = nil,
                        to name: String) async throws -> VideoPlan.Timeline {
        var s = VideoSources()
        s.main = main
        s.info = try await VideoTools.probe(main)
        s.cover = cover
        s.coverSize = .init(w: 400, h: 400)
        s.end = end
        if let end { s.endInfo = try await VideoTools.probe(end) }
        s.music = music
        s.texts = texts
        s.film = film
        try await VideoTools.run("ffmpeg", VideoPlan.render(o, s, to: path(name)))
        return try VideoPlan.plan(o, s)
    }

    func testCoverMainAndEndAreExact() async throws {
        try needsFFmpeg()
        for (rate, join) in [("30", VideoJoin.cut), ("30000/1001", .fade), ("25", .black)] {
            let main = try await video("m.mp4", "green", "360x640", 2, sound: true, rate: rate)
            let end = try await video("e.mp4", "blue", "640x360", 1.5, sound: true, rate: rate)
            let t = try await render(options { $0.join = join; $0.fit = .cover }, main: main, cover: try picture("c.png", 1, 0, 0), end: end, to: "o.mp4")
            let f = try await frames(path("o.mp4"))
            XCTAssertEqual(f.count, t.totalFrames, "\(join)")
            XCTAssertEqual([f[0], f[1], f[t.bodyFrames - 20], f[f.count - 1]], ["vermelho", "verde", "verde", "azul"], "\(join)")
            let i = try await VideoTools.probe(path("o.mp4"))
            XCTAssertEqual([i.width, i.height], [1080, 1920])
            XCTAssertTrue(i.hasAudio)
            XCTAssertEqual(i.duration, t.duration, accuracy: 0.05)
        }
    }

    func testMetadataIsRemovedOrKept() async throws {
        try needsFFmpeg()
        func has(_ file: String, _ word: String) throws -> Bool { try Data(contentsOf: URL(fileURLWithPath: file)).range(of: Data(word.utf8)) != nil }
        let main = try await video("m.mp4", "green", "360x640", 1, sound: true)
        XCTAssertTrue(try has(main, "SEGREDO"))
        try await render(VideoOptions(), main: main, to: "limpo.mp4")
        for word in ["SEGREDO", "Lavf", "x264"] { XCTAssertFalse(try has(path("limpo.mp4"), word), word) }
        try await render(options { $0.cleanMetadata = false }, main: main, to: "mantido.mp4")
        XCTAssertTrue(try has(path("mantido.mp4"), "SEGREDO"))
    }

    func testCleanModeKeepsEveryFrameAndChangesTheHash() async throws {
        try needsFFmpeg()
        let main = try await video("m.mp4", "green", "360x640", 2, sound: true)
        try await VideoTools.run("ffmpeg", VideoPlan.clean(try await VideoTools.probe(main), input: main, to: path("c.mp4")))
        func pictures(_ f: String) async throws -> Data { try await VideoTools.run("ffmpeg", ["-v", "error", "-i", f, "-map", "0:v", "-f", "framemd5", "pipe:1"]) }
        let before = try await pictures(main), after = try await pictures(path("c.mp4"))
        XCTAssertEqual(before, after)
        XCTAssertNotEqual(SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: main))), SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: path("c.mp4")))))
    }

    func testSoundFollowsTheChoice() async throws {
        try needsFFmpeg()
        let silent = try await video("m.mp4", "green", "360x640", 1, sound: false)
        let loud = try await video("e.mp4", "blue", "360x640", 1, sound: true)
        try await render(VideoOptions(), main: silent, to: "a.mp4")
        try await render(VideoOptions(), main: silent, end: loud, to: "b.mp4")
        try await render(options { $0.sound = .mute }, main: loud, end: loud, to: "c.mp4")
        try await render(options { $0.sound = .mix; $0.musicFiles = [loud]; $0.levelSound = true; $0.speed = 0.5 }, main: loud, music: loud, to: "d.mp4")
        var sound: [Bool] = []
        for name in ["a.mp4", "b.mp4", "c.mp4", "d.mp4"] { sound.append(try await VideoTools.probe(path(name)).hasAudio) }
        XCTAssertEqual(sound, [false, true, false, true])
        let slow = try await VideoTools.probe(path("d.mp4"))
        XCTAssertEqual(slow.duration, 2, accuracy: 0.05)
    }

    func testPreviewFramesComeOutInAllMoments() async throws {
        try needsFFmpeg()
        var s = VideoSources()
        s.main = try await video("m.mp4", "green", "640x360", 2, sound: false)
        s.info = try await VideoTools.probe(s.main)
        s.cover = try picture("c.png", 1, 0, 0)
        s.coverSize = .init(w: 400, h: 400)
        s.end = try picture("f.png", 0, 0, 1, w: 300, h: 600)
        s.endSize = .init(w: 300, h: 600)
        s.logo = try picture("l.png", 1, 0, 0, w: 200, h: 100)
        for fit in VideoFit.allCases {
            for moment in VideoMoment.allCases {
                let o = options { $0.logoEnabled = true; $0.brightness = 10; $0.sharpen = true; $0.fit = fit }
                let png = try await VideoTools.run("ffmpeg", VideoPlan.resultFrame(moment, o, s, time: 1))
                let image = try XCTUnwrap(ImageTools.cgImage(from: png))
                XCTAssertEqual([image.width, image.height], [540, 960])
            }
        }
        try await VideoTools.run("ffmpeg", VideoPlan.coverImage(VideoOptions(), s, to: path("capa.jpg")))
        XCTAssertEqual(ImageTools.pixelSize(of: URL(fileURLWithPath: path("capa.jpg"))), CGSize(width: 1080, height: 1920))
    }

    /// Cor de um ponto em cada quadro.
    private func point(_ name: String, _ x: Int, _ y: Int) async throws -> [String] {
        let raw = [UInt8](try await VideoTools.run("ffmpeg", ["-v", "error", "-i", path(name), "-map", "0:v", "-vf", "crop=16:16:\(x):\(y),scale=1:1:in_color_matrix=bt709,format=rgb24",
                                                               "-c:v", "rawvideo", "-f", "image2pipe", "pipe:1"]))
        return stride(from: 0, to: raw.count - 2, by: 3).map { i in
            let (r, g, b) = (raw[i], raw[i + 1], raw[i + 2])
            return r > 170 && g < 90 && b < 90 ? "vermelho" : g > 90 && r < 90 && b < 90 ? "verde" : b > 170 && r < 90 && g < 90 ? "azul" : "\(r),\(g),\(b)"
        }
    }

    func testTextShowsOnlyInItsTimeAndPlace() async throws {
        try needsFFmpeg()
        let main = try await video("m.mp4", "green", "360x640", 4, sound: false)
        for fade in [false, true] {
            let l = layer(.call) { $0.texts = ["x"]; $0.start = 1; $0.seconds = 1.5; $0.fade = fade; $0.position = 50 }
            let shown = VideoTextPicture(path: try picture("t.png", 1, 0, 0, w: 300, h: 200), size: .init(w: 300, h: 200), layer: l, slot: .call)
            try await render(VideoOptions(), main: main, texts: [shown], to: "o.mp4")
            let middle = try await point("o.mp4", 540, 750)
            XCTAssertEqual(middle.count, 120)
            guard middle.count == 120 else { return }
            XCTAssertEqual([middle[15], middle[50], middle[80], middle[119]], ["verde", "vermelho", "verde", "verde"], "suave: \(fade)")
            let below = try await point("o.mp4", 540, 1200)
            XCTAssertEqual(Set(below), ["verde"])
        }
    }

    func testZoomAndMirrorChangeTheMainVideo() async throws {
        try needsFFmpeg()
        try await VideoTools.run("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", "color=red:s=360x640:r=30:d=0.5", "-f", "lavfi", "-i", "color=blue:s=180x640:r=30:d=0.5",
                                            "-filter_complex", "[0:v][1:v]overlay=180:0", "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", path("m.mp4")])
        try await render(VideoOptions(), main: path("m.mp4"), to: "a.mp4")
        try await render(options { $0.mirror = true; $0.zoom = 130 }, main: path("m.mp4"), to: "b.mp4")
        for (name, expected) in [("a.mp4", ["vermelho", "azul"]), ("b.mp4", ["azul", "vermelho"])] {
            let left = try await point(name, 200, 900), right = try await point(name, 860, 900)
            XCTAssertEqual([left[5], right[5]], expected, name)
        }
    }

    // MARK: 1.0.0-beta.35, vídeos de verdade

    func testEachVersionStartsAndRunsAsChosen() async throws {
        try needsFFmpeg()
        try await VideoTools.run("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", "color=red:s=360x640:r=30:d=1", "-f", "lavfi", "-i", "color=blue:s=360x640:r=30:d=1",
                                            "-filter_complex", "[0:v][1:v]concat=n=2:v=1:a=0", "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", path("m.mp4")])
        let o = options { $0.moreStarts = [1.5]; $0.moreSpeeds = [2] }
        var made: [String] = []
        for v in o.versionList {
            try await render(o.resolved(v), main: path("m.mp4"), to: "o.mp4")
            let f = try await frames(path("o.mp4"))
            made.append("\(f.count) \(f.first ?? "") \(f.last ?? "")")
        }
        XCTAssertEqual(made, ["60 vermelho azul", "30 vermelho azul", "15 azul azul", "8 azul azul"])
    }

    func testAnimatedTextArrivesAndStaysStill() async throws {
        try needsFFmpeg()
        let main = try await video("m.mp4", "green", "360x640", 4, sound: false)
        // (entrada, ponto por onde o texto só passa)
        for (entry, x, y) in [(VideoTextEntry.slide, 100, 750), (.bounce, 540, 630)] {
            let l = layer(.call) { $0.texts = ["x"]; $0.start = 1; $0.entry = entry; $0.position = 50 }
            let shown = VideoTextPicture(path: try picture("t.png", 1, 0, 0, w: 300, h: 200), size: .init(w: 300, h: 200), layer: l, slot: .call)
            try await render(VideoOptions(), main: main, texts: [shown], to: "o.mp4")
            let middle = try await point("o.mp4", 540, 750), way = try await point("o.mp4", x, y)
            XCTAssertEqual([middle.count, way.count], [120, 120])
            guard middle.count == 120, way.count == 120 else { return }
            XCTAssertEqual(Set(middle[..<30]), ["verde"], "\(entry)")
            XCTAssertEqual(Set(middle[57...]), ["vermelho"], "\(entry)")
            XCTAssertTrue(way[30..<56].contains("vermelho"), "\(entry)")
            XCTAssertEqual(Set(way[57...]), ["verde"], "\(entry)")
        }
    }

    func testOddSizesAndSilentVideosWork() async throws {
        try needsFFmpeg()
        for (w, h, sound) in [(607, 1079, false), (853, 481, true)] {
            var a = ["-v", "error", "-y", "-f", "lavfi", "-i", "color=green:s=\(w)x\(h):r=30:d=0.5,format=yuv444p"]
            if sound { a += ["-f", "lavfi", "-i", "sine=440:d=0.5", "-c:a", "aac"] }
            try await VideoTools.run("ffmpeg", a + ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv444p", path("m.mp4")])
            let info = try await VideoTools.probe(path("m.mp4"))
            XCTAssertEqual([info.width, info.height], [w, h])
            XCTAssertEqual(info.hasAudio, sound)
            for format in [VideoFormat.original, .story] {
                for fit in VideoFit.allCases {
                    let o = options { $0.format = format; $0.fit = fit; $0.zoom = 113 }
                    try await render(o, main: path("m.mp4"), to: "o.mp4")
                    let r = try await VideoTools.probe(path("o.mp4"))
                    let size = VideoPlan.size(o, info)
                    XCTAssertEqual([r.width % 2, r.height % 2, r.width, r.height], [0, 0, size.w, size.h])
                    XCTAssertEqual(r.hasAudio, sound)
                    XCTAssertEqual(r.duration, 0.5, accuracy: 0.05)
                }
            }
        }
    }

    // MARK: 1.0.0-beta.34, voz, filme e textura das letras

    /// Vídeo com um som feito aqui: `sound` recebe o segundo e devolve a amostra.
    private func videoWith(_ name: String, _ seconds: Double, _ sound: (Double) -> Double) async throws -> String {
        let n = Int(seconds * 48000)
        var wav = Data("RIFF".utf8)
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        put(Int32(36 + n * 2)); wav += Data("WAVEfmt ".utf8); put(Int32(16)); put(Int16(1)); put(Int16(1)); put(Int32(48000)); put(Int32(96000)); put(Int16(2)); put(Int16(16))
        wav += Data("data".utf8); put(Int32(n * 2))
        for i in 0..<n { put(Int16((min(max(sound(Double(i) / 48000), -1), 1) * 32767).rounded())) }
        try wav.write(to: URL(fileURLWithPath: path(name + ".wav")))
        try await VideoTools.run("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", "color=green:s=360x640:r=30:d=\(VideoPlan.n(seconds))", "-i", path(name + ".wav"),
                                            "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-c:a", "aac", path(name)])
        return path(name)
    }

    private func samples(_ name: String) async throws -> [Int] {
        let raw = [UInt8](try await VideoTools.run("ffmpeg", ["-v", "error", "-i", path(name), "-map", "0:a", "-c:a", "pcm_s16le", "-ac", "1", "-ar", "48000", "-f", "wav", "pipe:1"]))
        let mark = Array("data".utf8)
        let at = try XCTUnwrap((0..<raw.count - 8).first { Array(raw[$0..<$0 + 4]) == mark }) + 8
        return stride(from: at, to: raw.count - 1, by: 2).map { Int(Int16(bitPattern: UInt16(raw[$0]) | UInt16(raw[$0 + 1]) << 8)) }
    }

    /// Volume de um trecho, em dB. Com `hz`, só o daquele tom.
    private func level(_ x: [Int], _ from: Double, _ to: Double, hz: Double = 0) -> Double {
        var re = 0.0, im = 0.0, sum = 0.0
        let a = Int(from * 48000), b = min(Int(to * 48000), x.count)
        for i in a..<b {
            let v = Double(x[i]) / 32768, w = 2 * Double.pi * hz * Double(i) / 48000
            sum += v * v
            re += v * cos(w)
            im += v * sin(w)
        }
        let n = Double(b - a)
        return 20 * log10((hz > 0 ? (re * re + im * im).squareRoot() * 2 : (sum * n).squareRoot()) / n + 1e-9)
    }

    private func talk(_ t: Double) -> Double {
        var v = 0.0
        for k in 1...12 { v += sin(2 * Double.pi * 140 * Double(k) * t) / Double(k) }
        return 0.12 * v
    }

    func testVoiceLosesHissAndStaysInSync() async throws {
        try needsFFmpeg()
        var seed: UInt64 = 7
        func dice() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 40) / Double(1 << 24)
        }
        let main = try await videoWith("m.mp4", 5) { ($0 >= 2 && $0 < 3.5 ? talk($0) : 0) + (dice() - 0.5) * 0.02 }
        try await render(VideoOptions(), main: main, to: "a.mp4")
        let before = try await samples("a.mp4")
        func first(_ x: [Int]) -> Int { x.indices.first { $0 >= 60000 && abs(x[$0]) > 2600 } ?? -99999 }
        for strength in [VideoLevel.light, .intense] {
            try await render(options { $0.voice.level = strength }, main: main, to: "b.mp4")
            let after = try await samples("b.mp4")
            let hiss = level(before, 0.8, 1.8) - level(after, 0.8, 1.8), voice = level(after, 2.3, 3.3) - level(before, 2.3, 3.3)
            XCTAssertGreaterThan(hiss, 5, "\(strength)")
            XCTAssertTrue((-3...8).contains(voice), "\(strength): \(voice)")
            // a fala começa no mesmo instante
            XCTAssertLessThanOrEqual(abs(first(after) - first(before)), 360, "\(strength)")
            XCTAssertLessThanOrEqual(abs(after.count - before.count), 2100, "\(strength)")
        }
    }

    func testMusicGoesDownWhileSomeoneTalks() async throws {
        try needsFFmpeg()
        let main = try await videoWith("m.mp4", 6) { $0 < 2.5 ? talk($0) : 0 }
        let music = try await videoWith("t.mp4", 3) { 0.3 * sin(2 * Double.pi * 3000 * $0) }
        var drops: [Double] = []
        for strength in [VideoLevel.off, .light, .intense] {
            try await render(options { $0.sound = .mix; $0.musicFiles = [music]; $0.voice.level = strength }, main: main, music: music, to: "o.mp4")
            let x = try await samples("o.mp4")
            drops.append(level(x, 4, 5, hz: 3000) - level(x, 1, 2, hz: 3000))
        }
        XCTAssertTrue(abs(drops[0]) < 1 && drops[1] > 3 && drops[2] > drops[1] + 2, "\(drops)")
    }

    func testFilmLookIsVisibleAndAlwaysTheSame() async throws {
        try needsFFmpeg()
        let main = try await video("m.mp4", "gray", "360x640", 0.5, sound: false)
        func made(_ change: (inout VideoFilm) -> Void) async throws -> [UInt8] {
            var o = VideoOptions()
            change(&o.film)
            let texture = try o.film.usedTexture.map { try XCTUnwrap(VideoTextures.url($0.file)).path }
            try await render(o, main: main, film: texture, to: "o.mp4")
            return [UInt8](try await VideoTools.run("ffmpeg", ["-v", "error", "-i", path("o.mp4"), "-map", "0:v", "-vf", "scale=270:480:flags=neighbor:in_color_matrix=bt709,format=rgb24",
                                                               "-c:v", "rawvideo", "-f", "image2pipe", "pipe:1"]))
        }
        // os quadros que chegam ao compressor (a x264 pode variar um pouco quando bate no teto de bitrate)
        func frames(_ change: (inout VideoFilm) -> Void) async throws -> String {
            var o = VideoOptions()
            change(&o.film)
            var s = VideoSources()
            s.main = main
            s.info = try await VideoTools.probe(main)
            s.film = o.film.usedTexture.flatMap { VideoTextures.url($0.file)?.path }
            let a = try VideoPlan.render(o, s, to: path("o.mp4"))
            let end = try XCTUnwrap(a.firstIndex(of: "-filter_complex")) + 2
            try await VideoTools.run("ffmpeg", Array(a[..<end]) + ["-map", "[v]", "-f", "framemd5", path("o.txt")])
            return try String(contentsOfFile: path("o.txt"), encoding: .utf8)
        }
        func mean(_ x: [UInt8], _ channel: Int) -> Double {
            var sum = 0
            for i in stride(from: channel, to: x.count, by: 3) { sum += Int(x[i]) }
            return Double(sum) / Double(x.count / 3)
        }
        let clean = try await made { _ in }
        for texture in VideoFilmTexture.allCases {
            for strength in [VideoLevel.light, .intense] {
                let x = try await made { $0.level = strength; $0.texture = texture }
                XCTAssertEqual(x.count, clean.count)
                guard x.count == clean.count else { return }
                // muda à vista: vários níveis por pixel, em média
                var change = 0
                for i in x.indices { change += abs(Int(x[i]) - Int(clean[i])) }
                XCTAssertGreaterThan(Double(change) / Double(x.count), 6, "\(texture) \(strength)")
                XCTAssertGreaterThan(mean(x, 0), mean(x, 2) + 8, "quente puxa para o vermelho")
                // nada é sorteado: repetir dá os mesmos quadros
                if strength == .light {
                    let once = try await frames { $0.level = strength; $0.texture = texture }
                    let again = try await frames { $0.level = strength; $0.texture = texture }
                    XCTAssertTrue(once.contains("0,") && once == again, "o mesmo vídeo saiu diferente")
                }
            }
        }
        let mono = try await made { $0.level = .moderate; $0.tint = .mono; $0.texture = .none }
        XCTAssertEqual(mean(mono, 0), mean(mono, 2), accuracy: 2)
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let ctx = try XCTUnwrap(CGContext(data: &out, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.flush()
        return out
    }

    func testLetterTextureChangesOnlyTheLetters() throws {
        for texture in VideoTextTexture.allCases {
            var l = layer(.title) { $0.color = RGBColor(r: 0.9, g: 0.7, b: 0.2); $0.stroke = 0; $0.shadow = false }
            let plain = try XCTUnwrap(VideoText.draw("GANHE\nÇÃO", l, frame: .init(w: 1080, h: 1920), safe: true))
            l.texture = texture
            l.textureLevel = .intense
            let made = try XCTUnwrap(VideoText.draw("GANHE\nÇÃO", l, frame: .init(w: 1080, h: 1920), safe: true))
            XCTAssertEqual([plain.width, plain.height], [made.width, made.height])
            guard plain.width == made.width, plain.height == made.height else { return }
            let a = try pixels(plain), b = try pixels(made)
            var changed = 0, inside = 0, leaked = 0
            for i in stride(from: 0, to: a.count, by: 12) {
                if a[i + 3] == 0 { leaked += b[i + 3] > 0 ? 1 : 0; continue }
                if a[i + 3] < 255 { continue }
                inside += 1
                if (0..<3).reduce(0, { $0 + abs(Int(a[i + $1]) - Int(b[i + $1])) }) > 24 { changed += 1 }
            }
            XCTAssertEqual(leaked, 0, "\(texture)")
            XCTAssertTrue(inside > 1000 && Double(changed) > Double(inside) * 0.4, "\(texture): \(changed) de \(inside)")
        }
    }

    func testReportReadsHashesAndLeftovers() async throws {
        try Data("abc".utf8).write(to: URL(fileURLWithPath: path("abc.txt")))
        XCTAssertEqual(try VideoReport.hashes(path("abc.txt")),
                       VideoHashes(sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", md5: "900150983cd24fb0d6963f7d28e17f72"))
        try needsFFmpeg()
        let main = try await video("m.mp4", "green", "360x640", 1, sound: true)
        try await render(VideoOptions(), main: main, to: "limpo.mp4")
        try await VideoTools.run("ffmpeg", VideoPlan.clean(try await VideoTools.probe(main), input: main, to: path("so.mp4")))
        try await render(options { $0.cleanMetadata = false }, main: main, to: "mantido.mp4")
        let original = try await VideoReport.check(main), kept = try await VideoReport.check(path("mantido.mp4"))
        XCTAssertTrue(original.contains("title") && kept.contains("title"), "\(original) \(kept)")
        for name in ["limpo.mp4", "so.mp4"] {
            let left = try await VideoReport.check(path(name))
            XCTAssertEqual(left, [], name)
        }
    }

    func testCancelledOrBrokenVideoLeavesNothingBehind() async throws {
        try needsFFmpeg()
        var s = VideoSources()
        s.main = try await video("m.mp4", "green", "720x1280", 20, sound: true)
        s.info = try await VideoTools.probe(s.main)
        let out = dir.appendingPathComponent("saida", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let sources = s
        let task = Task { try await VideoTools.write(out.appendingPathComponent("x.mp4"), duration: 20) { try VideoPlan.render(VideoOptions(), sources, to: $0) } }
        try await Task.sleep(nanoseconds: 500_000_000)
        task.cancel()
        let result = await task.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
        try Data("isto não é um vídeo".utf8).write(to: URL(fileURLWithPath: path("ruim.mp4")))
        do {
            _ = try await VideoTools.probe(path("ruim.mp4"))
            XCTFail("leu um arquivo que não é vídeo")
        } catch { XCTAssertTrue(error.localizedDescription.contains("corrompido"), error.localizedDescription) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), [])
    }
}
