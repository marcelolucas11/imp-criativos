using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using IMPCriativos.App.Services;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Storage;
using IMPCriativos.Core.Story;
using IMPCriativos.Core.Video;

namespace IMPCriativos.App.Views;

/// <summary>1.0.0-beta.32: aba "Editor de vídeo". Mesma estrutura do Camuflador: vídeos em cima, opções à esquerda, prévia à direita, barra embaixo.</summary>
public sealed partial class VideoEditorView : Page
{
    private static VideoBatch B => VideoBatch.Shared;
    private readonly ContentControl _files = new();
    private readonly ContentControl _previewTop = new();
    private readonly ContentControl _previewBottom = new();
    private readonly ContentControl _run = new();
    private readonly ContentControl _notice = new();
    private readonly StackPanel _moment = new();
    private readonly Slider _time;
    private readonly TextBlock _timeLabel = U.Caption("");
    private readonly Dictionary<Guid, BitmapSource?> _thumbs = new();
    private (byte[]? Png, BitmapSource? Image) _before, _after;
    private FrameworkElement? _controls;
    private string _lastStructure = "";
    private bool _settingTime;
    private static bool _safeArea;

    public VideoEditorView()
    {
        // fica fora do que é redesenhado, para não perder o arrasto
        _time = U.Slider(0, 1, 0, v =>
        {
            if (_settingTime) return;
            _timeLabel.Text = VideoPlan.Clock(v);
            B.PreviewTime = v;
        }, 0.1);
        _time.MinWidth = 0;
        System.Windows.Automation.AutomationProperties.SetName(_time, "Momento do vídeo mostrado na prévia");
        var row = new DockPanel { LastChildFill = true };
        _timeLabel.Width = 34;
        _timeLabel.TextAlignment = TextAlignment.Right;
        DockPanel.SetDock(_timeLabel, Dock.Right);
        row.Children.Add(_timeLabel);
        row.Children.Add(_time);
        U.Add(_moment, U.Caption("Momento"), 0);
        U.Add(_moment, row, 2);
    }

    protected override void Attach()
    {
        Action onChange = () => Dispatcher.BeginInvoke(FillDynamic);
        Subscribe(() => B.Changed += onChange, () => B.Changed -= onChange);
    }

    /// <summary>O que muda o desenho dos controles (os sliders não entram, para não perder o arrasto).</summary>
    private static string Structure(VideoOptions o) => string.Join("|", o.Mode, o.Format, o.Fit, o.CoverEnabled, string.Join(";", o.CoverFiles), o.CoverTime,
        o.CoverUse, o.CoverImage, o.EndEnabled, o.EndFile, o.EndSeconds, o.Join, o.Limit, o.Sharpen, o.LogoEnabled, o.LogoFile, o.LogoPlace, o.LogoSafe,
        o.Sound, string.Join(";", o.MusicFiles), o.LevelSound, o.Mirror, o.TextSafe, TextStructure(o), FinishStructure(o), string.Join(";", B.Presets.Select(p => p.Name)), o.CleanMetadata, o.Quality, o.Rate, o.Naming, B.OutputFolder);

    private void Edit(Action<VideoOptions> change, bool rebuild = true)
    {
        B.Edit(change);
        if (rebuild && Structure(B.Options) != _lastStructure) Rerender();
    }

