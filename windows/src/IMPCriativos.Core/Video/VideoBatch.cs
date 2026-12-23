using System.Globalization;
using System.IO.Compression;
using IMPCriativos.Core.Imaging;
using IMPCriativos.Core.Pipeline;
using IMPCriativos.Core.Storage;
using IMPCriativos.Core.Story;

namespace IMPCriativos.Core.Video;

/// <summary>
/// 1.0.0-beta.32: estado do Editor de vídeo — lista de vídeos, opções, fila e prévia. Mesmo desenho do <see cref="StoryBatch"/>:
/// objeto único do app, então o lote continua rodando se você trocar de aba. Não usa IA e não gera custo.
/// </summary>
public sealed class VideoBatch
{
    public static VideoBatch Shared { get; } = new();

    public const int MaxItems = 50;
    /// <summary>Vídeos processados ao mesmo tempo (cada um já usa vários núcleos).</summary>
    public const int Concurrency = 2;

    private const string OptionsKey = "videoEditor.options";
    private const string FolderKey = "videoEditor.outputFolder";

    public sealed class Item
    {
        public Guid Id { get; } = Guid.NewGuid();
        public string Path { get; init; } = "";
        public VideoInfo? Info { get; set; }
        /// <summary>Miniatura em PNG.</summary>
        public byte[]? Thumb { get; set; }
        /// <summary>Por que o arquivo não abre (aparece antes mesmo de processar).</summary>
        public string? Problem { get; set; }
        public StoryBatch.Status Status { get; set; } = StoryBatch.Status.Pending;
        /// <summary>0 a 1, somando as versões deste vídeo.</summary>
        public double Progress { get; set; }
        public string? Output { get; set; }
        public string? Summary { get; set; }
        public int DoneVersions { get; set; }
        public string FileName => System.IO.Path.GetFileName(Path);
    }

    private readonly object _lock = new();
    private readonly List<Item> _items = new();
    private readonly SemaphoreSlim _readers = new(3);
    private VideoOptions _options;
    private Guid? _selectedID;
    private VideoMoment _moment = VideoMoment.Main;
    private double _previewTime = 1;
    private int _previewCover = 1;
    private CancellationTokenSource? _runCts, _previewCts, _clipCts;
    private DateTime _lastTick;

    /// <summary>Algo mudou (lista, progresso, aviso, prévia). Pode chegar de qualquer thread.</summary>
    public event Action? Changed;
    private void Notify() => Changed?.Invoke();

    private VideoBatch()
    {
        _options = Preferences.Shared.GetObject<VideoOptions>(OptionsKey) ?? new VideoOptions();
        ForgetMissingFiles(_options);
        var saved = Preferences.Shared.GetString(FolderKey);
        OutputFolder = saved != null && Directory.Exists(saved)
            ? saved
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
    }

    /// <summary>Capa, final, logo ou trilha que saíram do lugar desde a última vez não voltam.</summary>
    private static void ForgetMissingFiles(VideoOptions o)
    {
        o.CoverFiles = o.CoverFiles.Where(File.Exists).ToList();
        if (o.EndFile != null && !File.Exists(o.EndFile)) o.EndFile = null;
        if (o.LogoFile != null && !File.Exists(o.LogoFile)) o.LogoFile = null;
        if (o.MusicFile != null && !File.Exists(o.MusicFile)) o.MusicFile = null;
    }

    public List<Item> Items { get { lock (_lock) return _items.ToList(); } }

    public VideoOptions Options
    {
        get { lock (_lock) return _options.Clone(); }
        set
        {
            lock (_lock)
            {
                if (value.Equals(_options)) return;
                _options = value.Clone();
                var covers = Math.Max(1, _options.Covers.Count);
                if (_previewCover > covers) _previewCover = covers;
                if (_moment == VideoMoment.Cover && _options.Covers.Count == 0) _moment = VideoMoment.Main;
                if (_moment == VideoMoment.End && (!_options.UsesEnd || _options.EndFile == null)) _moment = VideoMoment.Main;
            }
            Preferences.Shared.SetObject(OptionsKey, value);
            RefreshPreview();
            Notify();
        }
    }

    public void Edit(Action<VideoOptions> change)
    {
        var o = Options;
        change(o);
        Options = o;
    }

