using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Shapes;
using IMPCriativos.App.Services;
using IMPCriativos.Core.Pipeline;

namespace IMPCriativos.App.UI;

/// <summary>Símbolos da fonte de ícones do Windows (Segoe Fluent Icons; no Windows 10, Segoe MDL2 Assets).</summary>
public static class Ico
{
    public const string Home = "\uE80F", Batch = "\uE8B9", Eraser = "\uE75C", Mask = "\uE790", History = "\uE81C", Settings = "\uE713",
        Add = "\uE710", Trash = "\uE74D", Download = "\uE896", Key = "\uE8D7", Speed = "\uEC4A", Refresh = "\uE72C", Book = "\uE82D",
        Edit = "\uE70F", Play = "\uE768", Stop = "\uE71A", Search = "\uE721", Check = "\uE73E", ChevronRight = "\uE76C", ChevronDown = "\uE70D",
        ArrowRight = "\uE72A", Eye = "\uE7B3", Money = "\uE8C7", Drop = "\uE898", Sliders = "\uE9E9", Tip = "\uEA80", Folder = "\uE8B7",
        Help = "\uE897", Keyboard = "\uE765", List = "\uE8FD", Warning = "\uE7BA", Circle = "\uEA3A", Done = "\uE930", Import = "\uE8B5",
        Export = "\uE72D", Dice = "\uE8B1", Close = "\uE711", Zip = "\uE7B8", Pause = "\uE769", Up = "\uE70E", Copy = "\uE8C8", Error = "\uEA39",
        Clock = "\uE823", Hourglass = "\uE916", Shield = "\uEA18", Chat = "\uE8BD", Info = "\uE946", Swap = "\uE8AB", More = "\uE712", Video = "\uE714", Picture = "\uE91B", Music = "\uE8D6";

    /// <summary>Símbolos usados nos textos do código → ícone da fonte (o desenho fica igual em todas as telas).</summary>
    private static readonly Dictionary<string, string> Map = new()
    {
        ["🎲"] = Dice, ["🔍"] = Search, ["■"] = Stop, ["📁"] = Folder, ["🗜"] = Zip, ["▶"] = Play, ["⏸"] = Pause, ["↻"] = Refresh, ["⬇"] = Download,
        ["🗑"] = Trash, ["＋"] = Add, ["▲"] = Up, ["▼"] = ChevronDown, ["👁"] = Eye, ["🩺"] = Copy, ["⚠"] = Warning, ["⛔"] = Error, ["✔"] = Check,
        ["✓"] = Check, ["⏳"] = Hourglass, ["🕒"] = Clock, ["🛡"] = Shield, ["⏱"] = Speed, ["💬"] = Chat, ["ℹ"] = Info, ["⇄"] = Swap, ["📋"] = Copy,
        ["✕"] = Close, ["✖"] = Close,
    };

    public static string? From(string symbol) => Map.GetValueOrDefault(symbol);

    /// <summary>Separa "▶ Processar" em ícone e texto; sem símbolo conhecido no começo, devolve o texto como veio.</summary>
    public static (string? Icon, string Text) Split(string text)
    {
        var i = text.IndexOf(' ');
        var head = i < 0 ? text : text[..i];
        return Map.TryGetValue(head, out var glyph) ? (glyph, i < 0 ? "" : text[(i + 1)..].TrimStart()) : (null, text);
    }
}

/// <summary>1.0.0-beta.31: peças do visual novo, usadas em todas as telas (no Mac, <c>Views/DesignKit.swift</c>).</summary>
public static class Kit
{
    public static readonly FontFamily IconFont = new("Segoe Fluent Icons, Segoe MDL2 Assets");
    public static readonly SolidColorBrush RedSoft = Soft(Brand.RedColor, 38);

    public static SolidColorBrush Soft(Color c, byte alpha)
    {
        var b = new SolidColorBrush(Color.FromArgb(alpha, c.R, c.G, c.B));
        b.Freeze();
        return b;
    }

    public static TextBlock Icon(string glyph, double size = 15, Brush? color = null) => new()
    {
        Text = glyph, FontFamily = IconFont, FontSize = size, Foreground = color ?? Brand.Secondary,
        VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center,
    };

