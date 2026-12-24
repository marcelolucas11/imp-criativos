import SwiftUI
import AppKit

/// 1.0.0-beta.32: aba "Editor de vídeo". Mesma estrutura do Camuflador: vídeos em cima, opções à esquerda,
/// prévia à direita, barra embaixo. Tudo no Mac, sem IA.
struct VideoEditorView: View {
    @ObservedObject var batch = VideoBatch.shared
    @State private var dropTargeted = false
    @State private var showPlayer = false
    @State private var showReport = false
    // usados em VideoTextSection.swift
    @State var presetName = ""
    @State var styleOpen: Set<VideoTextSlot> = VideoEditorView.stylesOpenAtStart
    /// Quadros de estilo já abertos (só o roteiro de capturas do CI muda isto).
    static var stylesOpenAtStart: Set<VideoTextSlot> = []
    @AppStorage("videoEditor.safeArea") private var showSafeArea = false

    var o: VideoOptions { batch.options }

    var body: some View {
        ScrollView {
            PageColumn(maxWidth: 1120, spacing: 18) {
                PageHeader(title: "Editor de vídeo",
                           subtitle: "Até \(VideoBatch.maxItems) vídeos por vez: capa no primeiro frame, textos na tela, vídeo no final, formato, corte, logo, som e limpeza de metadados. Roda no Mac, sem internet, sem IA e sem custo.")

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
        .sheet(isPresented: $showPlayer) { VideoPreviewSheet() }
        .sheet(isPresented: $showReport) { VideoReportSheet() }
    }

    // MARK: - Vídeos

    private var filesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Vídeos").font(.headline)
                    Text("\(batch.items.count)/\(VideoBatch.maxItems)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(batch.items.count >= VideoBatch.maxItems ? Brand.warning : .secondary)
                    Spacer()
                    Button(action: pick) { Label("Anexar", systemImage: "plus") }
                        .disabled(batch.running || batch.items.count >= VideoBatch.maxItems)
                    Button(role: .destructive) {
                        batch.clear()
                    } label: {
                        Label("Limpar tudo", systemImage: "trash")
                    }
                    .disabled(batch.running || batch.items.isEmpty)
                }

                if batch.items.isEmpty {
                    Button(action: pick) {
                        DropPrompt(title: "Arraste até \(VideoBatch.maxItems) vídeos ou uma pasta para cá",
                                   hint: "ou clique para anexar · MP4, MOV, M4V, WebM, MKV e AVI", targeted: dropTargeted)
                    }
                    .buttonStyle(.plain)
                    .disabled(batch.running)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 86, maximum: 96), spacing: 10)], alignment: .leading, spacing: 10) {
                        ForEach(batch.items) { item in
                            VideoTile(item: item, selected: item.id == batch.selectedID, canRemove: !batch.running) {
                                batch.remove(item.id)
                            }
                            .onTapGesture { batch.selectedID = item.id }
                        }
                    }
                    Text("Clique num vídeo para ver o antes e depois. Arraste mais vídeos para adicionar. As opções abaixo valem para todos.")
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

    private func pick() { batch.add(Pickers.videos(title: "Anexar vídeos")) }

    // MARK: - Controles

    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            FormSection("O que fazer") {
                segmented("Modo", $batch.options.mode, VideoMode.allCases) { $0.label }
                hint(o.mode.hint)
            }
            if o.mode == .edit {
                Group {
                    presetSection
                    finishSection
                    formatSection
                    coverSection
                    textSection
                    endSection
                }
                Group {
                    cutSection
                    pictureSection
                    filmSection
                    logoSection
                    soundSection
                    voiceSection
                }
            }
            outputSection
        }
        .disabled(batch.running)
    }

    private var formatSection: some View {
        FormSection("Formato e enquadramento") {
            SegmentedRow("Formato") { segmented("Formato", $batch.options.format, VideoFormat.allCases) { $0.label } }
            hint(o.format.hint)
            SegmentedRow("Enquadramento") { segmented("Enquadramento", $batch.options.fit, VideoFit.allCases) { $0.label } }
            hint(o.fit.hint)
            if o.fit == .solid { ColorPicker("Cor de fundo", selection: color($batch.options.backColor), supportsOpacity: false) }
        }
    }

    private var coverSection: some View {
        FormSection("Capa") {
            toggle("Capa no primeiro frame", $batch.options.coverEnabled, VideoLabels.coverHint)
            if o.coverEnabled {
                CoverSlots(files: $batch.options.coverFiles)
                SegmentedRow("Duração da capa") { segmented("Duração da capa", $batch.options.coverTime, VideoCoverTime.allCases) { $0.label } }
                if o.coverFiles.count > 1 {
                    SegmentedRow("Mais de uma capa") { segmented("Mais de uma capa", $batch.options.coverUse, VideoCoverUse.allCases) { $0.label } }
                    hint(o.coverUse.hint)
                }
                toggle("Salvar a capa também em JPG", $batch.options.coverImage, VideoLabels.coverImageHint)
            }
        }
    }

    private var endSection: some View {
        FormSection("Final") {
            toggle("Vídeo no final", $batch.options.endEnabled, VideoLabels.endHint)
            if o.endEnabled {
                FileSlot(file: $batch.options.endFile, extensions: Paths.videoExtensions.union(Paths.imageExtensions),
                         title: "Arraste o vídeo ou a imagem do final para cá", hint: "ou clique para escolher",
                         picker: "Escolher o vídeo do final", symbol: o.endFile.map(VideoBatch.isImage) == true ? "photo" : "film")
                if let end = o.endFile, VideoBatch.isImage(end) {
                    StepperRow(value: $batch.options.endSeconds, in: VideoOptions.endSecondsRange) {
                        LabeledContent("Segundos na tela") { Text("\(o.endSeconds)").monospacedDigit() }
                    }
                }
                SegmentedRow("Passagem") { segmented("Passagem", $batch.options.join, VideoJoin.allCases) { $0.label } }
            }
        }
    }

    private var cutSection: some View {
        FormSection("Corte e ritmo") {
            slider("Tirar do início", $batch.options.trimStart, VideoOptions.trimRange, step: 0.1) { decimal("%.1f s", $0) }
            slider("Tirar do fim", $batch.options.trimEnd, VideoOptions.trimRange, step: 0.1) { decimal("%.1f s", $0) }
            slider("Velocidade", $batch.options.speed, VideoOptions.speedRange, step: 0.05) { decimal("%.2f×", $0) }
            SegmentedRow("Duração máxima") { segmented("Duração máxima", $batch.options.limit, VideoLimit.allCases) { $0.label } }
            hint(VideoLabels.limitHint)
        }
    }

    private var pictureSection: some View {
        FormSection("Imagem") {
            slider("Brilho", $batch.options.brightness, VideoOptions.adjustRange, step: 1, text: signed)
            slider("Contraste", $batch.options.contrast, VideoOptions.adjustRange, step: 1, text: signed)
            slider("Saturação", $batch.options.saturation, VideoOptions.adjustRange, step: 1, text: signed)
            slider("Tons médios", $batch.options.gamma, VideoOptions.adjustRange, step: 1, text: signed)
            Toggle("Mais nitidez", isOn: $batch.options.sharpen)
            slider("Zoom", $batch.options.zoom, VideoOptions.zoomRange, step: 1) { decimal("%.0f%%", $0) }
            hint(VideoLabels.zoomHint)
            toggle("Espelhar", $batch.options.mirror, VideoLabels.mirrorHint, color: o.mirror ? Brand.warning : .secondary)
        }
    }

    private var logoSection: some View {
        FormSection("Logo ou selo") {
            toggle("Logo ou selo por cima", $batch.options.logoEnabled, VideoLabels.logoHint)
            if o.logoEnabled {
                FileSlot(file: $batch.options.logoFile, extensions: Paths.imageExtensions, title: "Arraste a imagem para cá",
                         hint: "ou clique para escolher · de preferência PNG com fundo transparente", picker: "Escolher o logo ou selo", symbol: "photo")
                LabeledContent("Posição") {
                    Picker("Posição", selection: $batch.options.logoPlace) {
                        ForEach(VideoLogoPlace.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                slider("Tamanho", $batch.options.logoSize, VideoOptions.logoSizeRange, step: 1) { decimal("%.0f%% da largura", $0) }
                slider("Opacidade", $batch.options.logoOpacity, VideoOptions.logoOpacityRange, step: 1) { decimal("%.0f%%", $0) }
                if o.format == .story || o.format == .original {
                    toggle("Manter na área segura", $batch.options.logoSafe, VideoLabels.logoSafeHint)
                }
            }
        }
    }

    private var soundSection: some View {
        FormSection("Som") {
            segmented("Som", $batch.options.sound, VideoSound.allCases) { $0.label }
            hint(o.sound.hint)
            if o.usesMusic {
                ForEach(Array(o.musicFiles.enumerated()), id: \.element) { i, _ in
                    FileSlot(file: musicBinding(i), extensions: VideoOptions.musicExtensions, title: "", hint: "", picker: "Escolher a trilha", symbol: "music.note")
                }
                if o.musicFiles.count < VideoOptions.maxMusics {
                    FileSlot(file: musicBinding(o.musicFiles.count), extensions: VideoOptions.musicExtensions,
                             title: o.musicFiles.isEmpty ? "Arraste a trilha para cá" : "Mais uma trilha para testar",
                             hint: "ou clique para escolher · MP3, M4A, WAV, AAC, FLAC e OGG", picker: "Escolher a trilha", symbol: "music.note")
                }
                hint(VideoLabels.musicHint)
                slider("Volume da trilha", $batch.options.musicVolume, VideoOptions.musicRange, step: 1) { decimal("%.0f%%", $0) }
            }
            if o.sound != .mute { toggle("Nivelar o volume", $batch.options.levelSound, VideoLabels.levelHint) }
        }
    }

    private var outputSection: some View {
        FormSection("Saída") {
            if o.mode == .edit {
                toggle("Limpar hash e metadados", $batch.options.cleanMetadata, o.cleanMetadata ? VideoLabels.cleanOnHint : VideoLabels.cleanOffHint,
                       color: o.cleanMetadata ? .secondary : Brand.warning)
                SegmentedRow("Qualidade") { segmented("Qualidade", $batch.options.quality, VideoQuality.allCases) { $0.label } }
                hint(o.quality.hint)
                SegmentedRow("Quadros por segundo") { segmented("Quadros por segundo", $batch.options.rate, VideoRate.allCases) { $0.label } }
            }
            LabeledContent("Nomes") {
                Picker("Nomes", selection: $batch.options.naming) {
                    ForEach(VideoNaming.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            if o.naming == .sequential {
                LabeledContent("Prefixo") {
                    TextField("Prefixo", text: $batch.options.prefix, prompt: Text("video"))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 200)
                }
            }
            Text("Exemplo: " + VideoNames.base(index: 1, total: max(batch.items.count, 1), options: o,
                                               original: batch.items.first?.url.deletingPathExtension().lastPathComponent ?? "criativo",
                                               tail: VideoNames.tail(o, VideoVersion())) + ".mp4")
                .font(.caption.monospaced()).foregroundStyle(.secondary)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(batch.outputFolder?.lastPathComponent ?? "Nenhuma pasta escolhida")
                    if let folder = batch.outputFolder {
                        Text(folder.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Text("Cada lote cria uma pasta videos_data_hora dentro dela.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Escolher pasta…") {
                    if let url = Pickers.folder(title: "Pasta de saída dos vídeos", start: batch.outputFolder?.path) { batch.outputFolder = url }
                }
            }
        }
    }

    // MARK: - Peças dos controles

    func hint(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    func segmented<T: Hashable & Identifiable>(_ title: String, _ value: Binding<T>, _ all: [T], label: @escaping (T) -> String) -> some View {
        Picker(title, selection: value) {
            ForEach(all) { Text(label($0)).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    func toggle(_ title: String, _ value: Binding<Bool>, _ help: String, color: Color = .secondary) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(help).font(.caption).foregroundStyle(color)
            }
        }
    }

    func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double,
                        text: @escaping (Double) -> String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 * 100).rounded() / 100 }), in: range, step: step)
                    .frame(width: 150)
                Text(text(value.wrappedValue)).font(.caption.monospacedDigit()).frame(width: 96, alignment: .trailing)
            }
        }
    }

    func decimal(_ format: String, _ v: Double) -> String { String(format: format, v).replacingOccurrences(of: ".", with: ",") }
    func signed(_ v: Double) -> String { v > 0 ? "+\(Int(v))%" : v < 0 ? "−\(Int(-v))%" : "0%" }

    func color(_ value: Binding<RGBColor>) -> Binding<Color> {
        Binding(
            get: { Color(.sRGB, red: value.wrappedValue.r, green: value.wrappedValue.g, blue: value.wrappedValue.b) },
            set: { newValue in
                guard let ns = NSColor(newValue).usingColorSpace(.sRGB) else { return }
                value.wrappedValue = RGBColor(r: Double(ns.redComponent), g: Double(ns.greenComponent), b: Double(ns.blueComponent))
            }
        )
    }

    /// Trilha na posição `i`; a posição depois da última acrescenta uma.
    private func musicBinding(_ i: Int) -> Binding<String?> {
        Binding(get: { i < batch.options.musicFiles.count ? batch.options.musicFiles[i] : nil }, set: { file in
            var list = batch.options.musicFiles
            if let file {
                guard !list.contains(file) else { return }
                if i < list.count { list[i] = file } else { list.append(file) }
            } else if i < list.count {
                list.remove(at: i)
            }
            batch.options.musicFiles = list
        })
    }

    // MARK: - Prévia

    private var moments: [VideoMoment] {
        var m: [VideoMoment] = []
        if !o.covers.isEmpty { m.append(.cover) }
        m.append(.main)
        if o.usesEnd, o.endFile != nil { m.append(.end) }
        return m
    }

    private var previewCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Antes / Depois").font(.headline)
                    Spacer()
                    if batch.previewLoading { ProgressView().controlSize(.small) }
                }
                Button {
                    showPlayer = true
                } label: {
                    Label("Assistir prévia", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(batch.selected?.info == nil || batch.selected?.problem != nil || batch.running || o.missing != nil)
                .help("Monta uma versão leve do vídeo selecionado, com capa, final e som, e toca aqui no app")

                if let item = batch.selected {
                    selectedPreview(item)
                } else {
                    Text("Adicione vídeos para ver o antes e depois com as configurações atuais.")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
        }
    }

    @ViewBuilder
    private func selectedPreview(_ item: VideoBatch.Item) -> some View {
        let size = outputSize(item)
        let wide = size.w > size.h
        let safe = o.mode == .edit && VideoPlan.hasSafeArea(size)
        let layout = wide ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))

        if moments.count > 1 { segmented("Trecho", $batch.previewMoment, moments) { $0.label } }
        layout {
            pane("Antes", batch.previewBefore, wide: wide, safe: false)
            pane(o.mode == .clean ? "Depois (igual)" : "Depois · \(size.w)×\(size.h)", batch.previewAfter, wide: wide, safe: safe && showSafeArea)
        }
        if batch.previewMoment == .main, let info = item.info, info.hasVideo {
            let end = max(0.1, o.mode == .clean ? info.duration : (info.duration - o.trimStart - o.trimEnd) / o.speed)
            VStack(alignment: .leading, spacing: 2) {
                Text("Momento").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Slider(value: Binding(get: { min(batch.previewTime, end) }, set: { batch.previewTime = $0 }), in: 0...end)
                        .controlSize(.small)
                        .accessibilityLabel("Momento do vídeo mostrado na prévia")
                    Text(VideoPlan.clock(min(batch.previewTime, end))).font(.caption.monospacedDigit()).frame(width: 32, alignment: .trailing)
                }
            }
        }
        if o.versions > 1, o.versions <= VideoOptions.maxVersions {
            let shown = min(max(batch.previewVersion, 1), o.versions)
            Stepper(value: $batch.previewVersion, in: 1...o.versions) {
                Text("Versão \(shown) de \(o.versions): \(o.versionLabel(o.versionList[shown - 1]))").font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            .controlSize(.small)
        }
        if safe {
            Toggle("Mostrar área segura da Meta", isOn: $showSafeArea).toggleStyle(.checkbox).font(.caption)
            if showSafeArea { small(VideoLabels.safeAreaHint) }
        }
        Text(item.url.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
        if let info = item.info { small("Original: " + VideoPlan.describe(info)) }
        if !batch.previewSummary.isEmpty { small("Resultado: " + batch.previewSummary) }
        ForEach(batch.previewNotes, id: \.self) { note in
            Label(note, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Brand.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let error = item.problem ?? batch.previewError ?? failure(item) { ErrorLabel(text: error) }
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func failure(_ item: VideoBatch.Item) -> String? {
        if case let .failed(msg) = item.status { return msg }
        return nil
    }

    private func outputSize(_ item: VideoBatch.Item) -> VideoSources.Size {
        guard let info = item.info, info.hasVideo else { return VideoSources.Size(w: 1080, h: 1920) }
        return o.mode == .clean ? VideoSources.Size(w: info.width, h: info.height) : VideoPlan.size(o, info)
    }

    private func pane(_ title: String, _ image: CGImage?, wide: Bool, safe: Bool) -> some View {
        let w: CGFloat = wide ? 284 : 136, h: CGFloat = wide ? 160 : 242
        return VStack(spacing: 4) {
            ZStack {
                Rectangle().fill(Color.black)
                if let image {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    if safe { SafeAreaBands(width: w, height: h) }
                } else if batch.previewLoading {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: w, height: h)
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
                        } else if !batch.items.isEmpty, let why = batch.blocker {
                            Text(why).font(.caption).foregroundStyle(Brand.warning)
                        } else if o.versions > 1, batch.writtenOutputs == 0 {
                            Text("Cada vídeo sai em \(o.versionsText). Total: \(batch.items.count * o.versions) arquivos.").font(.caption).foregroundStyle(.secondary)
                        }
                        if batch.failedCount > 0 {
                            Text("\(batch.failedCount) com erro — passe o mouse na miniatura para ver o motivo")
                                .font(.caption).foregroundStyle(Brand.red)
                        }
                        if let folder = batch.lastRunFolder, !batch.running, batch.writtenOutputs > 0 {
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
                        if let folder = batch.lastRunFolder, batch.writtenOutputs > 0 {
                            Button {
                                AppInfo.open(folder)
                            } label: {
                                Label("Abrir pasta", systemImage: "folder")
                            }
                            .controlSize(.large)
                            if !batch.report.isEmpty {
                                Button {
                                    showReport = true
                                } label: {
                                    Label("Relatório", systemImage: "checklist")
                                }
                                .controlSize(.large)
                            }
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
                        .disabled(batch.items.isEmpty || batch.blocker != nil)
                    }
                }
                if batch.running || batch.processedOutputs > 0 {
                    ProgressView(value: batch.overallProgress)
                }
            }
        }
    }

    private var statusTitle: String {
        let total = batch.items.count
        if batch.running {
            return batch.totalOutputs > total
                ? "\(batch.processedOutputs) de \(batch.totalOutputs) arquivos processados"
                : "\(batch.processedOutputs) de \(total) vídeos processados"
        }
        if batch.finishedCount > 0 {
            return batch.totalOutputs > total
                ? "\(batch.writtenOutputs) de \(batch.totalOutputs) arquivos prontos"
                : "\(batch.doneCount) de \(total) vídeos prontos"
        }
        return total == 0 ? "Nenhum vídeo na lista" : "\(total) vídeo(s) na lista"
    }
}

/// Miniatura de um vídeo do lote, com a duração (ou a porcentagem), o status e o botão de remover.
struct VideoTile: View {
    let item: VideoBatch.Item
    let selected: Bool
    let canRemove: Bool
    let onRemove: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.35))
                if let thumb = item.thumb {
                    Image(decorative: thumb, scale: 1).resizable().scaledToFit()
                } else if item.info == nil, item.problem == nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "film").font(.system(size: 22)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 86, height: 86)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? Brand.red : Brand.stroke, lineWidth: selected ? 2 : 1)
            )
            .overlay(alignment: .bottomLeading) { badge.padding(5) }
            .overlay(alignment: .bottomTrailing) {
                if let corner {
                    Text(corner)
                        .font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .padding(5)
                }
            }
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
                .accessibilityLabel("Remover \(item.url.lastPathComponent) da lista")
            }
        }
        .contentShape(Rectangle())
        .help(tip)
    }

    private var corner: String? {
        if item.status == .processing { return "\(Int(item.progress * 100))%" }
        guard let info = item.info, info.hasVideo else { return nil }
        return VideoPlan.clock(info.duration)
    }

    private var tip: String {
        var lines = [item.url.lastPathComponent]
        if let info = item.info { lines.append(VideoPlan.describe(info)) }
        lines.append(item.problem ?? item.status.label)
        if let summary = item.summary { lines.append(summary) }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private var badge: some View {
        if item.problem != nil {
            mark("exclamationmark.triangle.fill", Brand.red)
        } else {
            switch item.status {
            case .pending, .processing: EmptyView()
            case .done: mark("checkmark.circle.fill", Brand.success)
            case .failed: mark("exclamationmark.triangle.fill", Brand.red)
            case .cancelled: mark("minus.circle.fill", .gray)
            }
        }
    }

    private func mark(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).symbolRenderingMode(.palette).foregroundStyle(.white, color)
    }
}

