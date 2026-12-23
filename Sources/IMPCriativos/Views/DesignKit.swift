import SwiftUI

// 1.0.0-beta.31: peças do visual novo, usadas em todas as telas. No Windows, as equivalentes ficam em UI/Kit.cs.

/// Quadrado colorido com um ícone dentro.
struct IconTile: View {
    let symbol: String
    var tint: Color = Brand.red
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

/// Etapa de uma tela: número, título, explicação curta e o conteúdo.
struct StepCard<Content: View>: View {
    var step: Int? = nil
    let title: String
    var help: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        Card(padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    if let step {
                        Text("\(step)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Brand.red)
                            .frame(width: 26, height: 26)
                            .background(Brand.red.opacity(0.15), in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 16, weight: .semibold)).frame(minHeight: 26)
                        if let help {
                            Text(help).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                content
            }
        }
    }
}

/// Linha com o nome (e a explicação) à esquerda e o controle à direita.
struct FieldRow<Control: View>: View {
    let title: String
    var help: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let help {
                    Text(help).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .frame(minHeight: 28)
    }
}

/// Opções que quase ninguém precisa mexer: fechadas de início, com um resumo do que está valendo.
struct AdvancedCard<Content: View>: View {
    let title: String
    let summary: String
    @ViewBuilder var content: Content
    @State private var open = false

    var body: some View {
        Card(padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { open.toggle() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.system(size: 14, weight: .semibold))
                            if !open { Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).rotationEffect(.degrees(open ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open { content }
            }
        }
    }
}

/// Barra fixa embaixo da tela, com o resumo e o botão principal sempre à vista.
struct ActionBar<Content: View>: View {
    var maxWidth: CGFloat = 920
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Brand.stroke).frame(height: 1)
            content
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
                .frame(maxWidth: maxWidth + 56)
                .frame(maxWidth: .infinity)
        }
        .background(Brand.bar)
    }
}

/// Coluna centralizada com a largura e as margens de todas as telas.
struct PageColumn<Content: View>: View {
    var maxWidth: CGFloat = 920
    var spacing: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
    }
}

/// Etiqueta pequena (lista do que sempre sai na limpeza, por exemplo).
struct Chip: View {
    let text: String
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption2).foregroundStyle(Brand.success) }
            Text(text).font(.callout)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Brand.surfaceRaised, in: Capsule())
    }
}

/// Itens em linha que passam para a linha de baixo quando não cabem.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            row = max(row, size.height)
        }
        return (points, CGSize(width: widest, height: y + row))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let points = arrange(bounds.width, subviews).points
        for (i, s) in subviews.enumerated() {
            s.place(at: CGPoint(x: bounds.minX + points[i].x, y: bounds.minY + points[i].y), proposal: .unspecified)
        }
    }
}

/// Área pontilhada vazia de "arraste para cá" (a mesma em Novo lote, Limpar logo e Camuflador).
struct DropPrompt: View {
    let title: String
    let hint: String
    let targeted: Bool
    var minHeight: CGFloat = 170
    @State private var hover = false

    var body: some View {
        VStack(spacing: 10) {
            IconTile(symbol: "square.and.arrow.down.on.square", size: 48)
            Text(title).font(.system(size: 14, weight: .medium))
            Text(hint).font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(targeted ? Brand.red.opacity(0.10) : Color.white.opacity(hover ? 0.04 : 0.02))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(targeted ? Brand.red : Color.white.opacity(hover ? 0.32 : 0.2), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

/// Arrastar e anexar criativos em Novo lote e Limpar logo.
struct ImageDropArea: View {
    @Binding var files: [URL]
    /// Chamado com o nome da pasta quando a pessoa solta uma pasta só.
    var onFolder: (String) -> Void = { _ in }
    @State private var targeted = false
    @State private var notice: String?

    /// Miniaturas mostradas; o resto vira "+N" (o lote usa todas).
    private static let maxThumbs = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if files.isEmpty {
                Button(action: pick) {
                    DropPrompt(title: "Arraste as imagens ou uma pasta para cá", hint: "ou clique para anexar · JPG, PNG, WebP e HEIC", targeted: targeted)
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 8) {
                    Text(files.count == 1 ? "1 imagem" : "\(files.count) imagens").font(.callout.weight(.medium)).monospacedDigit()
                    Spacer()
                    Button(action: pick) { Label("Anexar", systemImage: "plus") }
                    Button(role: .destructive) {
                        files = []
                        notice = nil
                    } label: { Label("Limpar tudo", systemImage: "trash") }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78, maximum: 88), spacing: 10)], alignment: .leading, spacing: 10) {
                    ForEach(files.prefix(Self.maxThumbs), id: \.self) { url in
                        FileTile(url: url) { files.removeAll { $0 == url } }
                    }
                    if files.count > Self.maxThumbs {
                        Text("+\(files.count - Self.maxThumbs)")
                            .font(.headline).foregroundStyle(.secondary)
                            .frame(width: 78, height: 78)
                            .background(Brand.surfaceRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(targeted ? 8 : 0)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Brand.red, lineWidth: targeted ? 2 : 0))
            }
            if let notice { Text(notice).font(.caption).foregroundStyle(Brand.warning) }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            add(urls)
            return true
        } isTargeted: { targeted = $0 }
    }

    private func pick() { add(Pickers.images(title: "Anexar criativos")) }

    private func add(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let r = ImageIntake.add(urls, to: files)
        files = r.files
        notice = r.notice
        if let name = r.folderName { onFolder(name) }
    }
}

private struct FileTile: View {
    let url: URL
    let onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        Thumb(url: url, maxPixel: 200)
            .frame(width: 78, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Brand.stroke))
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.7))
                        .font(.system(size: 16))
                }
                .buttonStyle(.plain)
                .padding(4)
                .opacity(hover ? 1 : 0.55)
                .help("Tirar da lista")
                .accessibilityLabel("Tirar \(url.lastPathComponent) da lista")
            }
            .onHover { hover = $0 }
            .help(url.lastPathComponent)
    }
}

// MARK: - Formulários (Configurações, Prompts de variação e Camuflador)

/// Quadro com título em cima e observação embaixo. Substitui o `Section` do Form do sistema, que tem largura fixa
/// e outro visual. Dentro dele, chaves e rótulos ocupam a linha toda, com o controle à direita.
struct FormSection<Content: View, Header: View, Footer: View>: View {
    private let content: Content
    private let header: Header
    private let footer: Footer

    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) {
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header.font(.system(size: 14, weight: .semibold))
            Card(padding: 18) {
                VStack(alignment: .leading, spacing: 14) { content }
                    .toggleStyle(RowToggleStyle())
                    .labeledContentStyle(RowLabeledContentStyle())
            }
            footer.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension FormSection where Header == Text, Footer == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
    }
}

/// Nome à esquerda e chave à direita.
struct RowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 16) {
            configuration.label.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }
}

struct RowLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 16) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
        }
    }
}

/// Nome em cima e botões lado a lado embaixo, na largura toda.
struct SegmentedRow<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
            content.labelsHidden()
        }
    }
}

/// Texto à esquerda e − / + à direita.
struct StepperRow<Label: View>: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let label: Label
    init(value: Binding<Int>, in range: ClosedRange<Int>, @ViewBuilder label: () -> Label) {
        _value = value
        self.range = range
        self.label = label()
    }
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            label.frame(maxWidth: .infinity, alignment: .leading)
            Stepper(value: $value, in: range) { label }.labelsHidden()
        }
    }
}