    /// <summary>Quadrado colorido com um ícone dentro.</summary>
    public static Border IconTile(string glyph, double size = 40, Color? tint = null)
    {
        var c = tint ?? Brand.RedColor;
        return new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(size * 0.28), Background = Soft(c, 38),
            Child = Icon(glyph, size * 0.45, new SolidColorBrush(c)), VerticalAlignment = VerticalAlignment.Top,
        };
    }

    /// <summary>Texto à esquerda (quebra linha) e controle à direita.</summary>
    public static Grid FieldRow(string title, UIElement control, string? help = null, Brush? helpColor = null)
    {
        var g = new Grid { MinHeight = 32 };
        g.ColumnDefinitions.Add(new ColumnDefinition());
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var left = U.V(2, U.T(title), help != null ? U.Caption(help, helpColor) : null);
        left.VerticalAlignment = VerticalAlignment.Center;
        left.Margin = new Thickness(0, 0, 16, 0);
        g.Children.Add(left);
        if (control is FrameworkElement fe) fe.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(control, 1);
        g.Children.Add(control);
        return g;
    }

    /// <summary>Conteúdo que ocupa a largura toda, com um botão no canto direito.</summary>
    public static DockPanel FieldlessRow(UIElement main, FrameworkElement right)
    {
        var d = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(right, Dock.Right);
        right.VerticalAlignment = VerticalAlignment.Top;
        right.Margin = new Thickness(16, 4, 0, 0);
        d.Children.Add(right);
        d.Children.Add(main);
        return d;
    }

    /// <summary>Etapa de uma tela: número, título, explicação curta e o conteúdo.</summary>
    public static Border StepCard(int? step, string title, string? help, params UIElement?[] rows)
    {
        var head = new DockPanel { LastChildFill = true };
        if (step is int n)
        {
            var badge = new Border
            {
                Width = 26, Height = 26, CornerRadius = new CornerRadius(13), Background = RedSoft, Margin = new Thickness(0, 0, 12, 0),
                VerticalAlignment = VerticalAlignment.Top,
                Child = new TextBlock
                {
                    Text = $"{n}", FontSize = 13, FontWeight = FontWeights.Bold, Foreground = Brand.Red,
                    HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                },
            };
            DockPanel.SetDock(badge, Dock.Left);
            head.Children.Add(badge);
        }
        var t = U.T(title, 16, bold: true);
        t.Margin = new Thickness(0, 2, 0, 0);
        head.Children.Add(U.V(3, t, help != null ? U.T(help, 12.5, color: Brand.Secondary) : null));
        return U.Card(U.V(16, head, U.V(14, rows)), 20);
    }

    /// <summary>Opções que quase ninguém precisa mexer: fechadas de início, com um resumo do que está valendo.</summary>
    public static Border AdvancedCard(string title, string summary, bool open, Action<bool> onToggle, params UIElement?[] rows)
    {
        var chevron = Icon(open ? Ico.ChevronDown : Ico.ChevronRight, 12);
        DockPanel.SetDock(chevron, Dock.Right);
        var icon = Icon(Ico.Sliders, 15);
        icon.Width = 26;
        icon.Margin = new Thickness(0, 0, 12, 0);
        DockPanel.SetDock(icon, Dock.Left);
        var sub = open ? null : U.Caption(summary);
        if (sub != null) { sub.TextWrapping = TextWrapping.NoWrap; sub.TextTrimming = TextTrimming.CharacterEllipsis; }
        var head = new DockPanel { LastChildFill = true, Background = Brushes.Transparent, Cursor = Cursors.Hand };
        head.Children.Add(chevron);
        head.Children.Add(icon);
        head.Children.Add(U.V(2, U.T(title, 14, bold: true), sub));
        Clickable(head, () => onToggle(!open), title);
        return U.Card(U.V(16, head, open ? U.V(14, rows) : null), 20);
    }

    /// <summary>Deixa um elemento clicável também pelo teclado (Tab, Enter e Espaço).</summary>
    public static void Clickable(FrameworkElement e, Action action, string name)
    {
        e.Focusable = true;
        KeyboardNavigation.SetIsTabStop(e, true);
        System.Windows.Automation.AutomationProperties.SetName(e, name);
        e.MouseLeftButtonUp += (_, a) => { a.Handled = true; action(); };
        e.KeyDown += (_, a) => { if (a.Key is Key.Enter or Key.Space) { a.Handled = true; action(); } };
    }

    /// <summary>Barra fixa embaixo da tela, com o resumo e o botão principal sempre à vista.</summary>
    public static Border ActionBar(UIElement content, double maxWidth = 920) => new()
    {
        Background = Brand.HeaderBackground, BorderBrush = Brand.Stroke, BorderThickness = new Thickness(0, 1, 0, 0),
        Child = new Border { MaxWidth = maxWidth + 56, Padding = new Thickness(28, 12, 28, 12), Child = content },
    };

    /// <summary>Tela com rolagem, coluna centralizada e, se houver, a barra de ação embaixo.</summary>
    public static UIElement PageWith(UIElement content, double maxWidth = 920, UIElement? bar = null)
    {
        if (content is FrameworkElement fe) fe.MaxWidth = maxWidth;
        var scroll = U.Scroll(content);
        if (bar == null) return scroll;
        var d = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(bar, Dock.Bottom);
        d.Children.Add(bar);
        d.Children.Add(scroll);
        return d;
    }

    public static Border Chip(string text, string? glyph = null)
    {
        var s = new StackPanel { Orientation = Orientation.Horizontal };
        if (glyph != null)
        {
            var i = Icon(glyph, 10, Brand.Success);
            i.Margin = new Thickness(0, 0, 6, 0);
            s.Children.Add(i);
        }
        s.Children.Add(U.T(text, 12.5, wrap: false));
        return new Border { Background = Brand.SurfaceRaised, CornerRadius = new CornerRadius(13), Padding = new Thickness(10, 5, 10, 5), Margin = new Thickness(0, 0, 8, 8), Child = s };
    }

    /// <summary>Nome em cima e o controle embaixo (botões lado a lado que precisam de largura).</summary>
    public static StackPanel Stacked(string title, FrameworkElement control)
    {
        control.HorizontalAlignment = HorizontalAlignment.Left;
        return U.V(7, U.T(title), control);
    }

    /// <summary>Nome à esquerda (quebra linha), slider e valor à direita. Cabe também na janela mais estreita.</summary>
    public static Grid SliderRow(string title, Slider slider, TextBlock value, double valueWidth = 92)
    {
        slider.MinWidth = 0;
        slider.Width = 130;
        value.Width = valueWidth;
        value.TextAlignment = TextAlignment.Right;
        value.VerticalAlignment = VerticalAlignment.Center;
        return FieldRow(title, U.H(6, slider, value));
    }

    /// <summary>Quantidade com − e +.</summary>
    public static StackPanel Counter(int value, int min, int max, Action<int> set)
    {
        var n = U.T($"{value}", 16, bold: true);
        n.MinWidth = 28;
        n.TextAlignment = TextAlignment.Center;
        n.VerticalAlignment = VerticalAlignment.Center;
        return U.H(6, U.Btn("−", () => set(Math.Max(min, value - 1)), enabled: value > min, tooltip: "Diminuir"), n,
            U.Btn("+", () => set(Math.Min(max, value + 1)), enabled: value < max, tooltip: "Aumentar"));
    }

    /// <summary>Área pontilhada vazia de "arraste para cá" (a mesma em Novo lote, Limpar logo e Camuflador).</summary>
    public static Grid DropPrompt(string title, string hint, Action onClick, double minHeight = 170)
    {
        var tile = IconTile(Ico.Drop, 48);
        var v = U.V(10, tile, U.T(title, 14, weight: FontWeights.Medium), U.Caption(hint));
        foreach (var c in v.Children.OfType<FrameworkElement>()) c.HorizontalAlignment = HorizontalAlignment.Center;
        v.VerticalAlignment = VerticalAlignment.Center;
        var frame = new Rectangle
        {
            Stroke = Soft(Colors.White, 56), Fill = Soft(Colors.White, 5), StrokeThickness = 1.5, StrokeDashArray = new DoubleCollection { 4.5, 3.5 },
            RadiusX = 12, RadiusY = 12,
        };
        var g = new Grid { MinHeight = minHeight, Cursor = Cursors.Hand, Background = Brushes.Transparent };
        g.Children.Add(frame);
        g.Children.Add(v);
        g.MouseEnter += (_, _) => { frame.Stroke = Soft(Colors.White, 90); frame.Fill = Soft(Colors.White, 10); };
        g.MouseLeave += (_, _) => { frame.Stroke = Soft(Colors.White, 56); frame.Fill = Soft(Colors.White, 5); };
        Clickable(g, onClick, title);
        return g;
    }

    /// <summary>Aceita arquivos e pastas soltos em cima do elemento; a borda fica vermelha enquanto a pessoa arrasta.</summary>
    public static void AcceptFiles(Border target, Func<bool> enabled, Action<string[]> onDrop)
    {
        target.AllowDrop = true;
        target.DragOver += (_, e) =>
        {
            e.Effects = enabled() && e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy : DragDropEffects.None;
            target.BorderBrush = e.Effects == DragDropEffects.Copy ? Brand.Red : Brand.Stroke;
            e.Handled = true;
        };
        target.DragLeave += (_, _) => target.BorderBrush = Brand.Stroke;
        target.Drop += (_, e) =>
        {
            target.BorderBrush = Brand.Stroke;
            if (enabled() && e.Data.GetData(DataFormats.FileDrop) is string[] paths) onDrop(paths);
        };
    }

    /// <summary>Caixa de marcar desenhada como chave liga/desliga, no vermelho da marca.</summary>
    public static readonly ControlTemplate SwitchTemplate = (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="CheckBox">
          <Grid Background="Transparent">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Border x:Name="Track" Width="38" Height="22" CornerRadius="11" Background="#3F3F4A" VerticalAlignment="Top">
              <Ellipse x:Name="Knob" Width="16" Height="16" Fill="White" HorizontalAlignment="Left" Margin="3,0,3,0"/>
            </Border>
            <Border x:Name="Focus" Width="44" Height="28" CornerRadius="14" BorderThickness="2" BorderBrush="Transparent" Margin="-3,-3,-3,0" VerticalAlignment="Top"/>
            <ContentPresenter Grid.Column="1" Margin="12,1,0,0" VerticalAlignment="Center"/>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="Track" Property="Background" Value="#FF3333"/>
              <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Focus" Property="BorderBrush" Value="#B3FFFFFF"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """);

    /// <summary>Chave sem texto (o nome fica à esquerda, no <see cref="FieldRow"/>).</summary>
    public static CheckBox Switch(string name, bool value, Action<bool> set)
    {
        var c = new CheckBox { IsChecked = value };
        System.Windows.Automation.AutomationProperties.SetName(c, name);
        c.Checked += (_, _) => set(true);
        c.Unchecked += (_, _) => set(false);
        return c;
    }
}

