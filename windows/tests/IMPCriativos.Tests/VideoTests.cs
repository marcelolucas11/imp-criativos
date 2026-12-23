using System.Security.Cryptography;
using System.Text;
using IMPCriativos.Core.Storage;
using IMPCriativos.Core.Story;
using IMPCriativos.Core.Video;
using SkiaSharp;
using Xunit;

namespace IMPCriativos.Tests;

/// <summary>1.0.0-beta.32: regras do Editor de vídeo que não precisam do FFmpeg.</summary>
public class VideoPlanTests
{
    internal static readonly VideoInfo Info = new()
    {
        Width = 720, Height = 1280, Fps = 30, Duration = 10, VideoIndex = 0, VideoCodec = "h264", AudioIndex = 1, AudioCodec = "aac", Matrix = "bt709",
    };

    [Fact]
    public void ReadsProbeWithRotationAndEmbeddedPicture()
    {
        const string json = """
        {"streams":[
          {"index":0,"codec_name":"mjpeg","codec_type":"video","width":500,"height":500,"disposition":{"attached_pic":1}},
          {"index":1,"codec_name":"hevc","codec_type":"video","width":1920,"height":1080,"sample_aspect_ratio":"1:1","avg_frame_rate":"30000/1001",
           "duration":"7.5","color_space":"bt2020nc","color_transfer":"arib-std-b67","disposition":{"attached_pic":0},"side_data_list":[{"side_data_type":"Display Matrix","rotation":-90}]},
          {"index":2,"codec_name":"aac","codec_type":"audio"}],
         "format":{"duration":"8.0","size":"1048576"}}
        """;
        var i = VideoInfo.Parse(json)!;
        Assert.Equal((1080, 1920, 1, 2), (i.Width, i.Height, i.VideoIndex, i.AudioIndex));
        Assert.Equal(7.5, i.Duration);
        Assert.True(i.IsHdr);
        Assert.Equal("30000/1001", VideoPlan.Rate(i, VideoRate.Keep).Text);
        Assert.Equal("1080×1920 · 0:08 · 30 fps · 1,0 MB · com som", VideoPlan.Describe(i));
        Assert.Null(VideoInfo.Parse("nada"));
    }

    [Fact]
    public void CoverOfOneFrameAddsExactlyOneFrame()
    {
        var t = VideoPlan.Plan(new VideoOptions(), new VideoSources { Info = Info, Cover = "c.png" });
        Assert.Equal((1, 300, 301), (t.CoverFrames, t.MainFrames, t.TotalFrames));
    }

    [Fact]
    public void LimitShortensOnlyTheMainVideo()
    {
        var o = new VideoOptions { Limit = VideoLimit.S15, CoverTime = VideoCoverTime.One, Join = VideoJoin.Fade };
        var end = Info with { Duration = 3 };
        var t = VideoPlan.Plan(o, new VideoSources { Info = Info with { Duration = 40 }, Cover = "c.png", End = "f.mp4", EndInfo = end });
        Assert.True(t.Shortened);
        Assert.Equal((30, 90, 450), (t.CoverFrames, t.EndFrames, t.TotalFrames));
        var e = Assert.Throws<VideoFailure>(() => VideoPlan.Plan(o, new VideoSources { Info = Info, End = "f.mp4", EndInfo = Info with { Duration = 20 } }));
        Assert.Contains("limite de 15 s", e.Message);
    }

    [Fact]
    public void TrimBiggerThanVideoIsRefused() =>
        Assert.Contains("0:10", Assert.Throws<VideoFailure>(() => VideoPlan.Plan(new VideoOptions { TrimStart = 6, TrimEnd = 6 }, new VideoSources { Info = Info })).Message);

