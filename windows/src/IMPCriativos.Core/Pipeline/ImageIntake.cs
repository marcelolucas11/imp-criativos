using IMPCriativos.Core.Storage;

namespace IMPCriativos.Core.Pipeline;

/// <summary>
/// 1.0.0-beta.31: junta à lista do lote as imagens arrastadas ou anexadas (Novo lote e Limpar logo).
/// Aceita arquivos e pastas (entra tudo o que for imagem dentro da pasta) e não repete o que já está na lista.
/// Mesma regra de <c>ImageIntake.swift</c>.
/// </summary>
public static class ImageIntake
{
    /// <param name="Files">Lista completa, com as novas no fim.</param>
    /// <param name="FolderName">Nome da pasta, quando entrou só uma pasta (vira o nome sugerido do lote).</param>
    /// <param name="Notice">Aviso para a tela (repetidas, formato não aceito, pasta sem imagem).</param>
    public sealed record Result(List<string> Files, string? FolderName, string? Notice);

    public static Result Add(IReadOnlyCollection<string> paths, IReadOnlyCollection<string> current)
    {
        var candidates = new List<string>();
        var folders = new List<string>();
        int unsupported = 0, emptyFolders = 0;
        foreach (var p in paths)
        {
            if (Directory.Exists(p))
            {
                var inside = Paths.ListImages(p);
                if (inside.Count == 0) emptyFolders++;
                candidates.AddRange(inside);
                folders.Add(p);
            }
            else if (Paths.ImageExtensions.Contains(Paths.Ext(p))) candidates.Add(p);
            else unsupported++;
        }
        static string Key(string p) => Path.GetFullPath(p).ToLowerInvariant();
        var files = current.ToList();
        var known = current.Select(Key).ToHashSet();
        var repeated = 0;
        foreach (var p in candidates)
        {
            if (known.Add(Key(p))) files.Add(p); else repeated++;
        }
        var parts = new List<string>();
        if (repeated > 0) parts.Add($"{repeated} já estavam na lista.");
        if (unsupported > 0) parts.Add($"{unsupported} arquivo(s) ignorado(s): o app aceita JPG, PNG, WebP e HEIC.");
        if (emptyFolders > 0) parts.Add($"{emptyFolders} pasta(s) sem imagens.");
        var single = paths.Count == 1 && folders.Count == 1 && files.Count > current.Count
            ? Path.GetFileName(folders[0].TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar))
            : null;
        return new Result(files, single, parts.Count == 0 ? null : string.Join(" ", parts));
    }
}