/// <summary>Arrastar e anexar criativos em Novo lote e Limpar logo.</summary>
public sealed class ImageDropArea : Border
{
    private const int MaxThumbs = 60;
    private List<string> _files;
    private string? _notice;
    private readonly Action<List<string>, string?> _changed;

    /// <param name="files">Lista atual.</param>
    /// <param name="changed">Nova lista e, se a pessoa soltou uma pasta só, o nome dela.</param>
    public ImageDropArea(List<string> files, Action<List<string>, string?> changed)
    {
        _files = files;
        _changed = changed;
        Background = Brushes.Transparent;
        BorderBrush = Brand.Stroke;
        CornerRadius = new CornerRadius(12);
        Kit.AcceptFiles(this, () => true, Add);
        Draw();
    }

    private void Add(string[] paths)
    {
        if (paths.Length == 0) return;
        var r = ImageIntake.Add(paths, _files);
        _files = r.Files;
        _notice = r.Notice;
        Draw();
        _changed(_files, r.FolderName);
    }

    private void Set(List<string> files)
    {
        _files = files;
        _notice = null;
        Draw();
        _changed(_files, null);
    }

    private void Pick() => Add(Pickers.Images("Anexar criativos"));

    private void Draw()
    {
        UIElement body;
        if (_files.Count == 0)
        {
            body = Kit.DropPrompt("Arraste as imagens ou uma pasta para cá", "ou clique para anexar · JPG, PNG, WebP e HEIC", Pick);
        }
        else
        {
            var head = U.Row(new UIElement[] { U.T(_files.Count == 1 ? "1 imagem" : $"{_files.Count} imagens", 13.5, weight: FontWeights.Medium) },
                new UIElement[] { U.Btn("Anexar", Pick, icon: Ico.Add), U.Btn("Limpar tudo", () => Set(new List<string>()), icon: Ico.Trash) });
            var wrap = new WrapPanel();
            foreach (var f in _files.Take(MaxThumbs)) wrap.Children.Add(Tile(f));
            if (_files.Count > MaxThumbs)
                wrap.Children.Add(new Border
                {
                    Width = 78, Height = 78, CornerRadius = new CornerRadius(10), Background = Brand.SurfaceRaised,
                    Child = new TextBlock
                    {
                        Text = $"+{_files.Count - MaxThumbs}", FontSize = 15, Foreground = Brand.Secondary,
                        HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                    },
                });
            body = U.V(12, head, wrap);
        }
        BorderThickness = new Thickness(_files.Count == 0 ? 0 : 1);
        Padding = new Thickness(_files.Count == 0 ? 0 : 12);
        Child = U.V(10, body, _notice != null ? U.Caption(_notice, Brand.Warning) : null);
    }

    private FrameworkElement Tile(string path)
    {
        var g = new Grid { Width = 78, Height = 78, Margin = new Thickness(0, 0, 10, 10), ToolTip = System.IO.Path.GetFileName(path) };
        var thumb = U.Thumb(path, 78, 200);
        thumb.CornerRadius = new CornerRadius(10);
        g.Children.Add(thumb);
        g.Children.Add(new Border { CornerRadius = new CornerRadius(10), BorderBrush = Brand.Stroke, BorderThickness = new Thickness(1), IsHitTestVisible = false });
        g.Children.Add(U.CloseBadge(() => Set(_files.Where(f => f != path).ToList()), "Tirar da lista"));
        return g;
    }
}
