using System.Text.Json;
using System.Text.Json.Serialization;
using IMPCriativos.Core.Story;
using IMPCriativos.Core.Util;

namespace IMPCriativos.Core.Video;

// 1.0.0-beta.32: opções do Editor de vídeo. Os textos e valores são os mesmos de VideoOptions.swift (Mac), conferidos na paridade.

public enum VideoMode { Edit, Clean }
public enum VideoFormat { Story, Feed, Square, Wide, Original }
public enum VideoFit { Cover, BlurFit, Solid }
public enum VideoCoverTime { Frame, Half, One, Two }
public enum VideoCoverUse { All, Paired }
public enum VideoJoin { Cut, Fade, Black }
public enum VideoLimit { None, S15, S30, S60, S90 }
public enum VideoLogoPlace { TopLeft, Top, TopRight, Center, BottomLeft, Bottom, BottomRight }
public enum VideoSound { Keep, Mute, Replace, Mix }
public enum VideoQuality { Light, Standard, High }
public enum VideoRate { Keep, Fps30 }
public enum VideoNaming { Sequential, Original }

public static class VideoLabels
{
    public static T[] All<T>() where T : struct, Enum => Enum.GetValues<T>();

    public static string Label(this VideoMode v) => v == VideoMode.Edit ? "Editar" : "Só limpar";

    public static string Hint(this VideoMode v) => v == VideoMode.Edit
        ? "Aplica as opções abaixo e grava um vídeo novo em MP4 (H.264 e AAC), o formato que a Meta recomenda."
        : "Tira os metadados e troca o hash sem recodificar: leva um instante e não perde qualidade. Imagem, som e duração ficam iguais.";

    public static string Label(this VideoFormat v) => v switch
    {
        VideoFormat.Story => "9:16",
        VideoFormat.Feed => "4:5",
        VideoFormat.Square => "1:1",
        VideoFormat.Wide => "16:9",
        _ => "Original",
    };

    public static string Hint(this VideoFormat v) => v switch
    {
        VideoFormat.Story => "1080×1920, para Stories e Reels.",
        VideoFormat.Feed => "1080×1350, para o Feed.",
        VideoFormat.Square => "1080×1080, para o Feed e o Marketplace.",
        VideoFormat.Wide => "1920×1080, para vídeos na horizontal.",
        _ => "Mantém a proporção de cada vídeo, com até 1920 px no lado maior.",
    };

    public static string Label(this VideoFit v) => v switch
    {
        VideoFit.Cover => "Preencher",
        VideoFit.BlurFit => "Fundo desfocado",
        _ => "Cor sólida",
    };

    public static string Hint(this VideoFit v) => v switch
    {
        VideoFit.Cover => "Preenche o quadro todo e corta o que sobrar pelo centro (pode cortar texto nas bordas).",
        VideoFit.BlurFit => "Mantém o vídeo inteiro no centro e preenche o resto com uma cópia ampliada e desfocada dele.",
        _ => "Mantém o vídeo inteiro no centro sobre uma cor de fundo.",
    };

    public static string Label(this VideoCoverTime v) => v switch
    {
        VideoCoverTime.Frame => "1 quadro",
        VideoCoverTime.Half => "0,5 s",
        VideoCoverTime.One => "1 s",
        _ => "2 s",
    };

    public static string Label(this VideoCoverUse v) => v == VideoCoverUse.All ? "Todas em cada vídeo" : "Uma por vídeo, na ordem";

    public static string Hint(this VideoCoverUse v) => v == VideoCoverUse.All
        ? "Cada vídeo sai em uma versão por capa, para testar qual abertura funciona melhor."
        : "A primeira capa vai no primeiro vídeo, a segunda no segundo e assim por diante. Se acabarem, recomeça.";

    public static string Label(this VideoJoin v) => v switch
    {
        VideoJoin.Cut => "Corte seco",
        VideoJoin.Fade => "Dissolver",
        _ => "Pelo preto",
    };

    public static string Label(this VideoLimit v) => v switch
    {
        VideoLimit.S15 => "15 s",
        VideoLimit.S30 => "30 s",
        VideoLimit.S60 => "60 s",
        VideoLimit.S90 => "90 s",
        _ => "Sem limite",
    };

