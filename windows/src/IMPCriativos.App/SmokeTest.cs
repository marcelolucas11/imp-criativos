using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using IMPCriativos.App.UI;
using IMPCriativos.App.Views;
using IMPCriativos.Core.Models;
using IMPCriativos.Core.Providers;
using IMPCriativos.Core.Story;
using IMPCriativos.Core.Storage;
using IMPCriativos.Core.Video;
using SkiaSharp;

namespace IMPCriativos.App;

/// <summary>
/// Teste de fumaça do CI (<c>"IMP Criativos.exe" --smoke-test pasta</c>): abre cada tela com dados de exemplo,
/// salva uma captura PNG de cada uma, roda o Camuflador em 3 imagens geradas e confere 1080×1920, sem EXIF/GPS/XMP
/// e o mesmo arquivo para a mesma semente. Usa uma pasta de dados própria (não mexe nos dados de ninguém).
/// </summary>
public static class SmokeTest
{
    private static readonly List<string> Report = new();
    private static int _failures;

    public static int Run(string folder)
    {
        folder = Path.GetFullPath(folder);
        Directory.CreateDirectory(folder);
        var data = Path.Combine(folder, "dados");
        if (Directory.Exists(data)) Directory.Delete(data, true);
        Paths.OverrideRoot(data);
        Environment.SetEnvironmentVariable("IMP_CRIATIVOS_DATA", data);

        var code = 1;
        var app = new App { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.Startup += async (_, _) =>
        {
            try
            {
                app.ThemeMode = ThemeMode.Dark;
                Theme.Apply(app);
                App.ConfigureServices();
                App.SkipQuitConfirmation = true;
                await Steps(folder);
                code = _failures == 0 ? 0 : 1;
            }
            catch (Exception e)
            {
                Fail($"exceção: {e}");
                code = 1;
            }
            File.WriteAllLines(Path.Combine(folder, "resultado.txt"), Report);
            foreach (var line in Report) Console.WriteLine(line);
            Environment.Exit(code);
        };
        app.Run();
        return code;
    }

    private static void Ok(string text) => Report.Add("OK    " + text);

    private static void Fail(string text)
    {
        _failures++;
        Report.Add("FALHA " + text);
    }

    private static void Check(bool condition, string text)
    {
        if (condition) Ok(text); else Fail(text);
    }

    private static async Task Pump(int ms = 300)
    {
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        await Task.Delay(ms);
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
    }

    private static async Task WaitFor(Func<bool> condition, int timeoutMs = 30000)
    {
        var until = DateTime.UtcNow.AddMilliseconds(timeoutMs);
        while (!condition() && DateTime.UtcNow < until) await Pump(150);
    }

    private static void Capture(Window w, string path)
    {
        w.UpdateLayout();
        var dpi = VisualTreeHelper.GetDpi(w);
        var element = (FrameworkElement)w.Content;
        var width = (int)Math.Ceiling(element.ActualWidth * dpi.DpiScaleX);
        var height = (int)Math.Ceiling(element.ActualHeight * dpi.DpiScaleY);
        var rtb = new RenderTargetBitmap(Math.Max(width, 1), Math.Max(height, 1), 96 * dpi.DpiScaleX, 96 * dpi.DpiScaleY, PixelFormats.Pbgra32);
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            dc.DrawRectangle(Brand.Background, null, new Rect(0, 0, element.ActualWidth, element.ActualHeight));
            dc.DrawRectangle(new VisualBrush(element), null, new Rect(0, 0, element.ActualWidth, element.ActualHeight));
        }
        rtb.Render(visual);
        var enc = new PngBitmapEncoder();
        enc.Frames.Add(BitmapFrame.Create(rtb));
        using (var fs = File.Create(path)) enc.Save(fs);

        // prévia pequena em JPEG (o smoke.ps1 imprime no log, para conferir sem baixar o artefato)
        var previews = Path.Combine(Path.GetDirectoryName(path)!, "..", "previas");
        Directory.CreateDirectory(previews);
        var small = new TransformedBitmap(rtb, new ScaleTransform(0.6 / dpi.DpiScaleX, 0.6 / dpi.DpiScaleY));
        var jpg = new JpegBitmapEncoder { QualityLevel = 72 };
        jpg.Frames.Add(BitmapFrame.Create(small));
        using var js = File.Create(Path.Combine(previews, Path.GetFileNameWithoutExtension(path) + ".jpg"));
        jpg.Save(js);
    }

