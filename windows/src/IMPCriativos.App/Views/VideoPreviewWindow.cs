using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using IMPCriativos.App.Services;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Video;

namespace IMPCriativos.App.Views;

/// <summary>1.0.0-beta.32: monta uma versão leve do vídeo selecionado e toca, com capa, final e som.</summary>
public sealed class VideoPreviewWindow : Window
{
    private static VideoBatch B => VideoBatch.Shared;
    private readonly ContentControl _center = new();
    private readonly Button _play;
    private readonly Slider _seek;
    private readonly TextBlock _clock = U.Caption("0:00 / 0:00");
    private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromMilliseconds(200) };
    private MediaElement? _media;
    private string? _shown;
    private bool _playing, _moving;

    public static void Open(Window? owner)
    {
        var w = new VideoPreviewWindow { Owner = owner };
        w.ShowDialog();
    }

    public VideoPreviewWindow()
    {
        Title = "Prévia do vídeo";
        Width = 760;
        Height = 860;
        MinWidth = 520;
        MinHeight = 560;
        Background = Brand.Background;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        _play = U.Btn("Pausar", Toggle, icon: Ico.Pause, enabled: false);
        _seek = U.Slider(0, 1, 0, v => { if (!_moving && _media != null) _media.Position = TimeSpan.FromSeconds(v); }, 0);
        _seek.MinWidth = 100;
        _seek.IsEnabled = false;
        _clock.VerticalAlignment = VerticalAlignment.Center;
        _clock.Margin = new Thickness(12, 0, 0, 0);
        var bar = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(_play, Dock.Left);
        DockPanel.SetDock(_clock, Dock.Right);
        _seek.Margin = new Thickness(12, 0, 0, 0);
        bar.Children.Add(_play);
        bar.Children.Add(_clock);
        bar.Children.Add(_seek);
        var bottom = new Border
        {
            Padding = new Thickness(16, 10, 16, 12), BorderBrush = Brand.Stroke, BorderThickness = new Thickness(0, 1, 0, 0), Background = Brand.HeaderBackground,
            Child = U.V(8, bar, U.Caption("Versão leve, em metade do tamanho. O arquivo final sai com a qualidade escolhida em Saída.")),
        };
        DockPanel.SetDock(bottom, Dock.Bottom);
        var dock = new DockPanel { LastChildFill = true, Background = Brand.Background };
        dock.Children.Add(bottom);
        dock.Children.Add(_center);
        Content = dock;
        KeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) Close();
            else if (e.Key == Key.Space) { e.Handled = true; Toggle(); }
        };
        _timer.Tick += (_, _) => Tick();
        Action onChange = () => Dispatcher.BeginInvoke(Fill);
        Loaded += (_, _) =>
        {
            B.Changed += onChange;
            _ = B.MakeClip();
            Fill();
        };
        Closed += (_, _) =>
        {
            B.Changed -= onChange;
            _timer.Stop();
            _media?.Close();
            _media = null;
            B.DropClip();
        };
    }

    private void Fill()
    {
        if (B.ClipPath is string path)
        {
            if (_shown == path) return;
            _shown = path;
            var media = new MediaElement { LoadedBehavior = MediaState.Manual, UnloadedBehavior = MediaState.Manual, Stretch = Stretch.Uniform, Margin = new Thickness(16), ScrubbingEnabled = true };
            media.MediaOpened += (_, _) =>
            {
                if (media.NaturalDuration.HasTimeSpan) _seek.Maximum = Math.Max(0.1, media.NaturalDuration.TimeSpan.TotalSeconds);
                _seek.IsEnabled = _play.IsEnabled = true;
            };
            media.MediaEnded += (_, _) => { media.Position = TimeSpan.Zero; media.Pause(); SetPlaying(false); };
            media.MediaFailed += (_, _) => _center.Content = Message("O Windows não conseguiu tocar a prévia aqui dentro.",
                U.Btn("Abrir no player do Windows", () => Shell.Open(path), primary: true));
            _media = media;
            _center.Content = media;
            media.Source = new Uri(path);
            media.Play();
            SetPlaying(true);
            _timer.Start();
            return;
        }
        if (B.ClipError is string error) { _center.Content = Message(error, null); return; }
        _center.Content = Message($"Montando a prévia… {(int)(B.ClipProgress * 100)}%", U.Progress(B.ClipProgress, 260));
    }

    private static UIElement Message(string text, FrameworkElement? extra)
    {
        var t = U.T(text, 14);
        t.TextAlignment = TextAlignment.Center;
        t.MaxWidth = 420;
        var s = U.V(14, t, extra);
        foreach (var c in s.Children.OfType<FrameworkElement>()) c.HorizontalAlignment = HorizontalAlignment.Center;
        s.VerticalAlignment = VerticalAlignment.Center;
        return s;
    }

    private void SetPlaying(bool on)
    {
        _playing = on;
        if (_play.Content is StackPanel row && row.Children.Count == 2)
        {
            ((TextBlock)row.Children[0]).Text = on ? Ico.Pause : Ico.Play;
            ((TextBlock)row.Children[1]).Text = on ? "Pausar" : "Tocar";
        }
    }

    private void Toggle()
    {
        if (_media == null) return;
        if (_playing) _media.Pause(); else _media.Play();
        SetPlaying(!_playing);
    }

    private void Tick()
    {
        if (_media == null) return;
        var at = _media.Position.TotalSeconds;
        _moving = true;
        if (!_seek.IsMouseCaptureWithin) _seek.Value = Math.Min(at, _seek.Maximum);
        _moving = false;
        _clock.Text = $"{VideoPlan.Clock(at)} / {VideoPlan.Clock(_seek.Maximum)}";
    }
}