    public static double? Seconds(this VideoLimit v) => v switch
    {
        VideoLimit.S15 => 15,
        VideoLimit.S30 => 30,
        VideoLimit.S60 => 60,
        VideoLimit.S90 => 90,
        _ => null,
    };

    public static string Label(this VideoLogoPlace v) => v switch
    {
        VideoLogoPlace.TopLeft => "Em cima, à esquerda",
        VideoLogoPlace.Top => "Em cima, no centro",
        VideoLogoPlace.TopRight => "Em cima, à direita",
        VideoLogoPlace.Center => "No centro",
        VideoLogoPlace.BottomLeft => "Embaixo, à esquerda",
        VideoLogoPlace.Bottom => "Embaixo, no centro",
        _ => "Embaixo, à direita",
    };

    public static string Label(this VideoSound v) => v switch
    {
        VideoSound.Keep => "Original",
        VideoSound.Mute => "Sem som",
        VideoSound.Replace => "Trocar por trilha",
        _ => "Somar trilha",
    };

    public static string Hint(this VideoSound v) => v switch
    {
        VideoSound.Keep => "Mantém o som de cada vídeo.",
        VideoSound.Mute => "O arquivo sai sem nenhum som, inclusive no vídeo final.",
        VideoSound.Replace => "Tira o som do vídeo e põe a trilha no lugar. O vídeo final mantém o som dele.",
        _ => "Põe a trilha por baixo do som do vídeo. O vídeo final mantém o som dele.",
    };

    public static string Label(this VideoQuality v) => v switch
    {
        VideoQuality.Light => "Leve",
        VideoQuality.Standard => "Padrão",
        _ => "Máxima",
    };

    public static string Hint(this VideoQuality v) => v switch
    {
        VideoQuality.Light => "Arquivo menor, para mandar pelo WhatsApp ou subir com internet lenta.",
        VideoQuality.Standard => "Boa para anúncios: sem diferença visível e com tamanho moderado.",
        _ => "Para guardar ou editar de novo depois. O arquivo fica bem maior.",
    };

    public static string Label(this VideoRate v) => v == VideoRate.Keep ? "Original" : "30";

    public static string Label(this VideoNaming v) => v == VideoNaming.Sequential ? "Sequencial (video_001)" : "Nome do arquivo original";

    public const string CoverHint = "Entra antes do vídeo, como primeiro frame. É o quadro que o Instagram mostra como capa quando nenhuma outra é escolhida.";
    public const string CoverImageHint = "Para enviar como miniatura no Gerenciador de Anúncios.";
    public const string EndHint = "Um vídeo ou uma imagem que entra depois de cada criativo. O som do vídeo final é mantido.";
    public const string LogoHint = "Imagem com fundo transparente (PNG), como o seu logo ou o selo 18+. Aparece no vídeo principal, não na capa nem no final.";
    public const string LogoSafeHint = "Longe dos botões e do texto da Meta: 14% em cima, 35% embaixo e 6% nos lados.";
    public const string LimitHint = "Encurta o fim do vídeo principal quando passa do limite. A capa e o vídeo final ficam inteiros.";
    public const string LevelHint = "Deixa todos com o mesmo volume (−14 LUFS), sem estourar.";
    public const string CleanOnHint = "Tira data, GPS, aparelho, programa usado, capítulos e comentários. O arquivo sai com um hash (MD5/SHA) novo. Isso não muda o que aparece no vídeo: a Meta continua reconhecendo o conteúdo.";
    public const string CleanOffHint = "Desligado: a data, o GPS, o aparelho e os comentários do original passam para o vídeo novo.";
    public const string SafeAreaHint = "Nas faixas vermelhas ficam o nome da página, a legenda e os botões da Meta. Deixe texto e logo fora delas.";
}

/// <summary>Opções do lote, guardadas nas preferências (<c>videoEditor.options</c>).</summary>
public sealed class VideoOptions : IEquatable<VideoOptions>
{
    public VideoMode Mode { get; set; } = VideoMode.Edit;
    public VideoFormat Format { get; set; } = VideoFormat.Story;
    public VideoFit Fit { get; set; } = VideoFit.BlurFit;
    public RGBColor BackColor { get; set; } = RGBColor.Black;

