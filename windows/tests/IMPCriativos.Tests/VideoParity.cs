using IMPCriativos.Core.Story;
using IMPCriativos.Core.Util;
using IMPCriativos.Core.Video;

namespace IMPCriativos.Tests;

/// <summary>1.0.0-beta.32: os mesmos casos do Editor de vídeo de scripts/paridade/main.swift (argumentos do FFmpeg, textos, nomes e avisos).</summary>
public static class VideoParity
{
    private static string Raw<T>(T v) where T : struct, Enum => TolerantEnumConverterFactory.RawValue(v);

    public static void Fill(Dictionary<string, string> o)
    {
        var vertical = new VideoInfo { Width = 720, Height = 1280, Fps = 29.98, Duration = 12.34, VideoIndex = 0, VideoCodec = "h264", AudioIndex = 1, AudioCodec = "aac", Matrix = "bt709", Bytes = 9_876_543 };
        var wide = new VideoInfo { Width = 1920, Height = 1080, Fps = 23.976, Duration = 40, VideoIndex = 1, VideoCodec = "hevc", Matrix = "bt2020nc", Transfer = "arib-std-b67", Bytes = 123_456_789 };
        var small = new VideoInfo { Width = 426, Height = 240, Fps = 12.5, Duration = 7.77, VideoIndex = 0, VideoCodec = "vp9", AudioIndex = 1, AudioCodec = "opus" };
        var infos = new (string Name, VideoInfo Info)[] { ("vertical", vertical), ("largo", wide), ("pequeno", small) };
        var full = new VideoOptions
        {
            CoverEnabled = true, CoverFiles = new() { "/c1.png", "/c2.png" }, EndEnabled = true, EndFile = "/f.mp4", LogoEnabled = true, LogoFile = "/l.png",
            Sound = VideoSound.Mix, MusicFiles = new() { "/t.mp3" }, LevelSound = true, Brightness = 7, Contrast = -12, Saturation = 5, Sharpen = true, TrimStart = 0.7,
            TrimEnd = 1.3, Speed = 1.15,
        };
        foreach (var (name, info) in infos)
        {
            var s = new VideoSources { Main = "/m.mp4", Info = info, Cover = "/c1.png", CoverSize = (1200, 1500), End = "/f.mp4", EndInfo = vertical with { Duration = 3.21 }, Logo = "/l.png", Music = "/t.mp3" };
            foreach (var format in VideoLabels.All<VideoFormat>())
            foreach (var fit in VideoLabels.All<VideoFit>())
            foreach (var join in VideoLabels.All<VideoJoin>())
            {
                var x = full.Clone();
                x.Format = format;
                x.Fit = fit;
                x.Join = join;
                x.BackColor = new RGBColor(0.2, 0.4, 1);
                x.CoverTime = join == VideoJoin.Fade ? VideoCoverTime.One : VideoCoverTime.Frame;
                var key = $"{name}.{Raw(format)}.{Raw(fit)}.{Raw(join)}";
                o[$"video.args.{key}"] = string.Join("\n", VideoPlan.Render(x, s, "/o.mp4"));
                o[$"video.resumo.{key}"] = VideoPlan.Describe(x, s) + "\n" + string.Join("\n", VideoPlan.Notes(x, s));
            }
            foreach (var place in VideoLabels.All<VideoLogoPlace>())
            {
                var x = new VideoOptions { LogoEnabled = true, LogoPlace = place, LogoSafe = place != VideoLogoPlace.Top, LogoOpacity = 55, LogoSize = 33 };
                o[$"video.logo.{name}.{Raw(place)}"] = string.Join("\n", VideoPlan.ResultFrame(VideoMoment.Main, x, s, 1.5));
            }
            foreach (var sound in VideoLabels.All<VideoSound>())
            foreach (var quality in VideoLabels.All<VideoQuality>())
            {
                var x = new VideoOptions { Sound = sound, Quality = quality, CleanMetadata = quality != VideoQuality.High, Limit = VideoLimit.S15, Rate = quality == VideoQuality.Light ? VideoRate.Fps30 : VideoRate.Keep };
                var plain = new VideoSources { Main = "/m.mp4", Info = info, Music = "/t.mp3", End = quality == VideoQuality.High ? "/e.png" : null, EndSize = (800, 600) };
                o[$"video.som.{name}.{Raw(sound)}.{Raw(quality)}"] = string.Join("\n", VideoPlan.Render(x, plain, "/o.mp4", preview: quality == VideoQuality.Standard));
            }
            o[$"video.limpar.{name}"] = string.Join("\n", VideoPlan.Clean(info, "/m.mp4", "/o"));
            o[$"video.origem.{name}"] = string.Join("\n", VideoPlan.SourceFrame(info, "/m.mp4", 100, 240));
            o[$"video.quadros.{name}"] = string.Join("\n", VideoPlan.ResultFrame(VideoMoment.Cover, full, s, 0)) + "\n--\n" + string.Join("\n", VideoPlan.ResultFrame(VideoMoment.End, full, s, 0.5));
            o[$"video.capa.{name}"] = string.Join("\n", VideoPlan.CoverImage(full, s, "/o.jpg"));
            o[$"video.dados.{name}"] = VideoPlan.Describe(info) + "\n" + VideoPlan.Describe(new VideoOptions { Mode = VideoMode.Clean }, s);
        }
        o["video.nomes"] = string.Join("\n", new[]
        {
            VideoNames.Base(7, 20, new VideoOptions { Prefix = " Promoção de Verão! " }, "x"), VideoNames.Base(7, 2000, new VideoOptions { Prefix = "" }, "x", "_capa3"),
            VideoNames.Base(1, 1, new VideoOptions { Naming = VideoNaming.Original }, "Vídeo (final) 02", "_capa2"), VideoNames.Base(1, 1, new VideoOptions { Naming = VideoNaming.Original }, "日本"),
        });
        Beta33(o, infos, full);
        var texts = new List<string>
        {
            VideoLabels.TextHint, VideoLabels.TextSafeHint, VideoLabels.TextTimeHint, VideoLabels.MirrorHint, VideoLabels.ZoomHint, VideoLabels.MusicHint, VideoLabels.PresetHint, VideoLabels.ReportHint,
            VideoLabels.CoverHint, VideoLabels.CoverImageHint, VideoLabels.EndHint, VideoLabels.LogoHint, VideoLabels.LogoSafeHint, VideoLabels.LimitHint,
            VideoLabels.LevelHint, VideoLabels.CleanOnHint, VideoLabels.CleanOffHint, VideoLabels.SafeAreaHint,
        };
        texts.AddRange(VideoLabels.All<VideoMode>().SelectMany(v => new[] { v.Label(), v.Hint() }));
        texts.AddRange(VideoLabels.All<VideoFormat>().SelectMany(v => new[] { v.Label(), v.Hint() }));
        texts.AddRange(VideoLabels.All<VideoFit>().SelectMany(v => new[] { v.Label(), v.Hint() }));
        texts.AddRange(VideoLabels.All<VideoCoverTime>().Select(v => v.Label()));
        texts.AddRange(VideoLabels.All<VideoCoverUse>().SelectMany(v => new[] { v.Label(), v.Hint() }));
        texts.AddRange(VideoLabels.All<VideoJoin>().Select(v => v.Label()));
        texts.AddRange(VideoLabels.All<VideoLimit>().Select(v => v.Label()));
        texts.AddRange(VideoLabels.All<VideoLogoPlace>().Select(v => v.Label()));
        texts.AddRange(VideoLabels.All<VideoSound>().SelectMany(v => new[] { v.Label(), v.Hint() }));
        texts.AddRange(VideoLabels.All<VideoQuality>().SelectMany(v => new[] { v.Label(), v.Hint() }));
        texts.AddRange(VideoLabels.All<VideoRate>().Select(v => v.Label()));
        texts.AddRange(VideoLabels.All<VideoNaming>().Select(v => v.Label()));
        texts.AddRange(VideoLabels.All<VideoFont>().SelectMany(v => new[] { v.Label(), v.File(), VideoPlan.N(v.Cap()), VideoPlan.N(v.Pitch()) }));
        texts.AddRange(VideoLabels.All<VideoTextSlot>().SelectMany(v => new[] { v.Label(), v.Hint(), v.Tag() }));
        o["video.textos"] = string.Join("\n", texts);
        var problems = new List<string>();
        void Fails(Action a) { try { a(); problems.Add("sem erro"); } catch (VideoFailure e) { problems.Add(e.Message); } }
        var one = new VideoSources { Main = "/m.mp4", Info = vertical };
        Fails(() => VideoPlan.Plan(new VideoOptions { TrimStart = 9, TrimEnd = 9 }, one));
        Fails(() => VideoPlan.Plan(new VideoOptions { Limit = VideoLimit.S30 }, one with { End = "/f.mp4", EndInfo = wide }));
        Fails(() => VideoPlan.Plan(new VideoOptions(), one with { Info = new VideoInfo() }));
        problems.Add(VideoPlan.Problem(vertical with { VideoCodec = "av1" }, VideoMode.Edit) ?? "");
        problems.AddRange(new[] { "No space left on device", "x: Permission denied", "moov atom not found", "no decoder found for: av1", "No such file or directory", "a\nfalha estranha\n" }.Select(VideoTools.Explain));
        o["video.erros"] = string.Join("\n", problems);
        problems.Clear();
        foreach (var x in new[] { new VideoOptions { CoverEnabled = true }, new VideoOptions { EndEnabled = true }, new VideoOptions { LogoEnabled = true }, new VideoOptions { Sound = VideoSound.Replace },
            new VideoOptions { Call = Layer(VideoTextSlot.Call, l => l.Texts = new() { "" }) },
            new VideoOptions
            {
                CoverEnabled = true, CoverFiles = Enumerable.Range(0, 9).Select(i => $"/{i}.png").ToList(), Title = Layer(VideoTextSlot.Title, l => l.Texts = new() { "1", "2", "3", "4", "5", "6" }),
                Cta = Layer(VideoTextSlot.Cta, l => l.Texts = new() { "1", "2" }),
            } })
            problems.Add(x.Missing ?? "");
        o["video.falta"] = string.Join("\n", problems);
    }

