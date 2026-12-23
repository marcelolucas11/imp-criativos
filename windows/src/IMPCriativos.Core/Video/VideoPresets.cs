namespace IMPCriativos.Core.Video;

/// <summary>1.0.0-beta.33: opções do Editor de vídeo guardadas com um nome (por exemplo, um preset por cliente).</summary>
public sealed class VideoPreset
{
    public string Name { get; set; } = "";
    public VideoOptions Options { get; set; } = new();
}

/// <summary>As regras da lista de presets, iguais às de VideoPresets.swift (Mac).</summary>
public static class VideoPresets
{
    public const int Max = 30;
    public const int MaxName = 40;

    public static string Clean(string name)
    {
        var s = name.Trim();
        return s.Length > MaxName ? s[..MaxName] : s;
    }

    public static bool Same(string a, string b) => a.ToLowerInvariant() == b.ToLowerInvariant();

    /// <summary>Por que não dá para salvar com este nome, ou null.</summary>
    public static string? Problem(IReadOnlyList<VideoPreset> list, string name)
    {
        name = Clean(name);
        if (name.Length == 0) return "Escreva um nome para o preset.";
        if (list.Count >= Max && !list.Any(p => Same(p.Name, name))) return $"O limite é de {Max} presets. Apague um para salvar outro.";
        return null;
    }

    /// <summary>Salva ou, se o nome já existe, atualiza no mesmo lugar.</summary>
    public static List<VideoPreset> Save(IReadOnlyList<VideoPreset> list, string name, VideoOptions options)
    {
        var made = list.ToList();
        if (Problem(list, name) != null) return made;
        var preset = new VideoPreset { Name = Clean(name), Options = options.Clone() };
        var i = made.FindIndex(p => Same(p.Name, preset.Name));
        if (i >= 0) made[i] = preset; else made.Add(preset);
        return made;
    }

    public static List<VideoPreset> Remove(IReadOnlyList<VideoPreset> list, string name) => list.Where(p => !Same(p.Name, name)).ToList();

    /// <summary>Tira das opções os arquivos que não existem mais e devolve o nome deles.</summary>
    public static List<string> ForgetMissing(VideoOptions o, Func<string, bool> exists)
    {
        var gone = new List<string>();
        bool There(string path)
        {
            if (exists(path)) return true;
            gone.Add(path.Split(new[] { '/', '\\' }, StringSplitOptions.RemoveEmptyEntries).LastOrDefault() ?? path);
            return false;
        }
        o.CoverFiles = o.CoverFiles.Where(There).ToList();
        if (o.EndFile != null && !There(o.EndFile)) o.EndFile = null;
        if (o.LogoFile != null && !There(o.LogoFile)) o.LogoFile = null;
        o.MusicFiles = o.MusicFiles.Where(There).ToList();
        return gone;
    }
}