    public string? OutputFolder { get; private set; }

    public void SetOutputFolder(string path)
    {
        OutputFolder = path;
        Preferences.Shared.Set(FolderKey, path);
        Notify();
    }

    public bool Running { get; private set; }
    public bool Cancelling { get; private set; }
    public string? LastRunFolder { get; private set; }
    public bool Zipping { get; private set; }
    public int TotalOutputs { get; private set; }
    public int ProcessedOutputs { get; private set; }
    public int WrittenOutputs { get; private set; }
    public string? Notice { get; set; }

    public Guid? SelectedID
    {
        get => _selectedID;
        set
        {
            if (_selectedID == value) return;
            _selectedID = value;
            RefreshPreview();
            Notify();
        }
    }

    public Item? Selected { get { lock (_lock) return _items.FirstOrDefault(i => i.Id == _selectedID); } }
    public int DoneCount { get { lock (_lock) return _items.Count(i => i.Status.Kind == StoryBatch.StatusKind.Done); } }
    public int FailedCount { get { lock (_lock) return _items.Count(i => i.Status.Kind == StoryBatch.StatusKind.Failed); } }
    public int FinishedCount { get { lock (_lock) return _items.Count(i => i.Status.IsFinished); } }
    /// <summary>Progresso do lote inteiro, contando a parte já gravada de cada vídeo.</summary>
    public double OverallProgress
    {
        get { lock (_lock) return _items.Count == 0 ? 0 : _items.Average(i => i.Status.IsFinished ? 1 : i.Progress); }
    }

    // MARK: - Lista

    public void Add(IEnumerable<string> paths)
    {
        if (Running) return;
        var candidates = new List<string>();
        int unsupported = 0, empty = 0;
        foreach (var p in paths)
        {
            if (Directory.Exists(p))
            {
                var inside = Paths.ListVideos(p);
                if (inside.Count == 0) empty++;
                candidates.AddRange(inside);
            }
            else if (Paths.VideoExtensions.Contains(Paths.Ext(p))) candidates.Add(p);
            else unsupported++;
        }
        int duplicated = 0, overLimit = 0;
        var added = new List<Item>();
        lock (_lock)
        {
            var known = _items.Select(i => Path.GetFullPath(i.Path).ToLowerInvariant()).ToHashSet();
            foreach (var p in candidates)
            {
                if (known.Contains(Path.GetFullPath(p).ToLowerInvariant())) { duplicated++; continue; }
                if (_items.Count >= MaxItems) { overLimit++; continue; }
                var item = new Item { Path = p };
                _items.Add(item);
                known.Add(Path.GetFullPath(p).ToLowerInvariant());
                added.Add(item);
            }
        }
        var parts = new List<string>();
        if (overLimit > 0) parts.Add($"Limite de {MaxItems} vídeos por lote: {overLimit} ficaram de fora.");
        if (duplicated > 0) parts.Add($"{duplicated} já estavam na lista.");
        if (unsupported > 0) parts.Add($"{unsupported} arquivo(s) ignorado(s): o editor aceita MP4, MOV, M4V, WebM, MKV e AVI.");
        if (empty > 0) parts.Add($"{empty} pasta(s) sem vídeos.");
        Notice = parts.Count == 0 ? null : string.Join(" ", parts);
        if (added.Count > 0) ResetResults();
        foreach (var item in added) _ = Read(item);
        if (_selectedID == null || Selected == null)
        {
            lock (_lock) _selectedID = _items.FirstOrDefault()?.Id;
            RefreshPreview();
        }
        Notify();
    }

    /// <summary>Lê os dados e a miniatura de um vídeo, fora da tela.</summary>
    private async Task Read(Item item)
    {
        await _readers.WaitAsync().ConfigureAwait(false);
        try
        {
            var info = await VideoTools.Probe(item.Path).ConfigureAwait(false);
            byte[]? thumb = null;
            if (info.HasVideo)
            {
                try { thumb = await VideoTools.Run("ffmpeg", VideoPlan.SourceFrame(info, item.Path, Math.Min(1, info.Duration / 3), 240)).ConfigureAwait(false); }
                catch (VideoFailure) { }
            }
            lock (_lock)
            {
                item.Info = info;
                item.Thumb = thumb;
                item.Problem = VideoPlan.Problem(info, VideoMode.Clean);
            }
        }
        catch (Exception e) { lock (_lock) item.Problem = e.Message; }
        finally { _readers.Release(); }
        if (_selectedID == item.Id) RefreshPreview();
        Notify();
    }

