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
            Sound = VideoSound.Mix, MusicFile = "/t.mp3", LevelSound = true, Brightness = 7, Contrast = -12, Saturation = 5, Sharpen = true, TrimStart = 0.7,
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
            VideoNames.Base(7, 20, new VideoOptions { Prefix = " Promoção de Verão! " }, "x", null), VideoNames.Base(7, 2000, new VideoOptions { Prefix = "" }, "x", 3),
            VideoNames.Base(1, 1, new VideoOptions { Naming = VideoNaming.Original }, "Vídeo (final) 02", 2), VideoNames.Base(1, 1, new VideoOptions { Naming = VideoNaming.Original }, "日本", null),
        });
        var texts = new List<string>
        {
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
        foreach (var x in new[] { new VideoOptions { CoverEnabled = true }, new VideoOptions { EndEnabled = true }, new VideoOptions { LogoEnabled = true }, new VideoOptions { Sound = VideoSound.Replace } })
            problems.Add(x.Missing ?? "");
        o["video.falta"] = string.Join("\n", problems);
    }
}