    /// <summary>Imagem de teste: degradê, faixas e blocos de "texto" de alto contraste.</summary>
    private static string MakeImage(string folder, int index, int w, int h)
    {
        using var bmp = new SKBitmap(w, h);
        using var canvas = new SKCanvas(bmp);
        var hue = index * 110f;
        using (var shader = SKShader.CreateLinearGradient(new SKPoint(0, 0), new SKPoint(w, h),
                   new[] { SKColor.FromHsl(hue, 70, 40), SKColor.FromHsl(hue + 60, 80, 60) }, SKShaderTileMode.Clamp))
        using (var p = new SKPaint { Shader = shader })
            canvas.DrawRect(0, 0, w, h, p);
        using var white = new SKPaint { Color = SKColors.White, IsAntialias = true };
        using var black = new SKPaint { Color = SKColors.Black, IsAntialias = true };
        for (var i = 0; i < 6; i++)
        {
            canvas.DrawRoundRect(new SKRect(w * 0.08f, h * (0.15f + i * 0.1f), w * (0.5f + i * 0.06f), h * (0.2f + i * 0.1f)), 8, 8, i % 2 == 0 ? white : black);
        }
        canvas.DrawCircle(w * 0.75f, h * 0.8f, Math.Min(w, h) * 0.12f, white);
        var path = Path.Combine(folder, $"criativo_{index + 1}.{(index == 1 ? "png" : "jpg")}");
        using var image = SKImage.FromBitmap(bmp);
        using var encoded = index == 1 ? image.Encode(SKEncodedImageFormat.Png, 100) : image.Encode(SKEncodedImageFormat.Jpeg, 92);
        File.WriteAllBytes(path, encoded.ToArray());
        return path;
    }