    [Fact]
    public void CleanModeCopiesWithoutEncoding()
    {
        var a = VideoPlan.Clean(Info, "a.mp4", "b.mp4");
        Assert.Contains("copy", a);
        Assert.DoesNotContain("libx264", a);
        Assert.Equal("mp4", VideoPlan.CleanContainer(Info).Ext);
        Assert.Equal("webm", VideoPlan.CleanContainer(Info with { VideoCodec = "vp9", AudioCodec = "opus" }).Ext);
        Assert.Equal("mov", VideoPlan.CleanContainer(Info with { VideoCodec = "prores", AudioCodec = "pcm_s16le" }).Ext);
        Assert.Contains("AV1", VideoPlan.Problem(Info with { VideoCodec = "av1" }, VideoMode.Edit));
        Assert.Null(VideoPlan.Problem(Info with { VideoCodec = "av1" }, VideoMode.Clean));
    }

    [Fact]
    public void NamesAreSafeAndUnique()
    {
        var o = new VideoOptions { Prefix = " Cassino Promoção " };
        Assert.Equal("cassino_promocao_007", VideoNames.Base(7, 20, o, "x"));
        Assert.Equal("cassino_promocao_007_capa2", VideoNames.Base(7, 20, o, "x", "_capa2"));
        o.Naming = VideoNaming.Original;
        Assert.Equal("meu_video_final", VideoNames.Base(1, 1, o, "Meu vídeo (final)"));
        o.Prefix = "";
        o.Naming = VideoNaming.Sequential;
        Assert.Equal("video_001", VideoNames.Base(1, 1, o, "x"));
        var used = new HashSet<string>();
        Assert.Equal(new[] { "a", "a_2", "a_3" }, new[] { VideoNames.Unique("a", used), VideoNames.Unique("a", used), VideoNames.Unique("a", used) });
    }

    [Fact]
    public void OptionsSurviveSavingAndUnknownFields()
    {
        var o = new VideoOptions { Format = VideoFormat.Feed, CoverFiles = new() { "a.png" }, Limit = VideoLimit.S30, Speed = 1.25 };
        Assert.Equal(o, o.Clone());
        var old = Core.Util.Json.Deserialize<VideoOptions>("""{"format":"square","campoNovo":1}""")!;
        Assert.Equal(VideoFormat.Square, old.Format);
        Assert.True(old.CleanMetadata);
        Assert.Equal("video", old.Prefix);
    }

    [Fact]
    public void MissingFilesBlockTheBatch()
    {
        var o = new VideoOptions();
        Assert.Null(o.Missing);
        o.CoverEnabled = true;
        Assert.Contains("capa", o.Missing);
        o.CoverFiles.Add("a.png");
        o.Sound = VideoSound.Mix;
        Assert.Contains("trilha", o.Missing);
        o.Mode = VideoMode.Clean;
        Assert.Null(o.Missing);
    }

    // 1.0.0-beta.33

    internal static VideoTextLayer Layer(VideoTextSlot slot, Action<VideoTextLayer> change)
    {
        var l = VideoTextLayer.Standard(slot);
        l.Enabled = true;
        change(l);
        return l;
    }

    [Fact]
    public void VersionsCombineCoversTextsAndMusic()
    {
        var o = new VideoOptions { CoverEnabled = true, CoverFiles = new() { "a.png", "b.png" }, Title = Layer(VideoTextSlot.Title, l => l.Texts = new() { "Um", "", "Dois" }) };
        Assert.Equal(4, o.Versions);
        Assert.Equal(new[] { "_capa1_titulo1", "_capa1_titulo2", "_capa2_titulo1", "_capa2_titulo2" }, o.VersionList.Select(v => VideoNames.Tail(o, v)));
        Assert.Equal("4 versões (2 capas × 2 títulos)", o.VersionsText);
        Assert.Equal("Dois", o.TextFor(o.VersionList[3], VideoTextSlot.Title));
        o.Mode = VideoMode.Clean;
        Assert.Equal(1, o.Versions);
        Assert.Null(o.TextFor(o.VersionList[0], VideoTextSlot.Title));
    }