/// Faixas que a Meta cobre em 9:16: 14% em cima, 35% embaixo e 6% de cada lado.
private struct SafeAreaBands: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().frame(height: height * 0.14)
            HStack(spacing: 0) {
                Rectangle().frame(width: width * 0.06)
                Spacer(minLength: 0)
                Rectangle().frame(width: width * 0.06)
            }
            Rectangle().frame(height: height * 0.35)
        }
        .foregroundStyle(Brand.red.opacity(0.35))
        .allowsHitTesting(false)
    }
}

/// Um arquivo de apoio (final, logo ou trilha): área pontilhada vazia ou o nome com Trocar e Tirar.
private struct FileSlot: View {
    @Binding var file: String?
    let extensions: Set<String>
    let title: String
    let hint: String
    let picker: String
    let symbol: String
    @State private var targeted = false

    var body: some View {
        Group {
            if let file {
                HStack(spacing: 12) {
                    IconTile(symbol: symbol, size: 32)
                    Text(URL(fileURLWithPath: file).lastPathComponent).lineLimit(1).truncationMode(.middle).help(file)
                    Spacer()
                    Button("Trocar", action: choose)
                    Button { self.file = nil } label: { Image(systemName: "xmark") }
                        .help("Tirar")
                        .accessibilityLabel("Tirar")
                }
                .padding(targeted ? 8 : 0)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Brand.red, lineWidth: targeted ? 2 : 0))
            } else {
                Button(action: choose) { DropPrompt(title: title, hint: hint, targeted: targeted, minHeight: 110) }
                    .buttonStyle(.plain)
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in take(urls) } isTargeted: { targeted = $0 }
    }

    private func choose() {
        if let url = Pickers.file(title: picker, extensions: extensions) { _ = take([url]) }
    }

    private func take(_ urls: [URL]) -> Bool {
        guard let url = urls.first(where: { extensions.contains($0.pathExtension.lowercased()) }) else { return false }
        file = url.path
        return true
    }
}

