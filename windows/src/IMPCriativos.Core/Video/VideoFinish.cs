using System.Reflection;
using System.Text.Json.Serialization;

namespace IMPCriativos.Core.Video;

// 1.0.0-beta.34: acabamento do Editor de vídeo (Voz e som, Visual de filme e textura das letras), com botões de intensidade.
// Os valores são fixos: iguais em todos os vídeos do lote, nada é sorteado. Os mesmos de VideoFinish.swift (Mac), conferidos na paridade.

public enum VideoLevel { Off, Light, Moderate, Intense, Custom }

public enum VideoTint { None, Warm, Cold, Faded, Mono }

public enum VideoFilmTexture { None, Dust, Paper }

public enum VideoTextTexture { Metal, Paper, Glitter }

/// <summary>Tratamento da voz do vídeo principal.</summary>
public sealed class VideoVoice
{
    public VideoLevel Level { get; set; } = VideoLevel.Off;
    /// <summary>Controles do Personalizado, de 0 (desligado) a 100.</summary>
    public double Denoise { get; set; } = 50;
    public double Clarity { get; set; } = 50;
    public double Duck { get; set; } = 50;

    /// <summary>Filtros da voz, na ordem: chiado, graves e presença, volume mais parelho. Vazio se não houver nada para fazer.</summary>
    [JsonIgnore]
    public string Filters
    {
        get
        {
            var parts = new List<string>();
            double d = Level.Amount(Denoise) / 100, c = Level.Amount(Clarity) / 100;
            // o afftdn atrasa o som em 1200 amostras (25 ms a 48 kHz): o corte devolve a sincronia com a imagem
            if (d > 0) parts.Add($"afftdn=nr={VideoPlan.N(6 + 24 * d)}:nf={VideoPlan.N(-45 + 15 * d)},apad=pad_len=1200,atrim=start_sample=1200,asetpts=PTS-STARTPTS");
            if (c > 0)
                parts.Add($"highpass=f=80,equalizer=f=250:t=q:w=1:g={VideoPlan.N(-1 - 4 * c)},equalizer=f=3200:t=q:w=1:g={VideoPlan.N(1 + 6 * c)},"
                    + $"acompressor=threshold=0.125:ratio={VideoPlan.N(1.5 + 2.5 * c)}:attack=10:release=180:makeup={VideoPlan.N(1 + 0.8 * c)},alimiter=limit=0.950:level=disabled");
            return string.Join(",", parts);
        }
    }

    /// <summary>Abaixa a trilha enquanto alguém fala. Vazio se desligado.</summary>
    [JsonIgnore]
    public string Ducking
    {
        get
        {
            var v = Level.Amount(Duck) / 100;
            return v > 0 ? $"sidechaincompress=threshold={VideoPlan.N(0.05 - 0.04 * v)}:ratio={VideoPlan.N(3 + 9 * v)}:attack=30:release=500" : "";
        }
    }
}

/// <summary>Visual de filme do vídeo principal: cor, vinheta, textura e grão, todos à vista.</summary>
public sealed class VideoFilm
{
    public VideoLevel Level { get; set; } = VideoLevel.Off;
    public VideoTint Tint { get; set; } = VideoTint.Warm;
    public VideoFilmTexture Texture { get; set; } = VideoFilmTexture.Dust;
    /// <summary>Controles do Personalizado, de 0 (desligado) a 100.</summary>
    public double TintAmount { get; set; } = 50;
    public double Vignette { get; set; } = 50;
    public double TextureAmount { get; set; } = 50;
    public double Grain { get; set; } = 50;

    /// <summary>Textura em uso, ou null.</summary>
    [JsonIgnore] public VideoFilmTexture? UsedTexture => Texture != VideoFilmTexture.None && Level.Amount(TextureAmount) > 0 ? Texture : null;

