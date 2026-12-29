import SwiftUI
import AppKit

/// 1.0.0-beta.21: aba "Camuflador" (até a beta.30, "Otimizador em Lote (Stories 9:16)").
/// Até 100 imagens em 9:16, 4:5, 1:1 ou no tamanho original, sem metadados, com variações sutis sorteadas por imagem. Tudo no Mac, sem IA.
struct StoryOptimizerView: View {
    @ObservedObject private var batch = StoryBatch.shared
    @State private var dropTargeted = false
    /// 1.0.0-beta.23: modal "Inspecionar Antes / Depois".
    @State private var showInspector = false

    private var adjustments: StoryAdjustments { batch.options.adjustments }

    var body: some View {
        ScrollView {
            PageColumn(maxWidth: 1120, spacing: 18) {
                PageHeader(title: "Camuflador",
                           subtitle: "Até \(StoryBatch.maxItems) imagens por vez em 9:16, 4:5, 1:1 ou no tamanho original, com variações, linhas e texturas. Roda no Mac, sem internet, sem IA e sem custo.")

                filesCard
                if let notice = batch.notice {
                    Text(notice).font(.callout).foregroundStyle(Brand.warning)
                }

                HStack(alignment: .top, spacing: 18) {
                    controls
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    previewCard
                        .frame(width: 320)
                }

            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { runBar }
        .sheet(isPresented: $showInspector) { StoryInspectorView() }
    }

    // MARK: - Imagens

    private var filesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Imagens").font(.headline)
                    Text("\(batch.items.count)/\(StoryBatch.maxItems)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(batch.items.count >= StoryBatch.maxItems ? Brand.warning : .secondary)
                    Spacer()
                    Button {
                        batch.add(Pickers.images(title: "Anexar imagens"))
                    } label: {
                        Label("Anexar", systemImage: "plus")
                    }
                    .disabled(batch.running || batch.items.count >= StoryBatch.maxItems)
                    Button(role: .destructive) {
                        batch.clear()
                    } label: {
                        Label("Limpar tudo", systemImage: "trash")
                    }
                    .disabled(batch.running || batch.items.isEmpty)
                }

                if batch.items.isEmpty {
                    Button {
                        batch.add(Pickers.images(title: "Anexar imagens"))
                    } label: {
                        DropPrompt(title: "Arraste até \(StoryBatch.maxItems) imagens ou uma pasta para cá",
                                   hint: "ou clique para anexar · JPG, PNG, WebP e HEIC", targeted: dropTargeted)
                    }
                    .buttonStyle(.plain)
                    .disabled(batch.running)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 86, maximum: 96), spacing: 10)], alignment: .leading, spacing: 10) {
                        ForEach(batch.items) { item in
                            StoryTile(item: item, selected: item.id == batch.selectedID, canRemove: !batch.running) {
                                batch.remove(item.id)
                            }
                            .onTapGesture { batch.selectedID = item.id }
                        }
                    }
                    Text("Clique numa imagem para ver o antes e depois. Arraste mais imagens para adicionar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Brand.red, lineWidth: dropTargeted && !batch.items.isEmpty ? 2 : 0)
        )
        .dropDestination(for: URL.self) { urls, _ in
            guard !batch.running else { return false }
            batch.add(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
    }

    // MARK: - Controles

    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            FormSection("Formato e enquadramento") {
                // beta.37: 9:16, 4:5, 1:1 ou o tamanho de cada imagem
                SegmentedRow("Formato de saída") {
                    Picker("Formato de saída", selection: $batch.options.size) {
                        ForEach(StorySize.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Text(batch.options.size.hint).font(.caption).foregroundStyle(.secondary)
                if batch.options.size != .original { fitControls }
            }

            FormSection("Variações sutis") {
                SegmentedRow("Intensidade") {
                    Picker("Intensidade", selection: $batch.options.intensity) {
                        ForEach(StoryIntensity.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Text(batch.options.intensity.hint)
                    .font(.caption)
                    .foregroundStyle(batch.options.intensity == .aggressive ? Brand.warning : .secondary)
                if batch.options.intensity != .off {
                    // beta.29: Zoom opcional (desligado de fábrica)
                    Toggle(isOn: $batch.options.zoom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Zoom (micro-recorte, rotação e perspectiva)")
                            Text(StoryIntensity.zoomHint).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if batch.options.intensity == .custom {
                        customControls
                    } else {
                        Text(Self.describe(adjustments, format: batch.options.format))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                // beta.29: limpar hash e metadados (ligado de fábrica)
                Toggle(isOn: $batch.options.cleanMetadata) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Limpar hash e metadados")
                        Text(batch.options.cleanMetadata ? StoryIntensity.cleanMetadataOnHint : StoryIntensity.cleanMetadataOffHint)
                            .font(.caption).foregroundStyle(batch.options.cleanMetadata ? Color.secondary : Brand.warning)
                    }
                }
                Toggle(isOn: $batch.options.mirror) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Espelhar horizontalmente")
                        Text("Usar apenas em imagens sem texto.").font(.caption).foregroundStyle(Brand.warning)
                    }
                }
            }

            FormSection("Linhas diagonais") {
                Toggle("Linhas diagonais", isOn: linesEnabledBinding)
                if batch.options.linesEnabled {
                    SegmentedRow("Estilo") {
                        Picker("Estilo", selection: lineStyleBinding) {
                            ForEach(StoryLineStyle.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Text(batch.options.lineStyle.hint)
                        .font(.caption).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Direção")
                        LineDirectionPicker(selection: $batch.options.lineDirection)
                    }
                    Text("A força e as medidas das linhas vêm do nível escolhido em \"Intensidade das texturas\", logo abaixo. Cada estilo tem os próprios níveis Sutil, Equilibrado e Intenso. As falhas são sorteadas em cada imagem: 10% das linhas em Desligado, 15% no Sutil, 20% no Equilibrado e 30% no Intenso. No Personalizado você escolhe a porcentagem.")
                        .font(.caption).foregroundStyle(.secondary)
                    if batch.options.texturePreset == .off {
                        Text("O nível está em Desligado: só as linhas aparecem, leves e com 10% de falhas. Para tirar as linhas, desligue a chave acima.")
                            .font(.caption).foregroundStyle(Brand.warning)
                    }
                } else {
                    Text("Desligado: nenhuma linha. O nível abaixo continua valendo para serrilhado, aberração e ofuscação.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            FormSection("Intensidade das texturas") {
                SegmentedRow("Nível") {
                    Picker("Nível", selection: texturePresetBinding) {
                        ForEach(StoryTexturePreset.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Text(batch.options.texturePreset.hint)
                    .font(.caption)
                    .foregroundStyle(batch.options.texturePreset == .intense ? Brand.warning : .secondary)
                if batch.options.texturePreset == .custom {
                    textureControls
                } else if batch.options.texture.isActive {
                    Text(Self.describe(batch.options.texture))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if batch.options.texture.isActive {
                    Text("Vale junto com a Intensidade acima. Use \"Inspecionar Antes / Depois\" para dar zoom nas letras antes de processar o lote.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            FormSection("Saída") {
                SegmentedRow("Tipo de arquivo") {
                    Picker("Tipo de arquivo", selection: $batch.options.format) {
                        ForEach(StoryOutputFormat.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Text(StoryOptions.formatHint(batch.options))
                    .font(.caption).foregroundStyle(.secondary)
                StepperRow(value: $batch.options.versionsPerImage, in: StoryOptions.versionsRange) {
                    LabeledContent("Versões por imagem") {
                        Text("\(batch.options.versions)").monospacedDigit()
                    }
                }
                if batch.options.versions > 1 {
                    Text("Cada versão sai com um sorteio diferente (story_001_v1, story_001_v2…). Total: \(batch.items.count * batch.options.versions) arquivos.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Nomes") {
                    Picker("Nomes", selection: $batch.options.naming) {
                        ForEach(StoryNaming.allCases) { Text($0.label).tag($0) }
                    }
                        .labelsHidden()
                        .fixedSize()
                }
                LabeledContent("Prefixo") {
                    TextField("Prefixo", text: $batch.options.prefix, prompt: Text("story"))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 200)
                }
                Text("Exemplo: " + StoryNames.fileName(index: 1, total: max(batch.items.count, 1), prefix: batch.options.prefix,
                                                       code: "a8f3k", naming: batch.options.naming,
                                                       ext: batch.options.format.fileExtension,
                                                       version: batch.options.versions > 1 ? 1 : nil))
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(batch.outputFolder?.lastPathComponent ?? "Nenhuma pasta escolhida")
                        if let folder = batch.outputFolder {
                            Text(folder.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Text("Cada lote cria uma pasta stories_data_hora dentro dela.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Escolher pasta…") {
                        if let url = Pickers.folder(title: "Pasta de saída dos stories", start: batch.outputFolder?.path) {
                            batch.outputFolder = url
                        }
                    }
                }
            }
        }
        .disabled(batch.running)
    }

    /// Como a imagem entra no quadro de 9:16, 4:5 ou 1:1 (no Original não há quadro para preencher).
    @ViewBuilder
    private var fitControls: some View {
        SegmentedRow("Modo") {
            Picker("Modo", selection: $batch.options.fit) {
                ForEach(StoryFit.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        Text(batch.options.fit.hint).font(.caption).foregroundStyle(.secondary)
        if batch.options.fit == .solid {
            LabeledContent("Cor de fundo") {
                Picker("Cor de fundo", selection: $batch.options.solidColor) {
                    ForEach(StorySolidColor.allCases) { Text($0.label).tag($0) }
                }
                    .labelsHidden()
                    .fixedSize()
            }
            if batch.options.solidColor == .custom {
                ColorPicker("Cor", selection: colorBinding, supportsOpacity: false)
            }
        }
    }

    @ViewBuilder
    private var customControls: some View {
        if !batch.options.zoom {
            Text(StoryIntensity.zoomOffCustomNote).font(.caption).foregroundStyle(.secondary)
        }
        Toggle("Micro-recorte e micro-rotação", isOn: $batch.options.custom.geometry)
            .disabled(!batch.options.zoom)
        if batch.options.zoom, batch.options.custom.geometry {
            slider("Recorte máximo por borda", $batch.options.custom.cropMaxPercent, StoryAdjustments.cropRange, step: 0.1, format: "até %.1f%%")
            slider("Rotação máxima", $batch.options.custom.rotationMaxDegrees, StoryAdjustments.rotationRange, step: 0.05, format: "±%.2f°")
        }
        Toggle("Micro-perspectiva (cantos)", isOn: $batch.options.custom.perspective)
            .disabled(!batch.options.zoom)
        if batch.options.zoom, batch.options.custom.perspective {
            slider("Deslocamento máximo dos cantos", $batch.options.custom.perspectiveMaxPercent, StoryAdjustments.perspectiveRange, step: 0.1, format: "±%.1f%%")
        }
        Toggle("Brilho, contraste e saturação", isOn: $batch.options.custom.photometric)
        if batch.options.custom.photometric {
            slider("Brilho", $batch.options.custom.brightnessMaxPercent, StoryAdjustments.brightnessRange, step: 0.1, format: "±%.1f%%")
            slider("Contraste", $batch.options.custom.contrastMaxPercent, StoryAdjustments.contrastRange, step: 0.1, format: "±%.1f%%")
            slider("Saturação", $batch.options.custom.saturationMaxPercent, StoryAdjustments.saturationRange, step: 0.1, format: "±%.1f%%")
        }
        Toggle("Temperatura de cor (mais quente / mais fria)", isOn: $batch.options.custom.temperature)
        if batch.options.custom.temperature {
            slider("Temperatura máxima", $batch.options.custom.temperatureMaxKelvin, StoryAdjustments.temperatureRange, step: 25, format: "±%.0fK")
        }
        Toggle("Micro-ruído (anti-banding)", isOn: $batch.options.custom.noise)
        if batch.options.custom.noise {
            slider("Amplitude máxima", $batch.options.custom.noiseMaxAmplitude, StoryAdjustments.noiseRange, step: 0.25, format: "até ±%.2f níveis")
        }
        Toggle("Riscos diagonais pixel a pixel (escurece, clareia, mantém)", isOn: $batch.options.custom.diagonal)
        if batch.options.custom.diagonal {
            slider("Intensidade máxima dos riscos", $batch.options.custom.diagonalMaxAmplitude, StoryAdjustments.diagonalRange, step: 0.5, format: "até ±%.1f níveis")
        }
        Toggle("Deslocamento de canal (R ou B)", isOn: $batch.options.custom.chromaticShift)
        if batch.options.custom.chromaticShift {
            SegmentedRow("Deslocamento máximo") {
                Picker("Deslocamento máximo", selection: $batch.options.custom.chromaticMaxPixels) {
                    Text("1px").tag(1)
                    Text("até 2px").tag(2)
                }
                .pickerStyle(.segmented)
            }
        }
        Toggle("Granulação de filme (overlay / soft-light)", isOn: $batch.options.custom.filmGrain)
        if batch.options.custom.filmGrain {
            slider("Opacidade máxima", $batch.options.custom.grainMaxOpacityPercent, StoryAdjustments.grainRange, step: 0.25, format: "até %.2f%%")
        }
        Toggle("Vinheta (bordas mais escuras ou mais claras)", isOn: $batch.options.custom.vignette)
        if batch.options.custom.vignette {
            slider("Vinheta máxima nos cantos", $batch.options.custom.vignetteMaxPercent, StoryAdjustments.vignetteRange, step: 0.5, format: "±%.1f%%")
        }
        Toggle("Micro-nitidez ou suavização (sorteado)", isOn: $batch.options.custom.detail)
        Toggle("Variar compressão JPEG (baseline/progressivo, 4:2:0/4:4:4)", isOn: $batch.options.custom.jpegVariation)
            .disabled(batch.options.format != .jpg)
    }

    private var linesEnabledBinding: Binding<Bool> {
        Binding(
            get: { batch.options.linesEnabled },
            set: { batch.options.setLinesEnabled($0) }
        )
    }

    /// beta.28: trocar para as Listras suaves com a direção em Aleatória já sugere `/` (como a referência).
    private var lineStyleBinding: Binding<StoryLineStyle> {
        Binding(
            get: { batch.options.lineStyle },
            set: { batch.options.selectLineStyle($0) }
        )
    }

    private var texturePresetBinding: Binding<StoryTexturePreset> {
        Binding(
            get: { batch.options.texturePreset },
            set: { batch.options.selectTexturePreset($0) }
        )
    }

    @ViewBuilder
    private var textureControls: some View {
        if batch.options.linesEnabled {
            Text("Linhas — \(batch.options.lineStyle.label)").font(.subheadline.weight(.semibold))
            slider("Intensidade das linhas", $batch.options.customLines.opacityPercent, StoryTexture.percentRange, step: 1, format: "%.0f%%")
            slider("Irregularidade", $batch.options.customLines.irregularity, StoryTexture.irregularityRange, step: 1, format: "%.0f%%")
            if batch.options.lineStyle == .stripe {
                slider("Espaçamento", $batch.options.customLines.spacing, StoryTexture.stripeSpacingRange, step: 1, format: "%.0f px")
                slider("Ângulo", $batch.options.customLines.angle, StoryTexture.angleRange, step: 1, format: "%.0f°")
                Text(Self.stripeCaption)
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                slider("Espaçamento", $batch.options.customLines.spacing, StoryTexture.spacingRange, step: 1, format: "%.0f px")
                slider("Espessura", $batch.options.customLines.thickness, StoryTexture.thicknessRange, step: 1, format: "%.0f px")
                if batch.options.lineStyle == .tone {
                    slider("Ângulo", $batch.options.customLines.angle, StoryTexture.angleRange, step: 1, format: "%.0f°")
                    Text("Medidas em pixels da imagem de saída. Espaçamento é a distância de uma linha à próxima, e a espessura é o miolo escuro (a borda é suave). Ângulo a partir da horizontal: 45° é a diagonal exata, mais alto deixa as linhas mais em pé (cada imagem sorteia ±3°). Irregularidade: é a parte das linhas que falha (30% = cerca de 30% dos trechos somem). O app sorteia onde ficam as falhas, a força e a posição de cada linha, e o desenho muda em cada imagem e em cada versão. Intensidade: 10–25% quase imperceptível, 50% visível (±20% de brilho), 100% forte (±35%).")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    SegmentedRow("Mistura") {
                        Picker("Mistura", selection: $batch.options.customLines.blend) {
                            ForEach(StoryLineBlend.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("**Hard-light:** a faixa escura puxa para o preto e o realce para o branco com a mesma força em qualquer cor. É o mais contrastado: aparece até sobre texto branco e fundo preto.")
                        Text("**Overlay:** depende do tom de baixo. Nas áreas escuras o realce quase some, e nas claras a faixa escura fica mais leve. Fica mais integrado à imagem e menos marcado.")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Text("Medidas em pixels da imagem de saída, na horizontal, sempre a 45° e pixel exato. A espessura nunca passa do espaçamento menos 2 px. Irregularidade: é a parte das linhas que falha (30% = cerca de 30% dos trechos somem). O app sorteia onde ficam as falhas, a força e a posição de cada linha, e o desenho muda em cada imagem e em cada versão. Intensidade: 10–25% sutil, 50% bem marcado, 80–100% forte.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
        }
        Toggle("Serrilhado das bordas (quebra o anti-aliasing)", isOn: $batch.options.customTexture.jitter)
        if batch.options.customTexture.jitter {
            slider("Nível de serrilhado", $batch.options.customTexture.jitterPercent, StoryTexture.percentRange, step: 1, format: "%.0f%%")
            Text("Só nas bordas de alto contraste (texto, botões e contornos). O resto da foto não muda.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Toggle("Aberração cromática RGB (R e B em sentidos opostos)", isOn: $batch.options.customTexture.aberration)
        if batch.options.customTexture.aberration {
            slider("Deslocamento RGB", $batch.options.customTexture.aberrationPercent, StoryTexture.percentRange, step: 1, format: "%.0f%%")
            let px = 1 + Int((Double(StoryTexture.aberrationMaxPixels - 1) * batch.options.customTexture.aberrationPercent / 100).rounded())
            Text("Cerca de \(px) px no nível escolhido (1 a \(StoryTexture.aberrationMaxPixels) px).")
                .font(.caption).foregroundStyle(.secondary)
        }
        Toggle("Ofuscação do contraste (bloom + micro-desfoque)", isOn: $batch.options.customTexture.bloom)
        if batch.options.customTexture.bloom {
            slider("Nível de ofuscação", $batch.options.customTexture.bloomPercent, StoryTexture.percentRange, step: 1, format: "%.0f%%")
            Text("Baixo: letras só levemente estilizadas. Alto: perto do limite da leitura.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// beta.28: legenda do Personalizado das Listras suaves.
    static let stripeCaption = "Medidas em pixels da imagem de saída. Espaçamento é a distância de uma listra clara até a próxima (a referência tem 12 px em 1080 px de largura); com a irregularidade, cada listra sai um pouco mais larga ou mais estreita que isso. Ângulo a partir da horizontal: 55° é o da referência (cada imagem sorteia ±3°). Irregularidade: é a parte das linhas que falha (30% = cerca de 30% dos trechos somem). O app sorteia onde ficam as falhas, a força e a posição de cada linha, e o desenho muda em cada imagem e em cada versão. Intensidade: 35% sutil (±5,6% de brilho), 60% igual à referência (±9,6%), 85% forte (±13,6%)."

    /// Resumo das texturas do preset em uma linha.
    static func describe(_ t: StoryTexture) -> String {
        var parts: [String] = []
        if !t.lines {
            parts.append("sem linhas")
        } else {
            switch t.lineStyle {
            case .tone:
                parts.append("linhas no tom (mantêm a cor) \(t.lineDirection.label.lowercased()), \(Int(t.lineOpacityPercent))%, \(Int(t.lineAngle))°, espaçamento \(Int(t.lineSpacing)) px, espessura \(Int(t.lineThickness)) px, irregularidade \(Int(t.lineIrregularity))%")
            case .ink:
                parts.append("linhas em gravura \(t.lineDirection.label.lowercased()), \(Int(t.lineOpacityPercent))%, espaçamento \(Int(t.lineSpacing)) px, espessura \(Int(t.lineThickness)) px, irregularidade \(Int(t.lineIrregularity))%, \(t.lineBlend.label)")
            case .stripe:
                parts.append("listras suaves (neutras) \(t.lineDirection.label.lowercased()), \(Int(t.lineOpacityPercent))%, \(Int(t.lineAngle))°, espaçamento \(Int(t.lineSpacing)) px, irregularidade \(Int(t.lineIrregularity))%")
            }
        }
        if t.jitter { parts.append("serrilhado \(Int(t.jitterPercent))%") }
        if t.aberration { parts.append("aberração RGB \(Int(t.aberrationPercent))%") }
        if t.bloom { parts.append("ofuscação \(Int(t.bloomPercent))%") }
        return "Sorteado por imagem (70% a 100% do nível): " + (parts.isEmpty ? "nenhum efeito" : parts.joined(separator: " · ")) + "."
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double, format: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: value, in: range, step: step).frame(width: 150)
                Text(String(format: format, value.wrappedValue).replacingOccurrences(of: ".", with: ","))
                    .font(.caption.monospacedDigit())
                    .frame(width: 96, alignment: .trailing)
            }
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: {
                let c = batch.options.customColor
                return Color(.sRGB, red: c.r, green: c.g, blue: c.b)
            },
            set: { newValue in
                guard let ns = NSColor(newValue).usingColorSpace(.sRGB) else { return }
                batch.options.customColor = RGBColor(r: Double(ns.redComponent), g: Double(ns.greenComponent), b: Double(ns.blueComponent))
            }
        )
    }

    /// Resumo do preset em uma linha.
    static func describe(_ a: StoryAdjustments, format: StoryOutputFormat) -> String {
        var parts: [String] = []
        if a.geometry {
            parts.append(String(format: "recorte %.1f–%.1f%% e rotação ±%.1f°", a.cropMinPercent, a.cropMaxPercent, a.rotationMaxDegrees))
        }
        if a.perspective { parts.append(String(format: "perspectiva ±%.1f%%", a.perspectiveMaxPercent)) }
        if a.photometric {
            parts.append(String(format: "brilho e contraste ±%.0f%%, saturação ±%.1f%%", a.brightnessMaxPercent, a.saturationMaxPercent))
        }
        if a.temperature { parts.append(String(format: "temperatura ±%.0fK", a.temperatureMaxKelvin)) }
        if a.noise { parts.append(String(format: "ruído ±%.1f–%.1f", a.noiseMinAmplitude, a.noiseMaxAmplitude)) }
        if a.diagonal { parts.append(String(format: "riscos diagonais ±%.0f–%.0f", a.diagonalMinAmplitude, a.diagonalMaxAmplitude)) }
        if a.chromaticShift { parts.append(a.chromaticMaxPixels >= 2 ? "deslocamento de canal até 2px" : "deslocamento de canal 1px") }
        if a.filmGrain { parts.append(String(format: "granulação %.0f–%.0f%%", a.grainMinOpacityPercent, a.grainMaxOpacityPercent)) }
        if a.vignette { parts.append(String(format: "vinheta ±%.0f%%", a.vignetteMaxPercent)) }
        if a.detail { parts.append("nitidez ou suavização") }
        if a.jpegVariation, format == .jpg { parts.append("JPEG baseline/progressivo e 4:2:0/4:4:4") }
        if parts.isEmpty { return "Nenhuma etapa ligada." }
        return "Sorteado por imagem: " + parts.joined(separator: " · ").replacingOccurrences(of: ".", with: ",") + "."
    }

    // MARK: - Preview

    private var previewCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Antes / Depois").font(.headline)
                    Spacer()
                    if batch.previewLoading { ProgressView().controlSize(.small) }
                    Button {
                        if let id = batch.selectedID { batch.reroll(id) }
                    } label: {
                        Label("Novo sorteio", systemImage: "dice")
                    }
                    .controlSize(.small)
                    .disabled(batch.selected == nil || batch.running)
                    .help("Sorteia outros valores para esta imagem, dentro dos mesmos limites")
                }
                Button {
                    showInspector = true
                } label: {
                    Label("Inspecionar Antes / Depois", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(batch.selected == nil)
                .help("Abre o antes e depois em tela grande, com cortina, zoom e arrastar")
                if let item = batch.selected {
                    HStack(alignment: .top, spacing: 10) {
                        previewPane("Antes", batch.previewBefore)
                        previewPane(batch.previewAfter.map { "Depois · \($0.width)×\($0.height)" } ?? "Depois", batch.previewAfter)
                    }
                    Text(item.url.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
                    if batch.options.versions > 1 {
                        Stepper(value: $batch.previewVersion, in: 1...batch.options.versions) {
                            Text("Versão \(batch.previewVersion) de \(batch.options.versions)").font(.caption)
                        }
                        .controlSize(.small)
                        .disabled(batch.running)
                    }
                    if !batch.previewSummary.isEmpty {
                        Text(batch.previewSummary).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if case let .failed(msg) = item.status { ErrorLabel(text: msg) }
                } else {
                    Text("Adicione imagens para ver o antes e depois com as configurações atuais.")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
        }
    }

    private func previewPane(_ title: String, _ image: CGImage?) -> some View {
        // beta.37: o quadro acompanha a proporção da imagem (até a altura do 9:16), sem tarja preta que pareça parte dela
        let height: CGFloat = image.map { min(242, (136 * CGFloat($0.height) / CGFloat(max($0.width, 1))).rounded()) } ?? 242
        return VStack(spacing: 4) {
            ZStack {
                Rectangle().fill(Color.black)
                if let image {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: 136, height: max(height, 24))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Brand.stroke))
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: - Processar

    private var runBar: some View {
        ActionBar(maxWidth: 1120) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(statusTitle).font(.headline).monospacedDigit()
                        if batch.running {
                            Text("Dá para trocar de aba enquanto roda.").font(.caption).foregroundStyle(.secondary)
                        } else if batch.outputFolder == nil, !batch.items.isEmpty {
                            Text("Falta escolher a pasta de saída, na seção Saída.").font(.caption).foregroundStyle(Brand.warning)
                        }
                        if batch.failedCount > 0 {
                            Text("\(batch.failedCount) com erro — passe o mouse na miniatura para ver o motivo")
                                .font(.caption).foregroundStyle(Brand.red)
                        }
                        if let folder = batch.lastRunFolder, !batch.running, batch.doneCount > 0 {
                            Text(folder.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    Spacer()
                    if batch.running {
                        Button(role: .cancel) {
                            batch.cancel()
                        } label: {
                            Label(batch.cancelling ? "Cancelando…" : "Cancelar", systemImage: "stop.fill").padding(.horizontal, 6)
                        }
                        .controlSize(.large)
                        .disabled(batch.cancelling)
                    } else {
                        if let folder = batch.lastRunFolder, batch.doneCount > 0 {
                            Button {
                                AppInfo.open(folder)
                            } label: {
                                Label("Abrir pasta", systemImage: "folder")
                            }
                            .controlSize(.large)
                            Button {
                                batch.makeZip()
                            } label: {
                                Label(batch.zipping ? "Compactando…" : "Baixar Tudo (.ZIP)", systemImage: "doc.zipper")
                            }
                            .controlSize(.large)
                            .disabled(batch.zipping)
                        }
                        Button {
                            batch.start()
                        } label: {
                            Label("Processar lote", systemImage: "play.fill").padding(.horizontal, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(batch.items.isEmpty || batch.outputFolder == nil)
                    }
                }
                if batch.running || batch.processedOutputs > 0 {
                    ProgressView(value: Double(batch.processedOutputs), total: Double(max(batch.totalOutputs, 1)))
                }
            }
        }
    }

    private var statusTitle: String {
        let total = batch.items.count
        if batch.running {
            return batch.totalOutputs > total
                ? "\(batch.processedOutputs) de \(batch.totalOutputs) arquivos processados"
                : "\(batch.processedOutputs) de \(total) imagens processadas"
        }
        if batch.finishedCount > 0 {
            return batch.totalOutputs > total
                ? "\(batch.writtenOutputs) de \(batch.totalOutputs) arquivos prontos"
                : "\(batch.doneCount) de \(total) imagens prontas"
        }
        return total == 0 ? "Nenhuma imagem na lista" : "\(total) imagem(ns) prontas para processar"
    }
}

/// Miniatura de uma imagem do lote, com o status e o botão de remover.
struct StoryTile: View {
    let item: StoryBatch.Item
    let selected: Bool
    let canRemove: Bool
    let onRemove: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Thumb(url: item.url, maxPixel: 200)
                .frame(width: 86, height: 86)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(selected ? Brand.red : Brand.stroke, lineWidth: selected ? 2 : 1)
                )
                .overlay(alignment: .bottomLeading) { badge.padding(5) }
            if canRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.65))
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .padding(4)
                .help("Remover da lista")
            }
        }
        .contentShape(Rectangle())
        .help("\(item.url.lastPathComponent)\n\(item.status.label)\(item.summary.map { "\n\($0)" } ?? "")")
    }

    @ViewBuilder
    private var badge: some View {
        switch item.status {
        case .pending:
            EmptyView()
        case .processing:
            ProgressView().controlSize(.mini)
                .padding(3)
                .background(Color.black.opacity(0.6), in: Circle())
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Brand.success)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Brand.red)
        case .cancelled:
            Image(systemName: "minus.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.gray)
        }
    }
}

/// Botões grandes de direção das linhas, cada um com o desenho da direção (beta.25).
struct LineDirectionPicker: View {
    @Binding var selection: StoryLineDirection

    var body: some View {
        HStack(spacing: 8) {
            ForEach(StoryLineDirection.allCases) { direction in
                let selected = selection == direction
                Button {
                    selection = direction
                } label: {
                    VStack(spacing: 5) {
                        LineDirectionGlyph(direction: direction)
                            .frame(width: 48, height: 30)
                        Text(direction.shortLabel)
                            .font(.caption.weight(selected ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(selected ? Brand.red.opacity(0.22) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(selected ? Brand.red : Color.white.opacity(0.12), lineWidth: selected ? 2 : 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(direction.label)
            }
        }
    }
}

/// Desenho pequeno de cada direção: \, /, X ou o símbolo de sorteio.
struct LineDirectionGlyph: View {
    let direction: StoryLineDirection

    var body: some View {
        if direction == .random {
            Image(systemName: "shuffle")
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Canvas { ctx, size in
                let h = size.height
                var path = Path()
                var x: CGFloat = -h
                while x < size.width + h {
                    if direction != .slash {
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x + h, y: h))
                    }
                    if direction != .backslash {
                        path.move(to: CGPoint(x: x + h, y: 0))
                        path.addLine(to: CGPoint(x: x, y: h))
                    }
                    x += 8
                }
                ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4))
                ctx.stroke(path, with: .color(.white.opacity(0.85)), lineWidth: 1.6)
            }
        }
    }
}