    protected override UIElement Render()
    {
        var o = B.Options;
        _lastStructure = Structure(o);
        U.Detach(_files, _notice, _run, _previewTop, _moment, _previewBottom);
        var root = new StackPanel();
        U.Add(root, U.Header("Editor de vídeo",
            $"Até {VideoBatch.MaxItems} vídeos por vez: capa no primeiro frame, textos na tela, vídeo no final, formato, corte, logo, som e limpeza de metadados. Roda no computador, sem internet, sem IA e sem custo."), 0);
        U.Add(root, _files, 18);
        U.Add(root, _notice, 10);
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(320) });
        _controls = Controls(o);
        grid.Children.Add(_controls);
        var side = new StackPanel();
        side.Children.Add(_previewTop);
        U.Add(side, _moment, 10);
        U.Add(side, _previewBottom, 10);
        var card = U.Card(side);
        card.VerticalAlignment = VerticalAlignment.Top;
        Grid.SetColumn(card, 2);
        grid.Children.Add(card);
        U.Add(root, grid, 18);
        FillDynamic();
        return Kit.PageWith(root, 1120, Kit.ActionBar(_run, 1120));
    }

    private void FillDynamic()
    {
        _files.Content = FilesCard();
        FillPreview();
        _run.Content = RunCard();
        _notice.Content = B.Notice is string n ? U.T(n, 12.5, color: Brand.Warning) : null;
        if (_controls != null) _controls.IsEnabled = !B.Running;
    }

    // MARK: - Vídeos

    private static void Pick() { if (!B.Running && Pickers.Videos("Anexar vídeos") is { Length: > 0 } files) B.Add(files); }

    private UIElement FilesCard()
    {
        var items = B.Items;
        var count = U.T($"{items.Count}/{VideoBatch.MaxItems}", 12.5, color: items.Count >= VideoBatch.MaxItems ? Brand.Warning : Brand.Secondary);
        var head = U.Row(new UIElement[] { U.T("Vídeos", 15, bold: true), count }, new UIElement[]
        {
            U.Btn("Anexar", Pick, enabled: !B.Running && items.Count < VideoBatch.MaxItems, icon: Ico.Add),
            U.Btn("Limpar tudo", () => { _thumbs.Clear(); B.Clear(); }, enabled: !B.Running && items.Count > 0, icon: Ico.Trash),
        });
        UIElement body;
        if (items.Count == 0)
        {
            body = Kit.DropPrompt($"Arraste até {VideoBatch.MaxItems} vídeos ou uma pasta para cá", "ou clique para anexar · MP4, MOV, M4V, WebM, MKV e AVI", Pick);
        }
        else
        {
            var wrap = new WrapPanel();
            foreach (var item in items)
            {
                var tile = Tile(item, item.Id == B.SelectedID, !B.Running);
                tile.Margin = new Thickness(0, 0, 10, 10);
                wrap.Children.Add(tile);
            }
            body = U.V(4, wrap, U.Caption("Clique num vídeo para ver o antes e depois. Arraste mais vídeos para adicionar. As opções abaixo valem para todos."));
        }
        var card = U.Card(U.V(12, head, body));
        Kit.AcceptFiles(card, () => !B.Running, paths => B.Add(paths));
        return card;
    }

    private BitmapSource? Thumb(VideoBatch.Item item)
    {
        if (item.Thumb == null) return null;
        if (!_thumbs.TryGetValue(item.Id, out var img)) _thumbs[item.Id] = img = U.FromPng(item.Thumb);
        return img;
    }

    private FrameworkElement Tile(VideoBatch.Item item, bool selected, bool canRemove)
    {
        var g = new Grid { Width = 86, Height = 86, Cursor = System.Windows.Input.Cursors.Hand, Background = Brand.Black35 };
        if (Thumb(item) is BitmapSource img)
        {
            var i = new Image { Source = img, Stretch = Stretch.Uniform };
            RenderOptions.SetBitmapScalingMode(i, BitmapScalingMode.HighQuality);
            g.Children.Add(i);
        }
        else if (item.Info == null && item.Problem == null)
        {
            g.Children.Add(new ProgressBar { IsIndeterminate = true, Width = 40, Height = 4, Foreground = Brand.Red });
        }
        else
        {
            g.Children.Add(Kit.Icon(Ico.Video, 22));
        }
        g.Children.Add(new Border
        {
            CornerRadius = new CornerRadius(8),
            BorderBrush = selected ? Brand.Red : Brand.Stroke,
            BorderThickness = new Thickness(selected ? 2 : 1),
        });
        var kind = item.Status.Kind;
        var failed = kind == StoryBatch.StatusKind.Failed || item.Problem != null;
        var badge = failed ? Ico.Warning : kind switch
        {
            StoryBatch.StatusKind.Done => Ico.Check,
            StoryBatch.StatusKind.Cancelled => "−",
            _ => null,
        };
        if (badge != null)
        {
            g.Children.Add(new Border
            {
                Width = 18, Height = 18, CornerRadius = new CornerRadius(9), Margin = new Thickness(5),
                Background = failed ? Brand.Red : kind == StoryBatch.StatusKind.Done ? Brand.Success : Brand.Secondary,
                HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Bottom,
                Child = new TextBlock { Text = badge, FontFamily = badge[0] >= 0xE000 ? Kit.IconFont : U.Font, FontSize = 10, Foreground = Brushes.White, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
            });
        }
        var corner = kind == StoryBatch.StatusKind.Processing ? $"{(int)(item.Progress * 100)}%" : item.Info is { HasVideo: true } info ? VideoPlan.Clock(info.Duration) : null;
        if (corner != null)
        {
            g.Children.Add(new Border
            {
                Background = Kit.Soft(Colors.Black, 170), CornerRadius = new CornerRadius(5), Padding = new Thickness(5, 1, 5, 1), Margin = new Thickness(5),
                HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom, Child = U.T(corner, 10.5, bold: true, color: Brushes.White, wrap: false),
            });
        }
        if (canRemove)
        {
            var id = item.Id;
            g.Children.Add(U.CloseBadge(() => { _thumbs.Remove(id); B.Remove(id); }, "Remover da lista"));
        }
        g.ToolTip = item.FileName + (item.Info != null ? $"\n{VideoPlan.Describe(item.Info)}" : "") + $"\n{item.Problem ?? item.Status.Label}" + (item.Summary != null ? $"\n{item.Summary}" : "");
        var sel = item.Id;
        g.MouseLeftButtonUp += (_, _) => B.SelectedID = sel;
        return g;
    }

    // MARK: - Controles

    private static string Fmt(string format, double v) => string.Format(CultureInfo.InvariantCulture, format, v).Replace(".", ",");

    private UIElement SliderRow(string title, double value, (double Lo, double Hi) range, double step, string format, Action<VideoOptions, double> set)
    {
        var label = U.Caption(Fmt(format, value));
        var s = U.Slider(range.Lo, range.Hi, value, v =>
        {
            v = Math.Round(v, 2);
            label.Text = Fmt(format, v);
            Edit(o => set(o, v), rebuild: false);
        }, step);
        return Kit.SliderRow(title, s, label);
    }

    private CheckBox Toggle(string text, bool value, Action<VideoOptions, bool> set, string? hint = null, Brush? hintColor = null)
    {
        var c = U.Toggle(text, value, v => Edit(o => set(o, v)));
        if (hint != null) c.Content = U.V(2, U.T(text), U.Caption(hint, hintColor));
        return c;
    }

    private FrameworkElement Controls(VideoOptions o)
    {
        var s = new StackPanel();
        U.Add(s, U.Section("O que fazer",
            U.Segmented(VideoLabels.All<VideoMode>(), o.Mode, m => m.Label(), v => Edit(x => x.Mode = v)),
            U.Caption(o.Mode.Hint())), 0);
        if (o.Mode == VideoMode.Edit)
        {
            U.Add(s, PresetSection(), 14);
            U.Add(s, FinishSection(o), 14);
            U.Add(s, FormatSection(o), 14);
            U.Add(s, CoverSection(o), 14);
            U.Add(s, TextSection(o), 14);
            U.Add(s, EndSection(o), 14);
            U.Add(s, U.Section("Corte e ritmo",
                SliderRow("Tirar do início", o.TrimStart, VideoOptions.TrimRange, 0.1, "{0:0.0} s", (x, v) => x.TrimStart = v),
                SliderRow("Tirar do fim", o.TrimEnd, VideoOptions.TrimRange, 0.1, "{0:0.0} s", (x, v) => x.TrimEnd = v),
                SliderRow("Velocidade", o.Speed, VideoOptions.SpeedRange, 0.05, "{0:0.00}×", (x, v) => x.Speed = v),
                Kit.Stacked("Duração máxima", U.Segmented(VideoLabels.All<VideoLimit>(), o.Limit, l => l.Label(), v => Edit(x => x.Limit = v))),
                U.Caption(VideoLabels.LimitHint)), 14);
            U.Add(s, U.Section("Imagem",
                SliderRow("Brilho", o.Brightness, VideoOptions.AdjustRange, 1, "{0:+0;−0;0}%", (x, v) => x.Brightness = v),
                SliderRow("Contraste", o.Contrast, VideoOptions.AdjustRange, 1, "{0:+0;−0;0}%", (x, v) => x.Contrast = v),
                SliderRow("Saturação", o.Saturation, VideoOptions.AdjustRange, 1, "{0:+0;−0;0}%", (x, v) => x.Saturation = v),
                SliderRow("Tons médios", o.Gamma, VideoOptions.AdjustRange, 1, "{0:+0;−0;0}%", (x, v) => x.Gamma = v),
                Toggle("Mais nitidez", o.Sharpen, (x, v) => x.Sharpen = v),
                SliderRow("Zoom", o.Zoom, VideoOptions.ZoomRange, 1, "{0:0}%", (x, v) => x.Zoom = v),
                U.Caption(VideoLabels.ZoomHint),
                Toggle("Espelhar", o.Mirror, (x, v) => x.Mirror = v, VideoLabels.MirrorHint, o.Mirror ? Brand.Warning : null)), 14);
            U.Add(s, FilmSection(o), 14);
            U.Add(s, LogoSection(o), 14);
            U.Add(s, SoundSection(o), 14);
            U.Add(s, VoiceSection(o), 14);
        }
        U.Add(s, OutputSection(o), 14);
        s.IsEnabled = !B.Running;
        return s;
    }

    private Border FormatSection(VideoOptions o)
    {
        var rows = new List<UIElement?>
        {
            Kit.Stacked("Formato", U.Segmented(VideoLabels.All<VideoFormat>(), o.Format, f => f.Label(), v => Edit(x => x.Format = v))),
            U.Caption(o.Format.Hint()),
            Kit.Stacked("Enquadramento", U.Segmented(VideoLabels.All<VideoFit>(), o.Fit, f => f.Label(), v => Edit(x => x.Fit = v))),
            U.Caption(o.Fit.Hint()),
        };
        if (o.Fit == VideoFit.Solid)
        {
            rows.Add(ColorRow("Cor de fundo", o.BackColor, (x, c) => x.BackColor = c));
        }
        return U.Section("Formato e enquadramento", rows.ToArray());
    }

    private Border CoverSection(VideoOptions o)
    {
        var rows = new List<UIElement?> { Toggle("Capa no primeiro frame", o.CoverEnabled, (x, v) => x.CoverEnabled = v, VideoLabels.CoverHint) };
        if (o.CoverEnabled)
        {
            void Take(IEnumerable<string> paths)
            {
                var add = paths.Where(p => Paths.ImageExtensions.Contains(Paths.Ext(p))).ToList();
                if (add.Count > 0) Edit(x => x.CoverFiles = x.CoverFiles.Concat(add).Distinct().Take(VideoOptions.MaxCovers).ToList());
            }
            void PickCovers() => Take(Pickers.Images("Escolher capas"));
            UIElement area;
            if (o.CoverFiles.Count == 0)
            {
                area = Kit.DropPrompt("Arraste a imagem da capa para cá", $"ou clique para escolher · até {VideoOptions.MaxCovers} capas · JPG, PNG, WebP e HEIC", PickCovers, 110);
            }
            else
            {
                var wrap = new WrapPanel();
                foreach (var file in o.CoverFiles)
                {
                    var g = new Grid { Width = 78, Height = 78, Margin = new Thickness(0, 0, 10, 10), ToolTip = System.IO.Path.GetFileName(file) };
                    g.Children.Add(U.Thumb(file, 78, 200));
                    g.Children.Add(new Border { CornerRadius = new CornerRadius(8), BorderBrush = Brand.Stroke, BorderThickness = new Thickness(1), IsHitTestVisible = false });
                    var f = file;
                    g.Children.Add(U.CloseBadge(() => Edit(x => x.CoverFiles = x.CoverFiles.Where(p => p != f).ToList()), "Tirar esta capa"));
                    wrap.Children.Add(g);
                }
                area = U.V(6, wrap, U.Btn("Mais capas", PickCovers, enabled: o.CoverFiles.Count < VideoOptions.MaxCovers, icon: Ico.Add));
                ((FrameworkElement)((StackPanel)area).Children[1]).HorizontalAlignment = HorizontalAlignment.Left;
            }
            rows.Add(DropZone(area, Take));
            rows.Add(Kit.Stacked("Duração da capa", U.Segmented(VideoLabels.All<VideoCoverTime>(), o.CoverTime, t => t.Label(), v => Edit(x => x.CoverTime = v))));
            if (o.CoverFiles.Count > 1)
            {
                rows.Add(Kit.Stacked("Mais de uma capa", U.Segmented(VideoLabels.All<VideoCoverUse>(), o.CoverUse, u => u.Label(), v => Edit(x => x.CoverUse = v))));
                rows.Add(U.Caption(o.CoverUse.Hint()));
            }
            rows.Add(Toggle("Salvar a capa também em JPG", o.CoverImage, (x, v) => x.CoverImage = v, VideoLabels.CoverImageHint));
        }
        return U.Section("Capa", rows.ToArray());
    }

    private Border EndSection(VideoOptions o)
    {
        var rows = new List<UIElement?> { Toggle("Vídeo no final", o.EndEnabled, (x, v) => x.EndEnabled = v, VideoLabels.EndHint) };
        if (o.EndEnabled)
        {
            void Take(IEnumerable<string> paths)
            {
                var f = paths.FirstOrDefault(p => Paths.VideoExtensions.Contains(Paths.Ext(p)) || Paths.ImageExtensions.Contains(Paths.Ext(p)));
                if (f != null) Edit(x => x.EndFile = f);
            }
            void PickEnd()
            {
                if (Pickers.OpenFile("Escolher o vídeo do final", "Vídeos e imagens|*.mp4;*.mov;*.m4v;*.webm;*.mkv;*.avi;*.jpg;*.jpeg;*.png;*.webp;*.heic;*.heif|Todos os arquivos|*.*") is string f) Take(new[] { f });
            }
            rows.Add(DropZone(o.EndFile == null
                ? Kit.DropPrompt("Arraste o vídeo ou a imagem do final para cá", "ou clique para escolher", PickEnd, 110)
                : FileRow(o.EndFile, Paths.ImageExtensions.Contains(Paths.Ext(o.EndFile)) ? Ico.Picture : Ico.Video, PickEnd, () => Edit(x => x.EndFile = null)), Take));
            if (o.EndFile != null && Paths.ImageExtensions.Contains(Paths.Ext(o.EndFile)))
                rows.Add(U.Labeled("Segundos na tela", Kit.Counter(o.EndSeconds, VideoOptions.EndSecondsMin, VideoOptions.EndSecondsMax, v => Edit(x => x.EndSeconds = v)), 160));
            rows.Add(Kit.Stacked("Passagem", U.Segmented(VideoLabels.All<VideoJoin>(), o.Join, j => j.Label(), v => Edit(x => x.Join = v))));
        }
        return U.Section("Final", rows.ToArray());
    }

    private Border LogoSection(VideoOptions o)
    {
        var rows = new List<UIElement?> { Toggle("Logo ou selo por cima", o.LogoEnabled, (x, v) => x.LogoEnabled = v, VideoLabels.LogoHint) };
        if (o.LogoEnabled)
        {
            void Take(IEnumerable<string> paths)
            {
                if (paths.FirstOrDefault(p => Paths.ImageExtensions.Contains(Paths.Ext(p))) is string f) Edit(x => x.LogoFile = f);
            }
            void PickLogo()
            {
                if (Pickers.OpenFile("Escolher o logo ou selo", "Imagens|*.png;*.webp;*.jpg;*.jpeg;*.heic|Todos os arquivos|*.*") is string f) Take(new[] { f });
            }
            rows.Add(DropZone(o.LogoFile == null
                ? Kit.DropPrompt("Arraste a imagem para cá", "ou clique para escolher · de preferência PNG com fundo transparente", PickLogo, 110)
                : FileRow(o.LogoFile, Ico.Picture, PickLogo, () => Edit(x => x.LogoFile = null)), Take));
            rows.Add(U.Labeled("Posição", U.Combo(VideoLabels.All<VideoLogoPlace>(), o.LogoPlace, p => p.Label(), v => Edit(x => x.LogoPlace = v), 180), 90));
            rows.Add(SliderRow("Tamanho", o.LogoSize, VideoOptions.LogoSizeRange, 1, "{0:0}% da largura", (x, v) => x.LogoSize = v));
            rows.Add(SliderRow("Opacidade", o.LogoOpacity, VideoOptions.LogoOpacityRange, 1, "{0:0}%", (x, v) => x.LogoOpacity = v));
            if (o.Format is VideoFormat.Story or VideoFormat.Original)
                rows.Add(Toggle("Manter na área segura", o.LogoSafe, (x, v) => x.LogoSafe = v, VideoLabels.LogoSafeHint));
        }
        return U.Section("Logo ou selo", rows.ToArray());
    }

    private Border SoundSection(VideoOptions o)
    {
        var rows = new List<UIElement?>
        {
            U.Segmented(VideoLabels.All<VideoSound>(), o.Sound, v => v.Label(), v => Edit(x => x.Sound = v)),
            U.Caption(o.Sound.Hint()),
        };
        if (o.UsesMusic)
        {
            void Take(IEnumerable<string> paths)
            {
                var add = paths.Where(p => VideoOptions.MusicExtensions.Contains(Paths.Ext(p))).ToList();
                if (add.Count > 0) Edit(x => x.MusicFiles = x.MusicFiles.Concat(add).Distinct().Take(VideoOptions.MaxMusics).ToList());
            }
            string? AskMusic() => Pickers.OpenFile("Escolher a trilha", "Áudio|*.mp3;*.m4a;*.wav;*.aac;*.flac;*.ogg;*.mp4;*.mov|Todos os arquivos|*.*");
            void PickMusic() { if (AskMusic() is string f) Take(new[] { f }); }
            foreach (var file in o.MusicFiles)
            {
                var old = file;
                rows.Add(FileRow(old, Ico.Music, () =>
                {
                    if (AskMusic() is string f && VideoOptions.MusicExtensions.Contains(Paths.Ext(f))) Edit(x => x.MusicFiles = x.MusicFiles.Select(m => m == old ? f : m).Distinct().ToList());
                }, () => Edit(x => x.MusicFiles = x.MusicFiles.Where(m => m != old).ToList())));
            }
            if (o.MusicFiles.Count < VideoOptions.MaxMusics)
                rows.Add(DropZone(Kit.DropPrompt(o.MusicFiles.Count == 0 ? "Arraste a trilha para cá" : "Mais uma trilha para testar",
                    "ou clique para escolher · MP3, M4A, WAV, AAC, FLAC e OGG", PickMusic, 110), Take));
            rows.Add(U.Caption(VideoLabels.MusicHint));
            rows.Add(SliderRow("Volume da trilha", o.MusicVolume, VideoOptions.MusicRange, 1, "{0:0}%", (x, v) => x.MusicVolume = v));
        }
        if (o.Sound != VideoSound.Mute) rows.Add(Toggle("Nivelar o volume", o.LevelSound, (x, v) => x.LevelSound = v, VideoLabels.LevelHint));
        return U.Section("Som", rows.ToArray());
    }

    private Border OutputSection(VideoOptions o)
    {
        var rows = new List<UIElement?>();
        if (o.Mode == VideoMode.Edit)
        {
            rows.Add(Toggle("Limpar hash e metadados", o.CleanMetadata, (x, v) => x.CleanMetadata = v,
                o.CleanMetadata ? VideoLabels.CleanOnHint : VideoLabels.CleanOffHint, o.CleanMetadata ? null : Brand.Warning));
            rows.Add(Kit.Stacked("Qualidade", U.Segmented(VideoLabels.All<VideoQuality>(), o.Quality, q => q.Label(), v => Edit(x => x.Quality = v))));
            rows.Add(U.Caption(o.Quality.Hint()));
            rows.Add(Kit.Stacked("Quadros por segundo", U.Segmented(VideoLabels.All<VideoRate>(), o.Rate, r => r.Label(), v => Edit(x => x.Rate = v))));
        }
        rows.Add(U.Labeled("Nomes", U.Combo(VideoLabels.All<VideoNaming>(), o.Naming, n => n.Label(), v => Edit(x => x.Naming = v), 200), 90));
        var example = U.Caption("");
        void UpdateExample() => example.Text = "Exemplo: " + VideoNames.Base(1, Math.Max(B.Items.Count, 1), B.Options,
            System.IO.Path.GetFileNameWithoutExtension(B.Items.FirstOrDefault()?.Path ?? "criativo"), VideoNames.Tail(B.Options, new VideoVersion())) + ".mp4";
        example.FontFamily = new FontFamily("Cascadia Mono, Consolas");
        if (o.Naming == VideoNaming.Sequential)
        {
            var prefix = U.Field(o.Prefix, v => { Edit(x => x.Prefix = v, rebuild: false); UpdateExample(); }, "video");
            prefix.Width = 200;
            rows.Add(U.Labeled("Prefixo", prefix, 90));
        }
        UpdateExample();
        rows.Add(example);
        var folder = B.OutputFolder;
        rows.Add(Kit.FieldlessRow(U.V(2, U.T(folder != null ? System.IO.Path.GetFileName(folder.TrimEnd('\\', '/')) : "Nenhuma pasta escolhida"),
            folder != null ? U.Caption(folder) : null,
            U.Caption("Cada lote cria uma pasta videos_data_hora dentro dela.")),
            U.Btn("Escolher pasta…", () =>
            {
                if (Pickers.Folder("Pasta de saída dos vídeos", B.OutputFolder) is string f) { B.SetOutputFolder(f); Rerender(); }
            })));
        return U.Section("Saída", rows.ToArray());
    }

    /// <summary>Área que também aceita arquivo arrastado (capa, final, logo e trilha).</summary>
    private static Border DropZone(UIElement child, Action<IEnumerable<string>> take)
    {
        var b = new Border { Child = child, Background = Brushes.Transparent, BorderThickness = new Thickness(1), BorderBrush = Brushes.Transparent, CornerRadius = new CornerRadius(12) };
        Kit.AcceptFiles(b, () => !B.Running, paths => take(paths));
        return b;
    }

    private static UIElement FileRow(string path, string icon, Action change, Action remove)
    {
        var name = U.T(System.IO.Path.GetFileName(path), wrap: false);
        name.VerticalAlignment = VerticalAlignment.Center;
        name.MaxWidth = 300;
        var tile = Kit.IconTile(icon, 32);
        var row = U.Row(new UIElement[] { tile, name }, new UIElement[] { U.Btn("Trocar", change), U.Btn("", remove, tooltip: "Tirar", icon: Ico.Close) });
        row.ToolTip = path;
        return row;
    }

    // MARK: - Prévia

    private void FillPreview()
    {
        var o = B.Options;
        var item = B.Selected;
        var s = new StackPanel();
        U.Add(s, U.Row(new UIElement?[] { U.T("Antes / Depois", 15, bold: true) }, new UIElement?[]
        {
            B.PreviewLoading ? new ProgressBar { IsIndeterminate = true, Width = 30, Height = 4, Foreground = Brand.Red } : null,
        }), 0);
        var watch = U.Btn("Assistir prévia", () => VideoPreviewWindow.Open(Window.GetWindow(this)), primary: true, icon: Ico.Play,
            tooltip: "Monta uma versão leve do vídeo selecionado, com capa, final e som, e toca aqui no app",
            enabled: item?.Info != null && item.Problem == null && !B.Running && o.Missing == null);
        watch.HorizontalAlignment = HorizontalAlignment.Stretch;
        watch.Padding = new Thickness(12, 9, 12, 9);
        U.Add(s, watch, 10);
        var bottom = new StackPanel();
        var showTime = false;
        if (item != null)
        {
            var moments = new List<VideoMoment>();
            if (o.Covers.Count > 0) moments.Add(VideoMoment.Cover);
            moments.Add(VideoMoment.Main);
            if (o.UsesEnd && o.EndFile != null) moments.Add(VideoMoment.End);
            if (moments.Count > 1)
                U.Add(s, U.Segmented(moments, B.PreviewMoment, m => m switch { VideoMoment.Cover => "Capa", VideoMoment.Main => "Vídeo", _ => "Final" }, v => B.PreviewMoment = v), 10);
            var size = item.Info is { HasVideo: true } info ? VideoPlan.Size(o, info) : (W: 1080, H: 1920);
            if (o.Mode == VideoMode.Clean && item.Info != null) size = (item.Info.Width, item.Info.Height);
            var wide = size.W > size.H;
            if (_before.Png != B.PreviewBefore) _before = (B.PreviewBefore, U.FromPng(B.PreviewBefore));
            if (_after.Png != B.PreviewAfter) _after = (B.PreviewAfter, U.FromPng(B.PreviewAfter));
            var safe = o.Mode == VideoMode.Edit && VideoPlan.HasSafeArea(size);
            var waiting = B.PreviewLoading;
            var panes = new UIElement[]
            {
                Pane("Antes", _before.Image, wide, false, waiting),
                Pane(o.Mode == VideoMode.Clean ? "Depois (igual)" : $"Depois · {size.W}×{size.H}", _after.Image, wide, safe && _safeArea, waiting),
            };
            U.Add(s, wide ? U.V(10, panes) : U.H(10, panes), 10);

            showTime = B.PreviewMoment == VideoMoment.Main && item.Info is { HasVideo: true };
            if (item.Info is VideoInfo i)
            {
                var end = o.Mode == VideoMode.Clean ? i.Duration : Math.Max(0.1, (i.Duration - o.TrimStart - o.TrimEnd) / o.Speed);
                _settingTime = true;
                _time.Maximum = Math.Max(0.1, end);
                _time.Value = Math.Min(B.PreviewTime, _time.Maximum);
                _timeLabel.Text = VideoPlan.Clock(_time.Value);
                _settingTime = false;
            }
            if (o.Versions > 1 && o.Versions <= VideoOptions.MaxVersions)
            {
                var shown = Math.Clamp(B.PreviewVersion, 1, o.Versions);
                U.Add(bottom, U.H(8,
                    U.Btn("−", () => B.PreviewVersion = Math.Max(1, shown - 1), enabled: shown > 1, tooltip: "Versão anterior"),
                    U.Btn("+", () => B.PreviewVersion = Math.Min(o.Versions, shown + 1), enabled: shown < o.Versions, tooltip: "Próxima versão")), 8);
                U.Add(bottom, U.Caption($"Versão {shown} de {o.Versions}: {o.VersionLabel(o.VersionList[shown - 1])}"), 4);
            }
            if (safe)
            {
                U.Add(bottom, U.Toggle("Mostrar área segura da Meta", _safeArea, v => { _safeArea = v; FillPreview(); }), 8);
                if (_safeArea) U.Add(bottom, U.Caption(VideoLabels.SafeAreaHint), 6);
            }
            var name = U.Caption(item.FileName);
            name.TextTrimming = TextTrimming.CharacterEllipsis;
            name.TextWrapping = TextWrapping.NoWrap;
            U.Add(bottom, name, 8);
            if (item.Info != null) U.Add(bottom, U.T("Original: " + VideoPlan.Describe(item.Info), 10.5, color: Brand.Secondary), 4);
            if (B.PreviewSummary.Length > 0) U.Add(bottom, U.T("Resultado: " + B.PreviewSummary, 10.5, color: Brand.Secondary), 4);
            foreach (var n in B.PreviewNotes) U.Add(bottom, U.Warning(n), 6);
            var error = item.Problem ?? B.PreviewError ?? (item.Status.Kind == StoryBatch.StatusKind.Failed ? item.Status.Message : null);
            if (error != null) U.Add(bottom, U.Error(error), 6);
        }
        else
        {
            var t = U.T("Adicione vídeos para ver o antes e depois com as configurações atuais.", color: Brand.Secondary);
            t.MinHeight = 200;
            t.Margin = new Thickness(0, 10, 0, 0);
            s.Children.Add(t);
        }
        _previewTop.Content = s;
        _moment.Visibility = showTime ? Visibility.Visible : Visibility.Collapsed;
        _previewBottom.Content = bottom;
    }

    private static UIElement Pane(string title, ImageSource? image, bool wide, bool safeArea, bool waiting)
    {
        double w = wide ? 284 : 136, h = wide ? 160 : 242;
        var g = new Grid { Width = w, Height = h, Background = Brushes.Black };
        if (image != null)
        {
            var img = new Image { Source = image, Stretch = Stretch.Uniform };
            RenderOptions.SetBitmapScalingMode(img, BitmapScalingMode.HighQuality);
            g.Children.Add(img);
            if (safeArea) g.Children.Add(SafeArea(w, h));
        }
        else if (waiting)
        {
            g.Children.Add(new ProgressBar { IsIndeterminate = true, Width = 40, Height = 4, Foreground = Brand.Red });
        }
        var frame = new Border { CornerRadius = new CornerRadius(6), BorderBrush = Brand.Stroke, BorderThickness = new Thickness(1), Child = g, ClipToBounds = true };
        var cap = U.T(title, 10.5, color: Brand.Secondary);
        cap.HorizontalAlignment = HorizontalAlignment.Center;
        return U.V(4, frame, cap);
    }

    /// <summary>Faixas que a Meta cobre em 9:16: 14% em cima, 35% embaixo e 6% de cada lado.</summary>
    private static Canvas SafeArea(double w, double h)
    {
        var c = new Canvas { Width = w, Height = h, IsHitTestVisible = false };
        var fill = Kit.Soft(Brand.RedColor, 90);
        void Band(double x, double y, double bw, double bh)
        {
            var r = new Rectangle { Width = bw, Height = bh, Fill = fill };
            Canvas.SetLeft(r, x);
            Canvas.SetTop(r, y);
            c.Children.Add(r);
        }
        double top = h * 0.14, bottom = h * 0.35, side = w * 0.06;
        Band(0, 0, w, top);
        Band(0, h - bottom, w, bottom);
        Band(0, top, side, h - top - bottom);
        Band(w - side, top, side, h - top - bottom);
        return c;
    }

    // MARK: - Processar

    private UIElement RunCard()
    {
        var left = new StackPanel();
        U.Add(left, U.T(StatusTitle(), 15, bold: true), 0);
        if (B.Running) U.Add(left, U.Caption("Dá para trocar de aba enquanto roda."), 3);
        else if (B.Items.Count > 0 && B.Blocker is string why) U.Add(left, U.Caption(why, Brand.Warning), 3);
        else if (B.Items.Count > 0 && B.WrittenOutputs == 0 && B.Options is { Versions: > 1 } o) U.Add(left, U.Caption($"Cada vídeo sai em {o.VersionsText}. Total: {B.Items.Count * o.Versions} arquivos."), 3);
        if (B.FailedCount > 0) U.Add(left, U.Caption($"{B.FailedCount} com erro — passe o mouse na miniatura para ver o motivo", Brand.Red), 3);
        if (B.LastRunFolder is string lf && !B.Running && B.WrittenOutputs > 0)
        {
            var where = U.Caption(lf);
            where.TextWrapping = TextWrapping.NoWrap;
            where.TextTrimming = TextTrimming.CharacterEllipsis;
            where.ToolTip = lf;
            U.Add(left, where, 3);
        }
        var right = new List<UIElement>();
        if (B.Running)
        {
            right.Add(U.Btn(B.Cancelling ? "Cancelando…" : "■ Cancelar", B.Cancel, enabled: !B.Cancelling));
        }
        else
        {
            if (B.LastRunFolder is string folder && B.WrittenOutputs > 0)
            {
                right.Add(U.Btn("📁 Abrir pasta", () => Shell.Open(folder)));
                if (B.Report.Count > 0) right.Add(U.Btn("Relatório", () => VideoReportWindow.Open(Window.GetWindow(this)), icon: Ico.List));
                right.Add(U.Btn(B.Zipping ? "Compactando…" : "🗜 Baixar Tudo (.ZIP)", async () =>
                {
                    var name = System.IO.Path.GetFileName(folder.TrimEnd('\\', '/')) + ".zip";
                    if (Pickers.SaveFile("Salvar o .zip", name, "Arquivo ZIP (*.zip)|*.zip") is string target)
                    {
                        var error = await B.MakeZip(target);
                        if (error == null) Shell.Reveal(target);
                        else Alert("Baixar Tudo (.ZIP)", $"Não consegui criar o ZIP: {error}");
                    }
                }, enabled: !B.Zipping));
            }
            right.Add(U.Btn("▶ Processar lote", () => _ = B.Start(), primary: true, enabled: B.Items.Count > 0 && B.Blocker == null));
        }
        // os botões ficam à direita e o texto ocupa o resto, quebrando a linha quando a janela é estreita
        var buttons = U.Stack(Orientation.Horizontal, 8, right);
        var bar = Kit.FieldlessRow(left, buttons);
        buttons.VerticalAlignment = VerticalAlignment.Center;
        buttons.Margin = new Thickness(16, 0, 0, 0);
        var s = U.V(10, bar);
        if (B.Running || B.ProcessedOutputs > 0) s.Children.Add(U.Progress(B.OverallProgress));
        return s;
    }

    private static string StatusTitle()
    {
        var total = B.Items.Count;
        if (B.Running)
            return B.TotalOutputs > total ? $"{B.ProcessedOutputs} de {B.TotalOutputs} arquivos processados" : $"{B.ProcessedOutputs} de {total} vídeos processados";
        if (B.FinishedCount > 0)
            return B.TotalOutputs > total ? $"{B.WrittenOutputs} de {B.TotalOutputs} arquivos prontos" : $"{B.DoneCount} de {total} vídeos prontos";
        return total == 0 ? "Nenhum vídeo na lista" : $"{total} vídeo(s) na lista";
    }
}