    public void Remove(Guid id)
    {
        if (Running) return;
        lock (_lock) _items.RemoveAll(i => i.Id == id);
        if (_selectedID == id)
        {
            lock (_lock) _selectedID = _items.FirstOrDefault()?.Id;
            RefreshPreview();
        }
        Notify();
    }

    public void Clear()
    {
        if (Running) return;
        lock (_lock) _items.Clear();
        _selectedID = null;
        LastRunFolder = null;
        Notice = null;
        ProcessedOutputs = WrittenOutputs = TotalOutputs = 0;
        RefreshPreview();
        Notify();
    }

    private void ResetResults()
    {
        lock (_lock)
        {
            foreach (var i in _items)
            {
                i.Status = StoryBatch.Status.Pending;
                i.Progress = 0;
                i.Output = null;
                i.Summary = null;
                i.DoneVersions = 0;
            }
        }
        ProcessedOutputs = WrittenOutputs = TotalOutputs = 0;
    }

    // MARK: - Arquivos de apoio (capa, final, logo)

    private readonly Dictionary<string, (string Png, int W, int H)> _images = new();
    private readonly Dictionary<string, VideoInfo> _ends = new();

    private static string TempFolder => Paths.Ensure(Path.Combine(Path.GetTempPath(), "IMP Criativos - vídeo"));

    /// <summary>Imagem pronta para o FFmpeg: PNG com a rotação aplicada, até 4096 px. <paramref name="opaque"/> tira a transparência.</summary>
    private (string Png, int W, int H) Image(string path, bool opaque)
    {
        if (!File.Exists(path)) throw new VideoFailure($"Não encontrei a imagem {Path.GetFileName(path)}.");
        var key = $"{path}|{File.GetLastWriteTimeUtc(path).Ticks}|{opaque}";
        lock (_images) if (_images.TryGetValue(key, out var hit) && File.Exists(hit.Png)) return hit;
        using var loaded = ImageTools.Load(path, 4096) ?? throw new VideoFailure($"Não consegui abrir a imagem {Path.GetFileName(path)}.");
        var flat = opaque ? ImageTools.Flattened(loaded) : loaded;
        try
        {
            var png = Path.Combine(TempFolder, $"{Guid.NewGuid():N}.png");
            File.WriteAllBytes(png, ImageTools.EncodePng(flat) ?? throw new VideoFailure($"Não consegui abrir a imagem {Path.GetFileName(path)}."));
            var made = (png, flat.Width, flat.Height);
            lock (_images) _images[key] = made;
            return made;
        }
        finally { if (!ReferenceEquals(flat, loaded)) flat.Dispose(); }
    }

    /// <summary>Junta tudo o que um vídeo precisa para ser montado.</summary>
    internal async Task<VideoSources> Sources(VideoOptions o, string path, VideoInfo info, string? cover, CancellationToken ct)
    {
        var s = new VideoSources { Main = path, Info = info };
        if (o.Mode == VideoMode.Clean) return s;
        if (cover != null)
        {
            var c = Image(cover, opaque: true);
            s = s with { Cover = c.Png, CoverSize = (c.W, c.H) };
        }
        if (o.UsesEnd && o.EndFile is string end)
        {
            if (Paths.ImageExtensions.Contains(Paths.Ext(end)))
            {
                var e = Image(end, opaque: true);
                s = s with { End = e.Png, EndSize = (e.W, e.H) };
            }
            else
            {
                VideoInfo? ei;
                var key = $"{end}|{(File.Exists(end) ? File.GetLastWriteTimeUtc(end).Ticks : 0)}";
                lock (_ends) _ends.TryGetValue(key, out ei);
                ei ??= await VideoTools.Probe(end, ct).ConfigureAwait(false);
                lock (_ends) _ends[key] = ei;
                if (VideoPlan.Problem(ei, VideoMode.Edit) is string p) throw new VideoFailure("Vídeo final: " + p);
                s = s with { End = end, EndInfo = ei };
            }
        }
        if (o.UsesLogo && o.LogoFile is string logo) s = s with { Logo = Image(logo, opaque: false).Png };
        if (o.UsesMusic && o.MusicFile is string music)
        {
            if (!File.Exists(music)) throw new VideoFailure("A trilha não está mais no lugar.");
            s = s with { Music = music };
        }
        return s;
    }