    [Fact]
    public void TooManyVersionsBlockTheBatch()
    {
        var five = new List<string> { "1", "2", "3", "4", "5" };
        var o = new VideoOptions { Title = Layer(VideoTextSlot.Title, l => l.Texts = five), Call = Layer(VideoTextSlot.Call, l => l.Texts = five), Cta = Layer(VideoTextSlot.Cta, l => l.Texts = new() { "1", "2" }) };
        Assert.Null(o.Missing);
        o.Sound = VideoSound.Mix;
        o.MusicFiles = new() { "a.mp3", "b.mp3" };
        Assert.Contains("100 versões", o.Missing);
    }

    [Fact]
    public void TextsFitTheScreenInEveryFont()
    {
        foreach (var font in VideoLabels.All<VideoFont>())
        foreach (var frame in new[] { (1080, 1920), (1920, 1080), (1080, 1080), (480, 852) })
        foreach (var text in new[] { "GANHE 100 GIROS GRÁTIS", "Ação só hoje: promoção\ncom bônus de R$ 50 no primeiro depósito", "É!" })
        {
            var l = Layer(VideoTextSlot.Title, x => { x.Font = font; x.Angle = 8; x.Spacing = 10; x.Gradient = true; });
            using var b = VideoText.Draw(text, l, frame, safe: true);
            Assert.NotNull(b);
            Assert.True(b!.Width <= frame.Item1 && b.Height <= VideoText.Area(frame, true).Height, $"{font} {frame} {text}: {b.Width}×{b.Height}");
            Assert.Equal((0, 0), (b.Width % 2, b.Height % 2));
            // tem letra de verdade, não só um quadradinho
            Assert.True(b.Width > frame.Item1 * 0.03 && b.Height > 20, $"{font} {frame} {text}: {b.Width}×{b.Height}");
        }
        Assert.Null(VideoText.Draw("  \n ", new VideoTextLayer(), (1080, 1920), true));
    }

    [Fact]
    public void ReadsProgressLines()
    {
        Assert.Equal(1.5, VideoTools.Seconds("out_time_us=1500000"));
        Assert.Null(VideoTools.Seconds("out_time_us=N/A"));
        Assert.Null(VideoTools.Seconds("frame=10"));
    }
}

/// <summary>Monta vídeos de verdade com o FFmpeg do app e confere quadro a quadro. Sem a variável IMP_FFMPEG_DIR, não roda.</summary>
public class VideoRenderTests : IDisposable
{
    private readonly string _dir = Directory.CreateTempSubdirectory("imp-video-").FullName;
    private static bool Ready => VideoTools.Available;
    public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

    private string F(string name) => Path.Combine(_dir, name);

    private async Task<string> Video(string name, string color, string size, double seconds, bool sound, string rate = "30")
    {
        var s = VideoPlan.N(seconds);
        var a = new List<string> { "-v", "error", "-y", "-f", "lavfi", "-i", $"color={color}:s={size}:r={rate}:d={s}" };
        if (sound) a.AddRange(new[] { "-f", "lavfi", "-i", $"sine=440:d={s}" });
        a.AddRange(new[] { "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p" });
        if (sound) a.AddRange(new[] { "-c:a", "aac" });
        a.AddRange(new[] { "-metadata", "title=SEGREDO", "-metadata", "comment=SEGREDO", F(name) });
        await VideoTools.Run("ffmpeg", a);
        return F(name);
    }

    private string Picture(string name, SKColor color, int w = 400, int h = 400)
    {
        using var b = new SKBitmap(w, h);
        b.Erase(color);
        File.WriteAllBytes(F(name), IMPCriativos.Core.Imaging.ImageTools.EncodePng(b)!);
        return F(name);
    }

    /// <summary>Cor média de cada quadro (R, G, B).</summary>
    private static async Task<List<(int R, int G, int B)>> Frames(string file)
    {
        var raw = await VideoTools.Run("ffmpeg", new[] { "-v", "error", "-i", file, "-map", "0:v", "-vf", "scale=1:1:in_color_matrix=bt709,format=rgb24", "-c:v", "rawvideo", "-f", "image2pipe", "pipe:1" });
        return Enumerable.Range(0, raw.Length / 3).Select(i => ((int)raw[i * 3], (int)raw[i * 3 + 1], (int)raw[i * 3 + 2])).ToList();
    }