    private static async Task Steps(string folder)
    {
        var shots = Path.Combine(folder, "capturas");
        Directory.CreateDirectory(shots);
        var inputs = Path.Combine(folder, "entrada");
        Directory.CreateDirectory(inputs);
        var images = new[] { MakeImage(inputs, 0, 1080, 1350), MakeImage(inputs, 1, 1200, 1200), MakeImage(inputs, 2, 1920, 1080) };
        Ok($"3 imagens de teste geradas em {inputs}");

        // dados de exemplo: um cliente e um lote com a limpeza pronta
        var model = AppModel.Shared;
        var client = model.Clients.Clients.FirstOrDefault() ?? ClientProfile.Example;
        if (model.Clients.Clients.Count == 0) model.Clients.Save(client);
        var job = model.Jobs.CreateJob("Lote de exemplo", client, inputs, images, 2, ProviderKind.Gemini, ProviderKind.Gemini, ProviderKind.Gemini,
            OutputSizeMode.Original, OutputFormat.Png, verifyText: true);
        model.Jobs.Update(job.Id, j =>
        {
            j.State = JobState.Review;
            foreach (var item in j.Items)
            {
                item.CleanStatus = StepStatus.Done;
                item.CleanedFile = item.OriginalFile;
                item.CleanReview = ReviewStatus.Approved;
                foreach (var v in item.Variations) v.Status = StepStatus.Pending;
            }
            if (j.Items.Count > 0 && j.Items[0].Variations.Count > 0)
            {
                var v = j.Items[0].Variations[0];
                v.Status = StepStatus.Failed;
                v.Error = "A IA está ocupada (503). Tente de novo em alguns minutos.";
                v.ErrorKind = AIErrorKind.Temporary;
            }
        });
        AppLog.Info(LogCategory.Sistema, "Teste de fumaça iniciado.");
        AppLog.Warning(LogCategory.Lote, "Exemplo de alerta.", jobID: job.Id, jobName: job.Name);
        AppLog.Error(LogCategory.Lote, "Exemplo de erro.", details: "detalhes técnicos de exemplo", jobID: job.Id, jobName: job.Name);
        Ok("prompts, lote e histórico de exemplo criados");

        // Camuflador: 3 imagens, pasta de saída e preview
        var batch = StoryBatch.Shared;
        batch.Edit(o =>
        {
            o.Intensity = StoryIntensity.Normal;
            o.SetLinesEnabled(true);
            o.SelectTexturePreset(StoryTexturePreset.Balanced);
        });
        var outFolder = Path.Combine(folder, "stories");
        Directory.CreateDirectory(outFolder);
        batch.SetOutputFolder(outFolder);
        batch.Add(images);
        Check(batch.Items.Count == 3, $"Camuflador aceitou as 3 imagens ({batch.Items.Count})");

        // Editor de vídeo: 3 vídeos fabricados, duas capas, vídeo no final e logo
        var videos = await MakeVideos(inputs);
        var editor = VideoBatch.Shared;
        var videoOut = Path.Combine(folder, "videos");
        Directory.CreateDirectory(videoOut);
        editor.SetOutputFolder(videoOut);

        Check(HelpGuide.Topics.Length > 0, "tutorial carregado");
        var window = new MainWindow { Width = 1360, Height = 900, WindowStartupLocation = WindowStartupLocation.Manual, Left = 0, Top = 0 };
        window.Show();
        await Pump(800);

        var screens = new (string Name, SidebarItem Item)[]
        {
            ("01-inicio", new SidebarItem.Home()),
            ("02-novo-lote", new SidebarItem.NewJob()),
            ("03-limpar-logo", new SidebarItem.CleanOnly()),
            ("04-camuflador", new SidebarItem.StoryOptimizer()),
            ("11-editor-de-video-vazio", new SidebarItem.VideoEditor()),
            ("05-lote", new SidebarItem.JobItem(job.Id)),
            ("07-historico", new SidebarItem.Logs()),
            ("08-config-geral", new SidebarItem.Settings()),
            ("08-config-ia", new SidebarItem.Settings(SettingsTab.Ai)),
            ("08-config-desempenho", new SidebarItem.Settings(SettingsTab.Performance)),
            ("08-config-atualizacoes", new SidebarItem.Settings(SettingsTab.Updates)),
            ("08-config-como-usar", new SidebarItem.Settings(SettingsTab.Help)),
        };
        foreach (var (name, item) in screens)
        {
            try
            {
                model.Selection = item;
                await Pump(900);
                if (item is SidebarItem.StoryOptimizer)
                {
                    await WaitFor(() => !batch.PreviewLoading && batch.PreviewAfter != null);
                    await Pump(600);
                    // trocar uma opção redesenha a tela inteira
                    window.CurrentPage!.Rerender();
                    await Pump(300);
                    Ok("Camuflador redesenhado depois de trocar uma opção");
                    Capture(window, Path.Combine(shots, name + ".png"));
                    batch.Edit(o => o.SelectTexturePreset(StoryTexturePreset.Custom));
                    window.CurrentPage!.Rerender();
                    Scroll(window, 0.55);
                    await Pump(500);
                    Capture(window, Path.Combine(shots, name + "-sliders.png"));
                    batch.Edit(o => o.SelectTexturePreset(StoryTexturePreset.Balanced));
                    Ok($"tela {name} aberta e capturada");
                    continue;
                }
                Capture(window, Path.Combine(shots, name + ".png"));
                Ok($"tela {name} aberta e capturada");
            }
            catch (Exception e)
            {
                Fail($"tela {name}: {e.Message}");
            }
        }

        // Novo lote com imagens anexadas, e a janela Prompts de variação (não modal, para capturar)
        try
        {
            var form = (NewJobView)MainWindow.Create(new SidebarItem.NewJob());
            form.AttachForTest(images);
            model.Selection = new SidebarItem.NewJob();
            await Pump(900);
            Capture(window, Path.Combine(shots, "02-novo-lote-com-imagens.png"));
            Check(form.FileCount == images.Length, $"Novo lote aceitou {images.Length} imagens ({form.FileCount})");
            model.Selection = new SidebarItem.Home();
            await Pump(300);
            model.Selection = new SidebarItem.NewJob();
            await Pump(300);
            Check(((NewJobView)MainWindow.Create(new SidebarItem.NewJob())).FileCount == images.Length, "Novo lote mantém as imagens ao trocar de aba");

            var prompts = new PromptsWindow(client.Id) { Owner = window, Left = 0, Top = 0, WindowStartupLocation = WindowStartupLocation.Manual };
            prompts.Show();
            await Pump(900);
            Capture(prompts, Path.Combine(shots, "06-prompts.png"));
            prompts.Close();
            Ok("Prompts de variação aberto e capturado");
        }
        catch (Exception e)
        {
            Fail($"novo lote e prompts: {e.Message}");
        }

        // inspetor Antes / Depois (não modal, para capturar)
        try
        {
            var inspector = new StoryInspectorWindow { Owner = window, Left = 0, Top = 0, WindowStartupLocation = WindowStartupLocation.Manual };
            inspector.Show();
            await WaitFor(() => !batch.PreviewLoading && batch.InspectOriginal != null && batch.PreviewAfter != null);
            await Pump(700);
            Capture(inspector, Path.Combine(shots, "09-inspecionar-antes-depois.png"));
            inspector.Close();
            Ok("inspetor Antes / Depois aberto e capturado");
        }
        catch (Exception e)
        {
            Fail($"inspetor: {e.Message}");
        }

        // processa o lote do Camuflador
        await batch.Start();
        await WaitFor(() => !batch.Running, 120000);
        Check(batch.DoneCount == 3, $"Camuflador processou as 3 imagens ({batch.DoneCount} prontas, {batch.FailedCount} com erro)");
        model.Selection = new SidebarItem.StoryOptimizer();
        await Pump(900);
        Capture(window, Path.Combine(shots, "10-camuflador-pronto.png"));

        var outputs = batch.Items.Select(i => i.Output).Where(o => o != null).Cast<string>().ToList();
        foreach (var output in outputs)
        {
            var bytes = File.ReadAllBytes(output);
            using var decoded = SKBitmap.Decode(bytes);
            Check(decoded != null && decoded.Width == 1080 && decoded.Height == 1920, $"{Path.GetFileName(output)}: 1080×1920");
            var segments = StoryOptimizer.JpegSegments(bytes).Select(s => s.Marker).ToList();
            Check(!segments.Contains("E1"), $"{Path.GetFileName(output)}: sem EXIF/GPS/XMP (APP1)");
            Check(!segments.Contains("ED") && !segments.Contains("FE"), $"{Path.GetFileName(output)}: sem IPTC nem comentário");
            Check(segments.Contains("E2"), $"{Path.GetFileName(output)}: com perfil sRGB (APP2)");
        }

        // beta.37: os outros formatos de saída, clicando nos botões da tela
        var expected = new Dictionary<StorySize, (int W, int H)[]>
        {
            [StorySize.Feed] = new[] { (1080, 1350), (1080, 1350), (1080, 1350) },
            [StorySize.Square] = new[] { (1080, 1080), (1080, 1080), (1080, 1080) },
            [StorySize.Original] = new[] { (1080, 1350), (1200, 1200), (1920, 1080) },
        };
        foreach (var (size, sizes) in expected)
        {
            try
            {
                Check(ClickButton(window, size.Label()) && batch.Options.Size == size, $"clicar em {size.Label()} troca o formato do Camuflador");
                await WaitFor(() => !batch.PreviewLoading && batch.PreviewAfter != null);
                await Pump(500);
                Check(batch.PreviewAfter is StoryImage pre && (pre.Width, pre.Height) == sizes[0], $"prévia em {size.Label()}");
                Capture(window, Path.Combine(shots, $"10-camuflador-{size.ToString().ToLowerInvariant()}.png"));
                await batch.Start();
                await WaitFor(() => !batch.Running, 120000);
                Check(batch.LastRunFolder?.EndsWith(size.FolderSuffix()) == true, $"pasta do lote: {Path.GetFileName(batch.LastRunFolder)}");
                for (var i = 0; i < sizes.Length; i++)
                {
                    using var image = batch.Items[i].Output is string file ? SKBitmap.Decode(file) : null;
                    Check(image != null && (image.Width, image.Height) == sizes[i], $"{size.Label()}, imagem {i + 1}: {image?.Width}×{image?.Height}");
                }
            }
            catch (Exception e)
            {
                Fail($"formato {size.Label()}: {e.Message}");
            }
        }
        Check(ClickButton(window, "9:16") && batch.Options.Size == StorySize.Story, "clicar em 9:16 volta o formato do Camuflador");

        // mesma semente → mesmo arquivo
        var options = batch.Options;
        var p = StoryParams.Sample(options, 424242UL);
        var a = Path.Combine(folder, "mesma-semente-a.jpg");
        var b = Path.Combine(folder, "mesma-semente-b.jpg");
        StoryOptimizer.Process(images[0], options, p, a);
        StoryOptimizer.Process(images[0], options, StoryParams.Sample(options, 424242UL), b);
        Check(File.ReadAllBytes(a).AsSpan().SequenceEqual(File.ReadAllBytes(b)), "mesma semente gera o mesmo arquivo");

        // .zip do lote
        if (batch.LastRunFolder != null)
        {
            var zipPath = Path.Combine(folder, "stories.zip");
            var error = await batch.MakeZip(zipPath);
            Check(error == null && File.Exists(zipPath) && new FileInfo(zipPath).Length > 1000, "Baixar Tudo (.ZIP) gerou o arquivo" + (error != null ? $": {error}" : ""));
        }

        await VideoSteps(window, model, editor, videos, images, folder, shots);
        window.Hide();
    }

