using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using IMPCriativos.App.Services;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Video;

namespace IMPCriativos.App.Views;

/// <summary>1.0.0-beta.33: conferência do último lote — o que cada versão usou, hash antes e depois e metadados.</summary>
public sealed class VideoReportWindow : Window
{
    public static void Open(Window? owner) => new VideoReportWindow { Owner = owner }.ShowDialog();

    public VideoReportWindow()
    {
        var batch = VideoBatch.Shared;
        Title = "Relatório do lote";
        Width = 760;
        Height = 660;
        MinWidth = 520;
        MinHeight = 400;
        Background = Brand.Background;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };

        var rows = batch.Report;
        var list = new StackPanel();
        var folder = batch.LastRunFolder;
        U.Add(list, U.Row(new UIElement?[] { U.T(VideoReport.Summary(rows), 13) }, new UIElement?[]
        {
            folder != null ? U.Btn("Abrir a planilha", () => Shell.Open(System.IO.Path.Combine(folder, VideoReport.FileName))) : null,
        }), 0);
        foreach (var row in rows) U.Add(list, Line(row), 12);

        var note = new Border
        {
            Padding = new Thickness(18, 12, 18, 14), BorderBrush = Brand.Stroke, BorderThickness = new Thickness(0, 1, 0, 0), Background = Brand.HeaderBackground, Child = U.Caption(VideoLabels.ReportHint),
        };
        DockPanel.SetDock(note, Dock.Bottom);
        var dock = new DockPanel { LastChildFill = true, Background = Brand.Background };
        dock.Children.Add(note);
        dock.Children.Add(U.Scroll(list, 18));
        Content = dock;
    }

    private static Border Line(VideoReportRow row)
    {
        var mark = Kit.Icon(row.Fine ? Ico.Check : Ico.Warning, 13, row.Fine ? Brand.Success : Brand.Warning);
        var head = U.H(8, mark, U.T(row.Output, 13, bold: true, wrap: false), U.Caption($"de {row.Source}"));
        return U.Card(U.V(6, head, row.Choices.Length > 0 ? U.T(row.Choices, 11.5) : null, Pair("SHA-256", row.Before.Sha256, row.After.Sha256), Pair("MD5", row.Before.Md5, row.After.Md5),
            U.Caption($"Metadados: {row.Metadata}", row.Fine ? null : Brand.Warning)), 14);
    }

    /// <summary>Campo só de leitura, para dar para copiar o hash.</summary>
    private static TextBox Pair(string name, string before, string after) => new()
    {
        Text = $"{name} antes:  {before}\n{name} depois: {after}", IsReadOnly = true, BorderThickness = new Thickness(0), Background = Brushes.Transparent, Foreground = Brand.Secondary,
        FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 11, Padding = new Thickness(0), TextWrapping = TextWrapping.NoWrap,
    };
}