    /// <summary>Cor e vinheta, antes da textura.</summary>
    [JsonIgnore]
    public string Before
    {
        get
        {
            var parts = new List<string>();
            double v = Level.Amount(TintAmount) / 100, d = Level.Amount(Vignette) / 100;
            if (v > 0)
                switch (Tint)
                {
                    case VideoTint.Warm: parts.Add($"lutyuv=u='clip(val-{VideoPlan.N(4 + 16 * v)},16,240)':v='clip(val+{VideoPlan.N(3 + 11 * v)},16,240)'"); break;
                    case VideoTint.Cold: parts.Add($"lutyuv=u='clip(val+{VideoPlan.N(4 + 14 * v)},16,240)':v='clip(val-{VideoPlan.N(3 + 11 * v)},16,240)'"); break;
                    case VideoTint.Faded: parts.Add($"eq=brightness={VideoPlan.N(0.02 + 0.05 * v)}:contrast={VideoPlan.N(0.95 - 0.2 * v)}:saturation={VideoPlan.N(0.9 - 0.4 * v)}"); break;
                    case VideoTint.Mono: parts.Add($"eq=brightness=0.000:contrast={VideoPlan.N(1 + 0.25 * v)}:saturation=0.000"); break;
                }
            if (d > 0) parts.Add($"vignette=angle={VideoPlan.N(0.25 + 0.6 * d)}");
            return string.Join(",", parts);
        }
    }

    /// <summary>Grão, por cima de tudo. A semente do FFmpeg é fixa; com mais de um núcleo a ordem do trabalho mudaria o desenho, por isso <c>threads=1</c>.</summary>
    [JsonIgnore]
    public string After
    {
        get
        {
            var g = Level.Amount(Grain) / 100;
            return g > 0 ? $"noise=c0s={VideoPlan.Round(14 + 36 * g)}:c0f=t:threads=1" : "";
        }
    }
}

/// <summary>Imagens de Resources/Textures, dentro da própria biblioteca.</summary>
public static class VideoTextures
{
    public static byte[]? Bytes(string name)
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream($"Textures.{name}.png");
        if (stream == null) return null;
        using var copy = new MemoryStream();
        stream.CopyTo(copy);
        return copy.ToArray();
    }
}

public static class VideoFinishLabels
{
    public static string Label(this VideoLevel v) => v switch
    {
        VideoLevel.Off => "Desligado",
        VideoLevel.Light => "Leve",
        VideoLevel.Moderate => "Moderado",
        VideoLevel.Intense => "Intenso",
        _ => "Personalizado",
    };

    /// <summary>Força do nível, de 0 a 100. No Personalizado vale o controle da pessoa.</summary>
    public static double Amount(this VideoLevel v, double own) => v switch
    {
        VideoLevel.Off => 0,
        VideoLevel.Light => 25,
        VideoLevel.Moderate => 50,
        VideoLevel.Intense => 80,
        _ => Math.Min(Math.Max(own, 0), 100),
    };

    public static string Label(this VideoTint v) => v switch
    {
        VideoTint.None => "Não mudar",
        VideoTint.Warm => "Quente",
        VideoTint.Cold => "Frio",
        VideoTint.Faded => "Desbotado",
        _ => "Preto e branco",
    };

    public static string Label(this VideoFilmTexture v) => v switch { VideoFilmTexture.None => "Nenhuma", VideoFilmTexture.Dust => "Poeira e riscos", _ => "Papel" };
    /// <summary>Arquivo em Resources/Textures (feito por scripts/texturas.py).</summary>
    public static string File(this VideoFilmTexture v) => v switch { VideoFilmTexture.Dust => "filme-poeira", VideoFilmTexture.Paper => "filme-papel", _ => "" };

    public static string Label(this VideoTextTexture v) => v switch { VideoTextTexture.Metal => "Metal", VideoTextTexture.Paper => "Papel", _ => "Brilho" };
    public static string File(this VideoTextTexture v) => v switch { VideoTextTexture.Metal => "letra-metal", VideoTextTexture.Paper => "letra-papel", _ => "letra-brilho" };
}