    /// <summary>Capa do vídeo na posição <paramref name="index"/> (a partir de 0), versão <paramref name="version"/> (a partir de 1).</summary>
    private static string? CoverFor(VideoOptions o, int index, int version)
    {
        var covers = o.Covers;
        if (covers.Count == 0) return null;
        return o.CoverUse == VideoCoverUse.All ? covers[Math.Clamp(version - 1, 0, covers.Count - 1)] : covers[index % covers.Count];
    }

    // MARK: - Fila

    /// <summary>Por que o lote não pode começar, ou null.</summary>
    public string? Blocker
    {
        get
        {
            if (OutputFolder == null) return "Falta escolher a pasta de saída, na seção Saída.";
            return Options.Missing;
        }
    }

    private sealed record Work(Guid Id, string Path, int Index, string? Cover, string Name);

    /// <summary>Começa o lote. Devolve a tarefa (o teste de fumaça espera por ela).</summary>
    public Task Start()
    {
        if (Running || Items.Count == 0) return Task.CompletedTask;
        if (Blocker is string why) { Notice = why; Notify(); return Task.CompletedTask; }
        if (!VideoTools.Available) { Notice = "Não encontrei o FFmpeg junto do app. Instale o IMP Criativos de novo."; Notify(); return Task.CompletedTask; }
        var stamp = DateTime.Now.ToString("yyyy-MM-dd_HHmmss", CultureInfo.InvariantCulture);
        var dest = Path.Combine(OutputFolder!, $"videos_{stamp}");
        try { Directory.CreateDirectory(dest); }
        catch (Exception e)
        {
            Notice = $"Não consegui criar a pasta de saída: {e.Message}";
            Notify();
            return Task.CompletedTask;
        }

        _clipCts?.Cancel();
        ResetResults();
        Notice = null;
        LastRunFolder = dest;
        Running = true;
        Cancelling = false;

        var o = Options;
        var items = Items;
        var versions = o.Versions;
        var several = versions > 1;
        var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var jobs = new List<Work>();
        for (var i = 0; i < items.Count; i++)
            for (var v = 1; v <= versions; v++)
            {
                var name = VideoNames.Base(i + 1, items.Count, o, Path.GetFileNameWithoutExtension(items[i].Path), several ? v : null);
                jobs.Add(new Work(items[i].Id, items[i].Path, i, CoverFor(o, i, v), VideoNames.Unique(name, used)));
            }
        TotalOutputs = jobs.Count;
        var started = DateTime.UtcNow;
        AppLog.Info(LogCategory.Exportacao, $"Editor de vídeo: {items.Count} vídeo(s) → {jobs.Count} arquivo(s) em {Path.GetFileName(dest)}", details: Summary(o));
        Notify();

        var cts = new CancellationTokenSource();
        _runCts = cts;
        var ct = cts.Token;
        return Task.Run(async () =>
        {
            await BoundedParallel.Run(jobs, Concurrency, async job =>
            {
                if (ct.IsCancellationRequested) return (object?)null;
                Update(job.Id, null, i => { if (i.Status.Kind == StoryBatch.StatusKind.Pending) i.Status = StoryBatch.Status.Processing; });
                try
                {
                    var (output, summary) = await Process(o, job, dest, versions, ct).ConfigureAwait(false);
                    Update(job.Id, true, i =>
                    {
                        i.DoneVersions++;
                        i.Progress = i.DoneVersions / (double)versions;
                        i.Output ??= output;
                        i.Summary ??= summary;
                        if (i.DoneVersions >= versions && i.Status.Kind == StoryBatch.StatusKind.Processing) i.Status = StoryBatch.Status.Done;
                    });
                }
                catch (OperationCanceledException) { }
                catch (Exception e) { Update(job.Id, false, i => i.Status = StoryBatch.Status.Failed(e.Message)); }
                return null;
            }, (object _) => Task.CompletedTask, ct).ConfigureAwait(false);
            FinishRun(started);
        });
    }