/// As capas escolhidas, com miniatura.
private struct CoverSlots: View {
    @Binding var files: [String]
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if files.isEmpty {
                Button(action: choose) {
                    DropPrompt(title: "Arraste a imagem da capa para cá", hint: "ou clique para escolher · até \(VideoOptions.maxCovers) capas · JPG, PNG, WebP e HEIC",
                               targeted: targeted, minHeight: 110)
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78, maximum: 88), spacing: 10)], alignment: .leading, spacing: 10) {
                    ForEach(files, id: \.self) { file in
                        Thumb(url: URL(fileURLWithPath: file), maxPixel: 200)
                            .frame(width: 78, height: 78)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Brand.stroke))
                            .overlay(alignment: .topTrailing) {
                                Button { files.removeAll { $0 == file } } label: {
                                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Color.black.opacity(0.7)).font(.system(size: 16))
                                }
                                .buttonStyle(.plain)
                                .padding(4)
                                .help("Tirar esta capa")
                                .accessibilityLabel("Tirar \(URL(fileURLWithPath: file).lastPathComponent)")
                            }
                            .help(URL(fileURLWithPath: file).lastPathComponent)
                    }
                }
                .padding(targeted ? 8 : 0)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Brand.red, lineWidth: targeted ? 2 : 0))
                Button(action: choose) { Label("Mais capas", systemImage: "plus") }
                    .disabled(files.count >= VideoOptions.maxCovers)
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in take(urls) } isTargeted: { targeted = $0 }
    }

    private func choose() { _ = take(Pickers.images(title: "Escolher capas")) }

    private func take(_ urls: [URL]) -> Bool {
        var list = files
        for url in urls where Paths.imageExtensions.contains(url.pathExtension.lowercased()) && !list.contains(url.path) { list.append(url.path) }
        guard list.count > files.count else { return false }
        files = Array(list.prefix(VideoOptions.maxCovers))
        return true
    }
}