    /// <summary>Vídeos de teste gerados pelo próprio FFmpeg do app: vertical com som e dados de GPS, horizontal sem som e o final.</summary>
    private static async Task<string[]> MakeVideos(string folder)
    {
        async Task<string> Make(string name, string size, int seconds, bool sound)
        {
            var path = Path.Combine(folder, name);
            var a = new List<string> { "-v", "error", "-y", "-f", "lavfi", "-i", $"testsrc2=s={size}:r=30:d={seconds}" };
            if (sound) a.AddRange(new[] { "-f", "lavfi", "-i", $"sine=440:d={seconds}" });
            a.AddRange(new[] { "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p" });
            if (sound) a.AddRange(new[] { "-c:a", "aac" });
            a.AddRange(new[] { "-metadata", "title=SEGREDO", "-metadata", "comment=SEGREDO", path });
            await VideoTools.Run("ffmpeg", a);
            return path;
        }
        Check(VideoTools.Available, "ffmpeg e ffprobe estão junto do app");
        return new[] { await Make("anuncio vertical.mp4", "720x1280", 4, true), await Make("anuncio horizontal.mp4", "1280x720", 3, false), await Make("final.mp4", "1080x1920", 2, true) };
    }

    private static async Task VideoSteps(MainWindow window, AppModel model, VideoBatch editor, string[] videos, string[] images, string folder, string shots)
    {
        try
        {
            editor.Add(videos.Take(2));
            Check(editor.Items.Count == 2, $"Editor de vídeo aceitou os 2 vídeos ({editor.Items.Count})");
            await WaitFor(() => editor.Items.All(i => i.Info != null && i.Thumb != null));
            Check(editor.Items.All(i => i.Info != null && i.Thumb != null), "dados e miniaturas dos vídeos lidos");
            editor.Edit(o =>
            {
                o.CoverEnabled = true;
                o.CoverFiles = new() { images[0], images[1] };
                o.CoverImage = true;
                o.EndEnabled = true;
                o.EndFile = videos[2];
                o.LogoEnabled = true;
                o.LogoFile = images[1];
                o.LogoSize = 15;
                o.Title.Enabled = true;
                o.Title.Texts = new() { "Ganhe giros grátis 🎰", "Só hoje: bônus em dobro" };
                o.Title.Gradient = true;
                o.Call.Enabled = true;
                o.Call.Texts = new() { "Cadastro em 1 minuto" };
                o.Call.Font = VideoFont.Hand;
                o.Cta.Enabled = true;
                o.Cta.Texts = new() { "Jogue agora" };
                o.Cta.Start = 0.5;
                o.Cta.Fade = true;
                o.Title.TextureLevel = VideoLevel.Moderate;
                o.Finish = VideoLevel.Moderate;
                o.Film.Level = VideoLevel.Custom;
                o.Film.Grain = 30;
                // 1.0.0-beta.35: 2 capas × 2 aberturas × 2 títulos = 8 combinações, 4 sorteadas para cada vídeo
                o.MoreStarts = new() { 1 };
                o.Draw = true;
                o.DrawCount = 4;
                o.Seed = "2026";
                o.Title.Entry = VideoTextEntry.Bounce;
                o.Cta.Entry = VideoTextEntry.Slide;
            });
            editor.SavePreset("Cliente de exemplo");
            Check(editor.Presets.Count == 1, "preset salvo");
            VideoEditorView.OpenStyleForTest(VideoTextSlot.Title);
            model.Selection = new SidebarItem.VideoEditor();
            await Pump(600);
            await WaitFor(() => !editor.PreviewLoading && editor.PreviewAfter != null);
            await Pump(600);
            Check(editor.PreviewAfter != null, "prévia do vídeo desenhada" + (editor.PreviewError != null ? $": {editor.PreviewError}" : ""));
            Capture(window, Path.Combine(shots, "12-editor-de-video.png"));
            Check(ClickButton(window, "4:5") && editor.Options.Format == VideoFormat.Feed, "clicar em 4:5 troca o formato");
            await Pump(300);
            Check(ClickButton(window, "9:16") && editor.Options.Format == VideoFormat.Story, "clicar em 9:16 volta o formato");
            await Pump(400);
            var part = 0;
            foreach (var at in new[] { 0.16, 0.36, 0.48, 0.61, 0.8 })
            {
                Scroll(window, at);
                await Pump(400);
                Capture(window, Path.Combine(shots, $"13-editor-de-video-meio{++part}.png"));
            }
            Scroll(window, 1);
            await Pump(400);
            Capture(window, Path.Combine(shots, "14-editor-de-video-fim.png"));

            var player = new VideoPreviewWindow { Owner = window, Left = 0, Top = 0, WindowStartupLocation = WindowStartupLocation.Manual };
            player.Show();
            await WaitFor(() => editor.ClipPath != null || editor.ClipError != null, 90000);
            await Pump(4000);
            Check(editor.ClipPath != null, "Assistir prévia montou o vídeo" + (editor.ClipError != null ? $": {editor.ClipError}" : ""));
            Capture(player, Path.Combine(shots, "15-assistir-previa.png"));
            player.Close();

            await editor.Start();
            await WaitFor(() => !editor.Running, 400000);
            Check(editor.DoneCount == 2 && editor.WrittenOutputs == 8,
                $"Editor de vídeo gravou 8 arquivos, 4 combinações por vídeo ({editor.WrittenOutputs})" + string.Concat(editor.Items.Where(i => i.Status.Message != null).Select(i => $" {i.Status.Message}")));
            Scroll(window, 0);
            await Pump(700);
            Capture(window, Path.Combine(shots, "16-editor-de-video-pronto.png"));
            var report = editor.Report;
            Check(report.Count == 8 && report.All(r => r.Fine), "relatório: " + string.Join(" | ", report.Select(r => $"{r.Output}: {r.Metadata}")));
            Check(File.Exists(Path.Combine(editor.LastRunFolder!, VideoReport.FileName)), "planilha do relatório gravada");
            Check(report.All(r => r.Applied.Count == VideoReport.Columns.Length && r.Applied[0].StartsWith("2026", StringComparison.Ordinal)), "relatório com a seed e as opções de cada versão");
            var names = Directory.GetFiles(editor.LastRunFolder!, "*.mp4").Select(f => Path.GetFileName(f)).Order(StringComparer.Ordinal).ToList();
            Check(names.All(n => n.Contains("_abertura") && n.Contains("_titulo")), "nomes com a abertura e o título: " + string.Join(", ", names));
            var sheet = new VideoReportWindow { Owner = window, Left = 0, Top = 0, WindowStartupLocation = WindowStartupLocation.Manual };
            sheet.Show();
            await Pump(600);
            Capture(sheet, Path.Combine(shots, "17-relatorio-do-lote.png"));
            sheet.Close();
            // um quadro do resultado, para conferir o desenho dos textos
            await VideoTools.Run("ffmpeg", new[] { "-v", "error", "-y", "-ss", "2", "-i", Path.Combine(editor.LastRunFolder!, names[0]), "-frames:v", "1", "-vf", "scale=540:-2,format=yuvj420p", "-c:v", "mjpeg", "-q:v", "4", "-f", "image2", "-update", "1", Path.Combine(shots, "..", "previas", "18-quadro-do-video.jpg") });
            foreach (var file in Directory.GetFiles(editor.LastRunFolder!, "*.mp4"))
            {
                var info = await VideoTools.Probe(file);
                Check(info.Width == 1080 && info.Height == 1920 && info.HasAudio, $"{Path.GetFileName(file)}: {VideoPlan.Describe(info)}");
                Check(!System.Text.Encoding.Latin1.GetString(File.ReadAllBytes(file)).Contains("SEGREDO"), $"{Path.GetFileName(file)}: sem os metadados do original");
            }
            Check(Directory.GetFiles(editor.LastRunFolder!, "*.jpg").Length == 4, "capas salvas em JPG");
        }
        catch (Exception e)
        {
            Fail($"editor de vídeo: {e}");
        }
    }

    /// <summary>Clica no botão com este texto (o mesmo caminho de um clique de verdade).</summary>
    private static bool ClickButton(DependencyObject root, string text)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        {
            var c = VisualTreeHelper.GetChild(root, i);
            if (c is System.Windows.Controls.Primitives.ToggleButton b && Equals(b.Content, text))
            {
                b.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent));
                return true;
            }
            if (ClickButton(c, text)) return true;
        }
        return false;
    }

    /// <summary>Rola a tela aberta (0 = topo, 1 = fim).</summary>
    private static void Scroll(MainWindow window, double part)
    {
        if ((window.CurrentPage?.Content as System.Windows.Controls.DockPanel)?.Children.OfType<System.Windows.Controls.ScrollViewer>().FirstOrDefault() is { } sv)
            sv.ScrollToVerticalOffset(sv.ScrollableHeight * part);
    }
}