    public bool CoverEnabled { get; set; }
    public List<string> CoverFiles { get; set; } = new();
    public VideoCoverTime CoverTime { get; set; } = VideoCoverTime.Frame;
    public VideoCoverUse CoverUse { get; set; } = VideoCoverUse.All;
    public bool CoverImage { get; set; }

    public bool EndEnabled { get; set; }
    public string? EndFile { get; set; }
    /// <summary>Quanto dura o final quando ele é uma imagem.</summary>
    public int EndSeconds { get; set; } = 3;
    public VideoJoin Join { get; set; } = VideoJoin.Cut;

    public double TrimStart { get; set; }
    public double TrimEnd { get; set; }
    public double Speed { get; set; } = 1;
    public VideoLimit Limit { get; set; } = VideoLimit.None;

    public double Brightness { get; set; }
    public double Contrast { get; set; }
    public double Saturation { get; set; }
    public bool Sharpen { get; set; }

    public bool LogoEnabled { get; set; }
    public string? LogoFile { get; set; }
    public VideoLogoPlace LogoPlace { get; set; } = VideoLogoPlace.TopRight;
    public double LogoSize { get; set; } = 20;
    public double LogoOpacity { get; set; } = 100;
    public bool LogoSafe { get; set; } = true;

    public VideoSound Sound { get; set; } = VideoSound.Keep;
    public string? MusicFile { get; set; }
    public double MusicVolume { get; set; } = 40;
    public bool LevelSound { get; set; }

    public bool CleanMetadata { get; set; } = true;
    public VideoQuality Quality { get; set; } = VideoQuality.Standard;
    public VideoRate Rate { get; set; } = VideoRate.Keep;
    public VideoNaming Naming { get; set; } = VideoNaming.Sequential;
    public string Prefix { get; set; } = "video";

    public static readonly (double Lo, double Hi) TrimRange = (0, 10);
    public static readonly (double Lo, double Hi) SpeedRange = (0.5, 2);
    public static readonly (double Lo, double Hi) AdjustRange = (-30, 30);
    public static readonly (double Lo, double Hi) LogoSizeRange = (5, 60);
    public static readonly (double Lo, double Hi) LogoOpacityRange = (10, 100);
    public static readonly (double Lo, double Hi) MusicRange = (5, 100);
    /// <summary>Arquivos aceitos como trilha (de um vídeo, só o som).</summary>
    public static readonly HashSet<string> MusicExtensions = new(StringComparer.OrdinalIgnoreCase) { "mp3", "m4a", "wav", "aac", "flac", "ogg", "mp4", "mov" };
    public const int EndSecondsMin = 1;
    public const int EndSecondsMax = 10;
    public const int MaxCovers = 10;

    /// <summary>Capas em uso (só no modo Editar e com a chave ligada).</summary>
    [JsonIgnore] public List<string> Covers => Mode == VideoMode.Edit && CoverEnabled ? CoverFiles.Take(MaxCovers).ToList() : new List<string>();
    /// <summary>Quantos arquivos saem de cada vídeo.</summary>
    [JsonIgnore] public int Versions => CoverUse == VideoCoverUse.All ? Math.Max(1, Covers.Count) : 1;
    [JsonIgnore] public bool UsesEnd => Mode == VideoMode.Edit && EndEnabled;
    [JsonIgnore] public bool UsesLogo => Mode == VideoMode.Edit && LogoEnabled;
    [JsonIgnore] public bool UsesMusic => Mode == VideoMode.Edit && Sound is VideoSound.Replace or VideoSound.Mix;

    /// <summary>O que ainda falta escolher para o lote poder rodar.</summary>
    [JsonIgnore]
    public string? Missing
    {
        get
        {
            if (Mode == VideoMode.Clean) return null;
            if (CoverEnabled && CoverFiles.Count == 0) return "Falta escolher a imagem da capa.";
            if (EndEnabled && EndFile == null) return "Falta escolher o vídeo do final.";
            if (LogoEnabled && LogoFile == null) return "Falta escolher a imagem do logo ou selo.";
            if (UsesMusic && MusicFile == null) return "Falta escolher a trilha.";
            return null;
        }
    }

