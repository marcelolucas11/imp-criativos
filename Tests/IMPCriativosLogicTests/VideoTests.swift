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
    private func render(_ o: VideoOptions, main: String, cover: String? = nil, end: String? = nil, music: String? = nil, to name: String) async throws -> VideoPlan.Timeline {
        var s = VideoSources()
        s.main = main
        s.info = try await VideoTools.probe(main)
        s.cover = cover
        s.coverSize = .init(w: 400, h: 400)
        s.end = end
        if let end { s.endInfo = try await VideoTools.probe(end) }
        s.music = music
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
        try await render(options { $0.sound = .mix; $0.levelSound = true; $0.speed = 0.5 }, main: loud, music: loud, to: "d.mp4")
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