    private async Task<(string Output, string Summary)> Process(VideoOptions o, Work job, string dest, int versions, CancellationToken ct)
    {
        VideoInfo? info;
        lock (_lock) info = _items.FirstOrDefault(i => i.Id == job.Id)?.Info;
        info ??= await VideoTools.Probe(job.Path, ct).ConfigureAwait(false);
        if (VideoPlan.Problem(info, o.Mode) is string problem) throw new VideoFailure(problem);
        var s = await Sources(o, job.Path, info, job.Cover, ct).ConfigureAwait(false);
        var clean = o.Mode == VideoMode.Clean;
        var output = Path.Combine(dest, job.Name + "." + (clean ? VideoPlan.CleanContainer(info).Ext : "mp4"));
        var duration = clean ? info.Duration : VideoPlan.Plan(o, s).Duration;
        await VideoTools.Write(output, temp => clean ? VideoPlan.Clean(info, job.Path, temp) : VideoPlan.Render(o, s, temp), duration,
            p => Tick(job.Id, p, versions), ct).ConfigureAwait(false);
        if (!clean && s.Cover != null && o.CoverImage)
        {
            var jpg = Path.Combine(dest, job.Name + (versions > 1 ? ".jpg" : "_capa.jpg"));
            await VideoTools.Write(jpg, temp => VideoPlan.CoverImage(o, s, temp), 0, null, ct).ConfigureAwait(false);
        }
        return (output, VideoPlan.Describe(o, s) + " · " + VideoPlan.Megabytes(new FileInfo(output).Length));
    }

    /// <summary>Progresso de um arquivo em gravação (avisa a tela no máximo 5 vezes por segundo).</summary>
    private void Tick(Guid id, double p, int versions)
    {
        lock (_lock)
        {
            var it = _items.FirstOrDefault(i => i.Id == id);
            if (it == null) return;
            it.Progress = Math.Max(it.Progress, Math.Min(1, (it.DoneVersions + p) / versions));
            if ((DateTime.UtcNow - _lastTick).TotalMilliseconds < 200) return;
            _lastTick = DateTime.UtcNow;
        }
        Notify();
    }

    /// <summary>As opções em uma linha, para o Histórico.</summary>
    public static string Summary(VideoOptions o)
    {
        if (o.Mode == VideoMode.Clean) return "Só limpar: sem metadados, hash novo, sem recodificar";
        var parts = new List<string> { $"Formato: {o.Format.Label()} ({o.Fit.Label()})" };
        if (o.Covers.Count > 0) parts.Add($"Capas: {o.Covers.Count} ({o.CoverTime.Label()})");
        if (o.UsesEnd) parts.Add($"Final: {Path.GetFileName(o.EndFile ?? "")} ({o.Join.Label()})");
        if (o.Limit != VideoLimit.None) parts.Add($"Limite: {o.Limit.Label()}");
        if (o.UsesLogo) parts.Add("Logo ou selo");
        parts.Add($"Som: {o.Sound.Label()}");
        parts.Add($"Qualidade: {o.Quality.Label()}");
        parts.Add(o.CleanMetadata ? "hash novo, sem metadados" : "metadados mantidos");
        return string.Join(" · ", parts);
    }

    public void Cancel()
    {
        if (!Running) return;
        Cancelling = true;
        _runCts?.Cancel();
        Notify();
    }

    private void Update(Guid id, bool? written, Action<Item> change)
    {
        lock (_lock)
        {
            if (written is bool w)
            {
                ProcessedOutputs++;
                if (w) WrittenOutputs++;
            }
            var it = _items.FirstOrDefault(i => i.Id == id);
            if (it != null) change(it);
        }
        Notify();
    }