    public VideoOptions Clone() => Json.Deserialize<VideoOptions>(Json.Serialize(this, indented: false))!;
    public bool Equals(VideoOptions? other) => other != null && Json.Serialize(this, false) == Json.Serialize(other, false);
    public override bool Equals(object? obj) => Equals(obj as VideoOptions);
    public override int GetHashCode() => 0;
}

/// <summary>O que o ffprobe diz de um arquivo de vídeo ou de som.</summary>
public sealed record VideoInfo
{
    /// <summary>Tamanho na tela, já com a rotação e a proporção dos pixels.</summary>
    public int Width { get; init; }
    public int Height { get; init; }
    public double Fps { get; init; }
    public double Duration { get; init; }
    public int VideoIndex { get; init; }
    public string VideoCodec { get; init; } = "";
    public int? AudioIndex { get; init; }
    public string? AudioCodec { get; init; }
    public string Transfer { get; init; } = "";
    public string Matrix { get; init; } = "";
    public long Bytes { get; init; }

    public bool HasVideo => Width > 0 && Height > 0;
    public bool HasAudio => AudioIndex != null;
    /// <summary>HDR (HLG do iPhone ou PQ): as cores precisam ser convertidas para SDR.</summary>
    public bool IsHdr => Transfer is "arib-std-b67" or "smpte2084";

    /// <summary>Lê a resposta do <c>ffprobe -of json -show_format -show_streams</c>. Null se não for vídeo nem som.</summary>
    public static VideoInfo? Parse(string json)
    {
        JsonElement root;
        try { root = JsonDocument.Parse(json).RootElement; } catch { return null; }
        if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("streams", out var streams)) return null;
        static string S(JsonElement e, string k) => e.TryGetProperty(k, out var v) ? v.ToString() : "";
        static double N(string s) => double.TryParse(s, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var d) ? d : 0;
        static double Ratio(string s, char sep)
        {
            var p = s.Split(sep);
            return p.Length == 2 && N(p[1]) != 0 ? N(p[0]) / N(p[1]) : 0;
        }
        var format = root.TryGetProperty("format", out var f) ? f : default;
        var total = format.ValueKind == JsonValueKind.Object ? N(S(format, "duration")) : 0;
        var info = new VideoInfo { VideoIndex = -1, Duration = total, Bytes = format.ValueKind == JsonValueKind.Object ? (long)N(S(format, "size")) : 0 };
        foreach (var s in streams.EnumerateArray())
        {
            var type = S(s, "codec_type");
            var index = (int)N(S(s, "index"));
            if (type == "audio" && info.AudioIndex == null)
            {
                info = info with { AudioIndex = index, AudioCodec = S(s, "codec_name") };
            }
            else if (type == "video" && info.VideoIndex < 0)
            {
                // capa embutida em arquivo de música não é vídeo
                if (s.TryGetProperty("disposition", out var disp) && S(disp, "attached_pic") == "1") continue;
                double w = N(S(s, "width")), h = N(S(s, "height"));
                var sar = Ratio(S(s, "sample_aspect_ratio"), ':');
                if (sar > 0) w = Math.Round(w * sar, MidpointRounding.AwayFromZero);
                double rotation = 0;
                if (s.TryGetProperty("side_data_list", out var sides))
                    foreach (var side in sides.EnumerateArray())
                        if (side.TryGetProperty("rotation", out var r)) rotation = N(r.ToString());
                if ((int)Math.Abs(rotation) % 180 == 90) (w, h) = (h, w);
                var fps = Ratio(S(s, "avg_frame_rate"), '/');
                if (fps <= 0) fps = Ratio(S(s, "r_frame_rate"), '/');
                var own = N(S(s, "duration"));
                info = info with
                {
                    VideoIndex = index, Width = (int)w, Height = (int)h, Fps = fps, Duration = own > 0 ? own : total,
                    VideoCodec = S(s, "codec_name"), Transfer = S(s, "color_transfer"), Matrix = S(s, "color_space"),
                };
            }
        }
        return info.HasVideo || info.HasAudio ? info : null;
    }
}
