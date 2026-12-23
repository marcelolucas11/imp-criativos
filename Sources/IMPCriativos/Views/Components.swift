import SwiftUI
import AppKit

/// Cores do app. No Windows, as mesmas ficam em `Brand` (UI/UI.cs).
enum Brand {
    static let red = Color(red: 1.0, green: 0.2, blue: 0.2)
    static let background = Color(red: 0.055, green: 0.055, blue: 0.067)
    /// Cabeçalho do lote, coluna de listas e barra de ação.
    static let bar = Color(red: 0.078, green: 0.078, blue: 0.094)
    static let surface = Color(red: 0.102, green: 0.102, blue: 0.122)
    static let surfaceRaised = Color(red: 0.149, green: 0.149, blue: 0.176)
    static let stroke = Color.white.opacity(0.08)
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.2)
    static let success = Color(red: 0.3, green: 0.85, blue: 0.5)
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Brand.stroke))
    }
}

struct PageHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 28, weight: .bold))
            if let subtitle {
                // sem fixedSize: fora de uma rolagem (Histórico), ele faria a altura mínima da janela disparar
                Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 6)
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var symbol: String
    var tint: Color = .secondary
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label(label, systemImage: symbol).font(.callout).foregroundStyle(tint)
                Text(value).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
            }
        }
    }
}

struct StatePill: View {
    let state: JobState
    var color: Color {
        switch state {
        case .running: return Brand.red
        case .review: return Brand.warning
        case .exported: return Brand.success
        case .paused, .queued: return .gray
        case .cancelled: return .gray.opacity(0.6)
        }
    }
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(state.label).font(.caption.weight(.medium))
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(color.opacity(0.15), in: Capsule())
    }
}

/// Miniatura carregada fora da thread principal.
struct Thumb: View {
    let url: URL?
    var maxPixel: Int = 480
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Color.black.opacity(0.35))
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else if url != nil {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            let px = maxPixel
            image = await Task.detached(priority: .userInitiated) { ImageTools.thumbnail(url, maxPixel: px) }.value
        }
    }
}

struct WarningLabel: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(Brand.warning)
            .lineLimit(3)
            .help(text)
    }
}

struct ErrorLabel: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "xmark.octagon.fill")
            .font(.caption)
            .foregroundStyle(Brand.red)
            .lineLimit(3)
            .help(text)
    }
}

extension Double {
    var usd: String { String(format: "US$ %.2f", self) }
}

extension Date {
    var short: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: self)
    }
}

/// Erro de uma etapa: amarelo quando é temporário (IA ocupada, limite, conexão), vermelho quando é definitivo.
struct FailureLabel: View {
    let message: String
    let kind: AIErrorKind?

    var body: some View {
        let k = kind ?? .other
        let color = k.isTemporary ? Brand.warning : Brand.red
        VStack(alignment: .leading, spacing: 2) {
            Label(k == .other ? "Erro" : k.title,
                  systemImage: k.isTemporary ? "clock.badge.exclamationmark" : "xmark.octagon.fill")
                .font(.caption.weight(.semibold))
                .lineLimit(2)
            Text(message).font(.caption2).lineLimit(2)
        }
        .foregroundStyle(color)
        .help("\(k.title)\n\n\(message)\n\nO que fazer: \(k.hint)\n\nClique com o botão direito para copiar.")
    }
}

/// Aviso enquanto a etapa espera para tentar de novo, com contagem regressiva.
struct RetryNoteView: View {
    let note: String
    let until: Date?

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: "hourglass").font(.title3).foregroundStyle(Brand.warning)
            Text(note).font(.caption2).multilineTextAlignment(.center).foregroundStyle(Brand.warning).lineLimit(3)
            if let until {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let s = max(0, Int(until.timeIntervalSince(timeline.date).rounded(.up)))
                    Text(s > 0 ? "nova tentativa em \(s)s" : "tentando…")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
    }
}

enum Clipboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