    private static string Main((int R, int G, int B) c) => c.R > 170 && c.G < 90 && c.B < 90 ? "vermelho" : c.G > 90 && c.R < 90 && c.B < 90 ? "verde" : c.B > 170 && c.R < 90 && c.G < 90 ? "azul" : $"{c}";

    private static async Task<(VideoSources S, VideoPlan.Timeline T, string Out)> Render(VideoOptions o, VideoSources s, string output)
    {
        s = s with { Info = await VideoTools.Probe(s.Main), EndInfo = s.End != null ? await VideoTools.Probe(s.End) : null, CoverSize = (400, 400) };
        await VideoTools.Run("ffmpeg", VideoPlan.Render(o, s, output));
        return (s, VideoPlan.Plan(o, s), output);
    }

    [Theory]
    [InlineData("30", VideoJoin.Cut)]
    [InlineData("30000/1001", VideoJoin.Fade)]
    [InlineData("25", VideoJoin.Black)]
    public async Task CoverMainAndEndAreExact(string rate, VideoJoin join)
    {
        if (!Ready) return;
        var main = await Video("m.mp4", "green", "360x640", 2, true, rate);
        var end = await Video("e.mp4", "blue", "640x360", 1.5, true, rate);
        var o = new VideoOptions { Join = join, Fit = VideoFit.Cover };
        var (_, t, output) = await Render(o, new VideoSources { Main = main, Cover = Picture("c.png", SKColors.Red), End = end }, F("o.mp4"));
        var frames = await Frames(output);
        Assert.Equal(t.TotalFrames, frames.Count);
        Assert.Equal("vermelho", Main(frames[0]));
        Assert.Equal("verde", Main(frames[1]));
        Assert.Equal("azul", Main(frames[^1]));
        Assert.Equal("verde", Main(frames[t.BodyFrames - 20]));
        var info = await VideoTools.Probe(output);
        Assert.Equal((1080, 1920, true), (info.Width, info.Height, info.HasAudio));
        Assert.InRange(info.Duration, t.Duration - 0.05, t.Duration + 0.05);
    }

    [Fact]
    public async Task MetadataIsRemovedOrKept()
    {
        if (!Ready) return;
        var main = await Video("m.mp4", "green", "360x640", 1, true);
        static string Raw(string f) => Encoding.Latin1.GetString(File.ReadAllBytes(f));
        Assert.Contains("SEGREDO", Raw(main));
        await Render(new VideoOptions(), new VideoSources { Main = main }, F("limpo.mp4"));
        var clean = Raw(F("limpo.mp4"));
        Assert.DoesNotContain("SEGREDO", clean);
        Assert.DoesNotContain("Lavf", clean);
        Assert.DoesNotContain("x264", clean);
        await Render(new VideoOptions { CleanMetadata = false }, new VideoSources { Main = main }, F("mantido.mp4"));
        Assert.Contains("SEGREDO", Raw(F("mantido.mp4")));
    }

    [Fact]
    public async Task CleanModeKeepsEveryFrameAndChangesTheHash()
    {
        if (!Ready) return;
        var main = await Video("m.mp4", "green", "360x640", 2, true);
        await VideoTools.Run("ffmpeg", VideoPlan.Clean(await VideoTools.Probe(main), main, F("c.mp4")));
        async Task<string> Pictures(string f) => Encoding.UTF8.GetString(await VideoTools.Run("ffmpeg", new[] { "-v", "error", "-i", f, "-map", "0:v", "-f", "framemd5", "pipe:1" }));
        Assert.Equal(await Pictures(main), await Pictures(F("c.mp4")));
        Assert.NotEqual(SHA256.HashData(File.ReadAllBytes(main)), SHA256.HashData(File.ReadAllBytes(F("c.mp4"))));
        Assert.DoesNotContain("SEGREDO", Encoding.Latin1.GetString(File.ReadAllBytes(F("c.mp4"))));
    }