    private static VideoTextLayer Layer(VideoTextSlot slot, Action<VideoTextLayer> change)
    {
        var l = VideoTextLayer.Standard(slot);
        l.Enabled = true;
        change(l);
        return l;
    }

    /// <summary>1.0.0-beta.33: textos na tela, versões, zoom, espelho, tons médios, presets e relatório.</summary>
    private static void Beta33(Dictionary<string, string> o, (string Name, VideoInfo Info)[] infos, VideoOptions full)
    {
        static string Lines(IEnumerable<string> a) => string.Join("\n", a);
        var title = Layer(VideoTextSlot.Title, l => l.Texts = new() { "GANHE", " ", "JOGUE\nJÁ" });
        var call = Layer(VideoTextSlot.Call, l => { l.Texts = new() { "Só hoje" }; l.Start = 1.5; l.Seconds = 2; l.Fade = true; l.Position = 37; });
        var cta = Layer(VideoTextSlot.Cta, l => { l.Texts = new() { "Entrar" }; l.Start = 5; l.Fade = true; });
        var late = Layer(VideoTextSlot.Cta, l => { l.Texts = new() { "Entrar" }; l.Start = 29; });
        foreach (var (name, info) in infos)
        foreach (var format in VideoLabels.All<VideoFormat>())
        {
            var x = new VideoOptions
            {
                Format = format, Fit = format == VideoFormat.Square ? VideoFit.Cover : VideoFit.BlurFit, TextSafe = format != VideoFormat.Feed, Zoom = 118, Mirror = format != VideoFormat.Wide,
                Gamma = format == VideoFormat.Story ? 0 : -9, Speed = 1.3, Title = title, Call = call, Cta = cta,
            };
            var s = new VideoSources
            {
                Main = "/m.mp4", Info = info, Logo = format == VideoFormat.Wide ? "/l.png" : null,
                Texts = new()
                {
                    new() { Path = "/t1.png", Size = (901, 233), Layer = title, Slot = VideoTextSlot.Title }, new() { Path = "/t2.png", Size = (500, 80), Layer = call, Slot = VideoTextSlot.Call },
                    new() { Path = "/t3.png", Size = (333, 90), Layer = format == VideoFormat.Square ? late : cta, Slot = VideoTextSlot.Cta },
                },
            };
            o[$"video.textos.{name}.{Raw(format)}"] = Lines(VideoPlan.Render(x, s, "/o.mp4", preview: format == VideoFormat.Feed)) + "\n--\n" + Lines(VideoPlan.ResultFrame(VideoMoment.Main, x, s, 1.6))
                + "\n--\n" + Lines(VideoPlan.ResultFrame(VideoMoment.Main, x, s, 4)) + "\n--\n" + VideoPlan.Describe(x, s) + "\n" + Lines(VideoPlan.Notes(x, s));
        }
        var many = new VideoOptions
        {
            CoverEnabled = true, CoverFiles = new() { "/a.png", "/b.png" }, Title = title, Call = call, Cta = Layer(VideoTextSlot.Cta, l => l.Texts = new() { "A", "B" }), Sound = VideoSound.Mix,
            MusicFiles = new() { "/1.mp3", "/2.mp3", "/3.mp3" },
        };
        o["video.versoes"] = many.VersionsText + "\n" + Lines(many.VersionList.Select(v => string.Join("|", VideoNames.Tail(many, v), VideoNames.CoverTail(many, v), many.VersionLabel(v),
            many.CoverFor(v, 3) ?? "", many.TextFor(v, VideoTextSlot.Title) ?? "", many.TextFor(v, VideoTextSlot.Cta) ?? "", many.MusicFor(v) ?? "")));
        var paired = many.Clone();
        paired.CoverUse = VideoCoverUse.Paired;
        paired.Sound = VideoSound.Keep;
        paired.Title.Enabled = false;
        o["video.versoes.ordem"] = paired.VersionsText + "\n" + Lines(paired.VersionList.Select(v => VideoNames.Tail(paired, v) + "|" + (paired.CoverFor(v, 3) ?? "")));
        const string sentence = "Uma frase comprida para quebrar em várias linhas\n\ne umapalavramuitocompridaquenaocabe";
        foreach (var font in VideoLabels.All<VideoFont>())
        foreach (var (w, h) in new[] { (1080, 1920), (1920, 1080), (600, 480) })
        {
            var l = new VideoTextLayer { Font = font, Size = 14, Box = font == VideoFont.Fun, Stroke = 8, Angle = font == VideoFont.Hand ? 12 : -4 };
            var m = VideoText.Fit(sentence, l, (w, h), font != VideoFont.Tall, (t, size) => t.Length * size * 0.5);
            o[$"video.quebra.{Raw(font)}.{w}"] = Lines(m.Lines) + "\n" + string.Join(" ", new[] { m.Size, m.Width, m.Height, m.PadX, m.PadY }.Select(VideoPlan.N));
        }
        const string probe = """{"format":{"tags":{"major_brand":"isom","creation_time":"2026-01-01","COMMENT":"x","encoder":"Lavf"}},"streams":[{"codec_type":"video","tags":{"language":"por","handler_name":"VideoHandler","vendor_id":"[0][0][0][0]"}},{"codec_type":"audio","tags":{"language":"und","handler_name":"Core Media Audio"}},{"codec_type":"data"}],"chapters":[{"id":1}]}""";
        var good = new VideoReportRow { Source = "a;b \"c\".mov", Output = "video_001.mp4", Before = new("aa", "bb"), After = new("cc", "dd") };
        var kept = good with { Cleaned = false };
        var bad = good with { Leftovers = VideoReport.Leftovers(probe) };
        var broken = good with { Problem = "sumiu" };
        o["video.relatorio"] = Lines(new[]
        {
            Lines(bad.Leftovers), Lines(VideoReport.Leftovers("x")), VideoReport.Csv(new[] { good, kept, bad, broken }), VideoReport.Summary(Array.Empty<VideoReportRow>()), VideoReport.Summary(new[] { good }),
            VideoReport.Summary(new[] { good, good }), VideoReport.Summary(new[] { kept, kept }), VideoReport.Summary(new[] { good, bad, broken }),
        });
        var stored = full.Clone();
        var gone = VideoPresets.ForgetMissing(stored, p => p is "/c2.png" or "/l.png");
        var one = VideoPresets.Save(Array.Empty<VideoPreset>(), "  Cliente A ", full);
        var two = VideoPresets.Save(VideoPresets.Save(one, "B", full), "cliente a", many);
        var crowd = Enumerable.Range(0, 30).Select(i => new VideoPreset { Name = $"p{i}" }).ToList();
        o["video.presets"] = Lines(new[]
        {
            string.Join(",", gone), string.Join(",", stored.CoverFiles), stored.EndFile ?? "-", stored.LogoFile ?? "-", string.Join(",", stored.MusicFiles), string.Join(",", two.Select(p => p.Name)),
            string.Join(",", VideoPresets.Remove(two, "CLIENTE A").Select(p => p.Name)), VideoPresets.Problem(Array.Empty<VideoPreset>(), "  ") ?? "", VideoPresets.Problem(crowd, "novo") ?? "",
            VideoPresets.Problem(crowd, "P3") ?? "pode",
        });
        var old = Json.Deserialize<VideoOptions>("""{"sound":"mix","musicFile":"/velha.mp3","title":{"enabled":true,"texts":["Oi"],"font":"hand"}}""")!;
        o["video.leitura"] = Lines(new[] { string.Join(",", old.Musics), string.Join(",", old.Written(VideoTextSlot.Title)), Raw(old.Title.Font), VideoPlan.N(old.Title.Size), old.TextSafe ? "true" : "false", VideoPlan.N(old.Zoom) });
    }
}