    private void FinishRun(DateTime started)
    {
        lock (_lock)
            foreach (var i in _items.Where(i => !i.Status.IsFinished)) i.Status = StoryBatch.Status.Cancelled;
        var wasCancelled = Cancelling;
        Running = false;
        Cancelling = false;
        _runCts = null;
        var seconds = (int)Math.Round((DateTime.UtcNow - started).TotalSeconds, MidpointRounding.AwayFromZero);
        int done = DoneCount, failed = FailedCount, count = Items.Count;
        var text = TotalOutputs > count
            ? $"{WrittenOutputs} de {TotalOutputs} arquivos ({done} de {count} vídeos completos) em {seconds}s"
            : $"{done} de {count} vídeos prontos em {seconds}s";
        if (failed > 0) text += $" · {failed} com erro";
        if (wasCancelled) text += " · lote cancelado";
        Notice = text + ".";
        var failures = Items.Where(i => i.Status.Kind == StoryBatch.StatusKind.Failed).Select(i => $"{i.FileName}: {i.Status.Message}").ToList();
        if (failed > 0 || wasCancelled)
            AppLog.Warning(LogCategory.Exportacao, $"Editor de vídeo: {text}", details: failures.Count == 0 ? null : string.Join("\n", failures));
        else
            AppLog.Success(LogCategory.Exportacao, $"Editor de vídeo: {text}", details: LastRunFolder);
        if (!(StoryBatch.AppIsActive?.Invoke() ?? true)) Notifier.Post("Editor de vídeo", text);
        Notify();
    }

    // MARK: - ZIP

    /// <summary>Junta a pasta do último lote num .zip. Devolve null se deu certo, ou o erro.</summary>
    public async Task<string?> MakeZip(string target)
    {
        if (Running || Zipping || LastRunFolder is not string folder) return "Nada para compactar.";
        Zipping = true;
        Notify();
        var failure = await Task.Run(() =>
        {
            try
            {
                if (File.Exists(target)) File.Delete(target);
                // vídeo já é comprimido: só junta, sem gastar tempo comprimindo de novo
                ZipFile.CreateFromDirectory(folder, target, CompressionLevel.NoCompression, includeBaseDirectory: true);
                return null;
            }
            catch (Exception e) { return e.Message; }
        });
        Zipping = false;
        Notice = failure != null ? $"Não consegui criar o ZIP: {failure}" : $"ZIP salvo: {Path.GetFileName(target)}";
        if (failure != null) AppLog.Error(LogCategory.Exportacao, "Editor de vídeo: falha ao criar o ZIP", details: failure);
        Notify();
        return failure;
    }

    // MARK: - Prévia

    public byte[]? PreviewBefore { get; private set; }
    public byte[]? PreviewAfter { get; private set; }
    public string PreviewSummary { get; private set; } = "";
    public List<string> PreviewNotes { get; private set; } = new();
    public string? PreviewError { get; private set; }
    public bool PreviewLoading { get; private set; }

    /// <summary>Trecho mostrado no "Depois".</summary>
    public VideoMoment PreviewMoment
    {
        get => _moment;
        set { if (_moment == value) return; _moment = value; RefreshPreview(); Notify(); }
    }

    /// <summary>Segundo do trecho principal mostrado na prévia.</summary>
    public double PreviewTime
    {
        get => _previewTime;
        set { if (_previewTime == value) return; _previewTime = value; RefreshPreview(); }
    }

    /// <summary>Capa mostrada na prévia (1…capas), quando cada vídeo sai com todas.</summary>
    public int PreviewCover
    {
        get => _previewCover;
        set { if (_previewCover == value) return; _previewCover = value; RefreshPreview(); Notify(); }
    }