    [Fact]
    public async Task SoundFollowsTheChoice()
    {
        if (!Ready) return;
        var silent = await Video("m.mp4", "green", "360x640", 1, false);
        var end = await Video("e.mp4", "blue", "360x640", 1, true);
        await Render(new VideoOptions(), new VideoSources { Main = silent }, F("a.mp4"));
        Assert.False((await VideoTools.Probe(F("a.mp4"))).HasAudio);
        await Render(new VideoOptions(), new VideoSources { Main = silent, End = end }, F("b.mp4"));
        Assert.True((await VideoTools.Probe(F("b.mp4"))).HasAudio);
        await Render(new VideoOptions { Sound = VideoSound.Mute }, new VideoSources { Main = end, End = end }, F("c.mp4"));
        Assert.False((await VideoTools.Probe(F("c.mp4"))).HasAudio);
        await Render(new VideoOptions { Sound = VideoSound.Mix, MusicFiles = new() { end }, LevelSound = true, Speed = 0.5 }, new VideoSources { Main = end, Music = end }, F("d.mp4"));
        var d = await VideoTools.Probe(F("d.mp4"));
        Assert.True(d.HasAudio);
        Assert.InRange(d.Duration, 1.95, 2.05);
    }

    [Fact]
    public async Task PreviewFramesComeOutInAllMoments()
    {
        if (!Ready) return;
        var main = await Video("m.mp4", "green", "640x360", 2, false);
        var s = new VideoSources
        {
            Main = main, Info = await VideoTools.Probe(main), Cover = Picture("c.png", SKColors.Red), CoverSize = (400, 400),
            End = Picture("f.png", SKColors.Blue, 300, 600), EndSize = (300, 600), Logo = Picture("l.png", SKColors.Red, 200, 100),
        };
        var o = new VideoOptions { LogoEnabled = true, Brightness = 10, Sharpen = true };
        foreach (var fit in VideoLabels.All<VideoFit>())
        foreach (var moment in VideoLabels.All<VideoMoment>())
        {
            o.Fit = fit;
            using var b = SKBitmap.Decode(await VideoTools.Run("ffmpeg", VideoPlan.ResultFrame(moment, o, s, 1)));
            Assert.Equal((540, 960), (b.Width, b.Height));
            // logo em cima, à direita, dentro da área segura
            if (moment == VideoMoment.Main) Assert.True(b.GetPixel(460, 150).Red > 180, $"{fit}: {b.GetPixel(460, 150)}");
        }
        await VideoTools.Run("ffmpeg", VideoPlan.CoverImage(o, s, F("capa.jpg")));
        using var jpg = SKBitmap.Decode(F("capa.jpg"));
        Assert.Equal((1080, 1920), (jpg.Width, jpg.Height));
    }

    /// <summary>Cor de um ponto em cada quadro.</summary>
    private static async Task<List<string>> Point(string file, int x, int y)
    {
        var raw = await VideoTools.Run("ffmpeg", new[] { "-v", "error", "-i", file, "-map", "0:v", "-vf", $"crop=16:16:{x}:{y},scale=1:1:in_color_matrix=bt709,format=rgb24", "-c:v", "rawvideo", "-f", "image2pipe", "pipe:1" });
        return Enumerable.Range(0, raw.Length / 3).Select(i => Main((raw[i * 3], raw[i * 3 + 1], raw[i * 3 + 2]))).ToList();
    }

    [Fact]
    public async Task TextShowsOnlyInItsTimeAndPlace()
    {
        if (!Ready) return;
        var main = await Video("m.mp4", "green", "360x640", 4, false);
        foreach (var fade in new[] { false, true })
        {
            var layer = VideoPlanTests.Layer(VideoTextSlot.Call, l => { l.Texts = new() { "x" }; l.Start = 1; l.Seconds = 1.5; l.Fade = fade; l.Position = 50; });
            var s = new VideoSources { Main = main, Texts = new() { new() { Path = Picture("t.png", SKColors.Red, 300, 200), Size = (300, 200), Layer = layer, Slot = VideoTextSlot.Call } } };
            await Render(new VideoOptions(), s, F("o.mp4"));
            var middle = await Point(F("o.mp4"), 540, 750);
            Assert.Equal(120, middle.Count);
            Assert.Equal(new[] { "verde", "vermelho", "verde", "verde" }, new[] { middle[15], middle[50], middle[80], middle[119] });
            Assert.All(await Point(F("o.mp4"), 540, 1200), c => Assert.Equal("verde", c));
        }
    }

    [Fact]
    public async Task ZoomAndMirrorChangeTheMainVideo()
    {
        if (!Ready) return;
        await VideoTools.Run("ffmpeg", new[]
        {
            "-v", "error", "-y", "-f", "lavfi", "-i", "color=red:s=360x640:r=30:d=0.5", "-f", "lavfi", "-i", "color=blue:s=180x640:r=30:d=0.5", "-filter_complex", "[0:v][1:v]overlay=180:0",
            "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", F("m.mp4"),
        });
        await Render(new VideoOptions(), new VideoSources { Main = F("m.mp4") }, F("a.mp4"));
        await Render(new VideoOptions { Mirror = true, Zoom = 130 }, new VideoSources { Main = F("m.mp4") }, F("b.mp4"));
        Assert.Equal(("vermelho", "azul"), ((await Point(F("a.mp4"), 200, 900))[5], (await Point(F("a.mp4"), 860, 900))[5]));
        Assert.Equal(("azul", "vermelho"), ((await Point(F("b.mp4"), 200, 900))[5], (await Point(F("b.mp4"), 860, 900))[5]));
    }

    [Fact]
    public async Task ReportReadsHashesAndLeftovers()
    {
        File.WriteAllText(F("abc.txt"), "abc");
        var h = await VideoReport.Hashes(F("abc.txt"));
        Assert.Equal(("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "900150983cd24fb0d6963f7d28e17f72"), (h.Sha256, h.Md5));
        if (!Ready) return;
        var main = await Video("m.mp4", "green", "360x640", 1, true);
        Assert.Contains("title", await VideoReport.Check(main));
        await Render(new VideoOptions(), new VideoSources { Main = main }, F("limpo.mp4"));
        Assert.Empty(await VideoReport.Check(F("limpo.mp4")));
        await VideoTools.Run("ffmpeg", VideoPlan.Clean(await VideoTools.Probe(main), main, F("so.mp4")));
        Assert.Empty(await VideoReport.Check(F("so.mp4")));
        await Render(new VideoOptions { CleanMetadata = false }, new VideoSources { Main = main }, F("mantido.mp4"));
        Assert.Contains("title", await VideoReport.Check(F("mantido.mp4")));
    }

    [Fact]
    public async Task CancelledOrBrokenVideoLeavesNothingBehind()
    {
        if (!Ready) return;
        var main = await Video("m.mp4", "green", "720x1280", 20, true);
        var s = new VideoSources { Main = main, Info = await VideoTools.Probe(main) };
        Directory.CreateDirectory(F("saida"));
        using var cts = new CancellationTokenSource(700);
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => VideoTools.Write(F("saida/x.mp4"), t => VideoPlan.Render(new VideoOptions(), s, t), 20, null, cts.Token));
        File.WriteAllText(F("ruim.mp4"), "isto não é um vídeo");
        var e = await Assert.ThrowsAsync<VideoFailure>(() => VideoTools.Probe(F("ruim.mp4")));
        Assert.Contains("corrompido", e.Message);
        Assert.Empty(Directory.GetFileSystemEntries(F("saida")));
    }
}