    /// <summary>Redesenha o antes/depois do vídeo selecionado com as opções atuais.</summary>
    public void RefreshPreview()
    {
        _previewCts?.Cancel();
        Item? item;
        int index;
        lock (_lock)
        {
            index = _items.FindIndex(i => i.Id == _selectedID);
            item = index >= 0 ? _items[index] : null;
        }
        if (item?.Info is not VideoInfo info || item.Problem != null)
        {
            PreviewBefore = PreviewAfter = null;
            PreviewSummary = "";
            PreviewNotes = new();
            PreviewError = item?.Problem;
            PreviewLoading = item != null && item.Problem == null;
            Notify();
            return;
        }
        var o = Options;
        var moment = _moment;
        var time = _previewTime;
        var cover = CoverFor(o, index, _previewCover);
        PreviewLoading = true;
        var cts = new CancellationTokenSource();
        _previewCts = cts;
        var ct = cts.Token;
        Notify();
        _ = Task.Run(async () =>
        {
            byte[]? before = null, after = null;
            var summary = "";
            var notes = new List<string>();
            string? error = null;
            try
            {
                // espera um instante: arrastar um controle não redesenha a cada passo
                await Task.Delay(180, ct).ConfigureAwait(false);
                var at = o.Mode == VideoMode.Clean ? time : o.TrimStart + time * o.Speed;
                before = await VideoTools.Run("ffmpeg", VideoPlan.SourceFrame(info, item.Path, at, 960), ct: ct).ConfigureAwait(false);
                if (VideoPlan.Problem(info, o.Mode) is string problem) throw new VideoFailure(problem);
                var s = await Sources(o, item.Path, info, cover, ct).ConfigureAwait(false);
                summary = VideoPlan.Describe(o, s);
                notes = VideoPlan.Notes(o, s);
                after = o.Mode == VideoMode.Clean ? before
                    : await VideoTools.Run("ffmpeg", VideoPlan.ResultFrame(moment, o, s, moment == VideoMoment.End ? 0.5 : time), ct: ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException) { return; }
            catch (Exception e) { error = e.Message; }
            if (ct.IsCancellationRequested) return;
            PreviewBefore = before;
            PreviewAfter = after;
            PreviewSummary = summary;
            PreviewNotes = notes;
            PreviewError = error;
            PreviewLoading = false;
            Notify();
        });
    }

    // MARK: - Assistir prévia

    public bool ClipLoading { get; private set; }
    public double ClipProgress { get; private set; }
    /// <summary>Vídeo leve pronto para tocar.</summary>
    public string? ClipPath { get; private set; }
    public string? ClipError { get; private set; }

    /// <summary>Monta o vídeo selecionado em tamanho reduzido, com capa, final, som e tudo o mais.</summary>
    public async Task MakeClip()
    {
        _clipCts?.Cancel();
        DropClip();
        Item? item;
        int index;
        lock (_lock)
        {
            index = _items.FindIndex(i => i.Id == _selectedID);
            item = index >= 0 ? _items[index] : null;
        }
        if (item?.Info is not VideoInfo info) return;
        var o = Options;
        var cts = new CancellationTokenSource();
        _clipCts = cts;
        var ct = cts.Token;
        ClipLoading = true;
        ClipProgress = 0;
        ClipError = null;
        Notify();
        try
        {
            if (VideoPlan.Problem(info, VideoMode.Edit) is string problem) throw new VideoFailure(problem);
            var s = await Sources(o, item.Path, info, CoverFor(o, index, _previewCover), ct).ConfigureAwait(false);
            var plain = o.Mode == VideoMode.Clean ? new VideoOptions { Format = VideoFormat.Original } : o;
            var path = Path.Combine(TempFolder, $"previa_{Guid.NewGuid():N}.mp4");
            await VideoTools.Write(path, temp => VideoPlan.Render(plain, s, temp, preview: true), VideoPlan.Plan(plain, s).Duration, p =>
            {
                ClipProgress = p;
                Notify();
            }, ct).ConfigureAwait(false);
            ClipPath = path;
        }
        catch (OperationCanceledException) { return; }
        catch (Exception e) { ClipError = e.Message; }
        ClipLoading = false;
        Notify();
    }

    /// <summary>Para a montagem e apaga a prévia (ao fechar a janela).</summary>
    public void DropClip()
    {
        _clipCts?.Cancel();
        var old = ClipPath;
        ClipPath = null;
        ClipLoading = false;
        ClipError = null;
        if (old != null) try { File.Delete(old); } catch { }
    }

    /// <summary>Ao sair do app: para os processos do FFmpeg, espera os parciais sumirem e apaga os provisórios.</summary>
    public void StopForQuit()
    {
        _previewCts?.Cancel();
        DropClip();
        Cancel();
        for (var i = 0; i < 40 && Running; i++) Thread.Sleep(75);
        CleanTemp();
    }

    /// <summary>Apaga as imagens e prévias provisórias.</summary>
    public static void CleanTemp()
    {
        try { if (Directory.Exists(TempFolder)) Directory.Delete(TempFolder, true); } catch { }
    }
}
