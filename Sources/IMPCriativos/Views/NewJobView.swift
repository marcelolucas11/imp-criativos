import SwiftUI

/// O que a pessoa já preencheu em Novo lote ou Limpar logo. Fica no `AppModel`, então trocar de aba não apaga nada (beta.31).
@MainActor
final class NewJobDraft: ObservableObject {
    enum BatchMode: String, CaseIterable, Identifiable {
        case normal = "Normal"
        case axisTest = "Teste de eixos"
        var id: String { rawValue }
    }

    @Published var name = ""
    @Published var clientID: UUID?
    @Published var files: [URL] = []
    @Published var variations = 4
    /// 1.0.0-beta.19: Normal ou Teste de eixos.
    @Published var mode: BatchMode = .normal
    /// 1.0.0-beta.20: desliga a limpeza no lote normal (as imagens já vêm limpas).
    @Published var skipClean = false
    /// 1.0.0-beta.20: tamanho no módulo "Limpar logo" (nil = manter o tamanho original).
    @Published var cleanSize: MetaFormat?
    // 1.0.0-beta.11: plataforma + modelo de cada etapa (nil = o que está em Configurações → IA e chaves)
    @Published var cleanAI: ModelChoice?
    @Published var variationAI: ModelChoice?
    @Published var analysisAI: ModelChoice?
    @Published var metaFormat: MetaFormat?
    @Published var format: OutputFormat = .jpg
    @Published var verifyText = true

    // Instruções do lote (1.0.0-beta.6)
    @Published var instructionsText = ""
    @Published var interpretedRaw: String?
    @Published var interpretNote: String?
    @Published var removeText = ""
    @Published var textChangesText = ""
    @Published var directionText = ""

    func clearInstructions() {
        instructionsText = ""
        interpretedRaw = nil
        interpretNote = nil
        removeText = ""
        textChangesText = ""
        directionText = ""
    }
}

/// Novo lote (limpeza + variações) e, desde a 1.0.0-beta.20, o módulo "Limpar logo" (`cleanOnly`):
/// a mesma tela sem as variações. Desde a beta.31, o Limpar logo não usa os Prompts de variação.
struct NewJobView: View {
    /// Módulo "Limpar logo": só limpa o logo e o nome da empresa, sem variações.
    let cleanOnly: Bool
    @ObservedObject private var draft: NewJobDraft

    init(cleanOnly: Bool = false) {
        self.cleanOnly = cleanOnly
        _draft = ObservedObject(wrappedValue: cleanOnly ? AppModel.shared.cleanDraft : AppModel.shared.newJobDraft)
    }

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var clients: ClientStore
    @EnvironmentObject var customAxes: CustomAxisStore
    @EnvironmentObject var jobs: JobStore
    @EnvironmentObject var runner: JobRunner

    @State private var confirmBig = false
    @State private var showPrompts = false
    @State private var interpreting = false
    @State private var error: String?
    @ObservedObject private var speed = SpeedMonitor.shared

    /// Acima disso, o app pede confirmação antes de iniciar.
    static let bigBatch = 60

    /// Conjunto de prompts em uso (no Limpar logo, o interno do módulo).
    private var client: ClientProfile? { cleanOnly ? .cleanLogo : clients.client(draft.clientID) }

    private var files: [URL] { draft.files }
    private var cleanAI: ModelChoice { draft.cleanAI ?? settings.stage(.clean).primary }
    private var variationAI: ModelChoice { draft.variationAI ?? settings.stage(.variation).primary }
    private var analysisAI: ModelChoice { draft.analysisAI ?? settings.stage(.analysis).primary }
    private var metaFormat: MetaFormat { draft.metaFormat ?? settings.defaultFormat }
    private var cleanProvider: ProviderKind { cleanAI.provider }
    private var variationProvider: ProviderKind { variationAI.provider }
    private var analysisProvider: ProviderKind { analysisAI.provider }

    /// O lote passa pela limpeza? (Sempre no módulo "Limpar logo"; no lote normal, a menos que seja desligada.)
    private var cleaning: Bool { cleanOnly || !draft.skipClean }

    /// 1.0.0-beta.36: com a limpeza desligada, a IA das checagens só é usada para conferir o texto das variações.
    private var usesAnalysis: Bool { cleaning || draft.verifyText }

    /// IAs que este lote vai usar (a chave delas é obrigatória).
    private var usedProviders: [ProviderKind] {
        if cleanOnly { return [cleanProvider, analysisProvider] }
        return (cleaning ? [cleanProvider] : []) + [variationProvider] + (usesAnalysis ? [analysisProvider] : [])
    }

    private var missingKey: ProviderKind? {
        usedProviders.first { !APIKeyStore.hasKey($0) }
    }

    private var sizeMode: OutputSizeMode {
        cleanOnly ? (draft.cleanSize?.sizeMode ?? .original) : metaFormat.sizeMode
    }

    private var hasInstructions: Bool { !draft.instructionsText.trimmed.isEmpty }

    /// Há texto nas instruções que ainda não foi interpretado (ou mudou depois).
    private var needsInterpretation: Bool { hasInstructions && draft.interpretedRaw != draft.instructionsText }

    private var savedInstructions: [String] { cleanOnly ? settings.savedCleanInstructions : (client?.savedInstructions ?? []) }

    /// Instruções como serão usadas no lote, já com as edições do usuário.
    private var currentInstructions: BatchInstructions? {
        guard hasInstructions, !needsInterpretation else { return nil }
        let remove = draft.removeText.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
        let ins = BatchInstructions(raw: draft.instructionsText.trimmed, removeItems: remove,
                                    textChanges: draft.textChangesText.trimmed, direction: cleanOnly ? "" : draft.directionText.trimmed)
        return ins.isEmpty ? nil : ins
    }

    /// Eixos que o lote vai usar (a lista do conjunto; vazia = os 50 do catálogo).
    private var axesCount: Int {
        guard let c = client else { return 0 }
        return c.axes.isEmpty ? ClientProfile.defaultAxes.count : c.axes.count
    }

    /// Variações por criativo: no teste de eixos, uma por eixo do conjunto.
    private var effectiveVariations: Int { cleanOnly ? 0 : (draft.mode == .axisTest ? axesCount : draft.variations) }

    private var totalVariations: Int { files.count * effectiveVariations }

    private var estimate: CostEstimator.Estimate {
        CostEstimator.estimate(items: files.count, variations: effectiveVariations, clean: cleanProvider,
                               variation: variationProvider, verifyText: draft.verifyText && !cleanOnly, settings: settings,
                               cleaning: cleaning)
    }

    private var timeLabel: String {
        CostEstimator.minutesLabel(CostEstimator.minutes(items: files.count, variations: effectiveVariations, settings: settings,
                                                         secondsPerImage: speed.snapshots[cleanOnly ? cleanProvider : variationProvider]?.latency,
                                                         cleaning: cleaning))
    }

    // MARK: Tela

    var body: some View {
        ScrollView {
            PageColumn {
                if cleanOnly {
                    PageHeader(title: "Limpar logo", subtitle: "Tira o logo e os dados da empresa dos criativos. Não cria variações.")
                } else {
                    PageHeader(title: "Novo lote", subtitle: "Coloque os criativos, escolha os prompts e o app cria as variações.")
                }
                StepCard(step: 1, title: "Criativos") {
                    ImageDropArea(files: $draft.files) { if draft.name.trimmed.isEmpty { draft.name = $0 } }
                }
                if cleanOnly { removalStep } else { variationStep }
                if !cleanOnly {
                    StepCard(step: 3, title: "Instruções (opcional)",
                             help: "Algo que vale só para este lote. Soma com o que já está nos prompts.") { instructionsEditor }
                }
                outputStep
                advanced
                if let error { ErrorLabel(text: error) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .onAppear(perform: loadDefaults)
        .sheet(isPresented: $showPrompts) {
            PromptsSheet(selected: $draft.clientID)
                .environmentObject(clients)
                .environmentObject(customAxes)
        }
        .confirmationDialog("Lote grande: \(totalVariations) variações", isPresented: $confirmBig) {
            Button("Iniciar (\(estimate.usd.usd), \(timeLabel))") { startJob() }
        } message: {
            Text("\(files.count) criativo(s) × \(effectiveVariations) variações. Custo estimado \(estimate.usd.usd) e tempo \(timeLabel). Dá para pausar a qualquer momento sem perder o que já foi feito.")
        }
        .onChange(of: draft.clientID) { _, _ in
            if let c = client { draft.variations = max(1, c.defaultVariations) }
        }
    }

    /// Passo 2 do Limpar logo: o que sempre sai e o que mais tirar.
    private var removalStep: some View {
        StepCard(step: 2, title: "O que remover", help: "Isto sai sempre. Depois, a IA confere a imagem e refaz a limpeza uma vez se ainda sobrar marca.") {
            VStack(alignment: .leading, spacing: 16) {
                FlowLayout {
                    ForEach(ClientProfile.cleanLogo.removeItems, id: \.self) { Chip(text: $0, symbol: "checkmark") }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Algo mais para remover? (opcional)").font(.callout.weight(.medium))
                    instructionsEditor
                }
            }
        }
    }

    /// Passo 2 do Novo lote: prompts, quantidade e limpeza.
    private var variationStep: some View {
        StepCard(step: 2, title: "Variações") {
            VStack(alignment: .leading, spacing: 14) {
                FieldRow(title: "Prompts de variação",
                         help: client.map { "Remove \($0.removeItems.count) itens · \($0.axes.count) ideias de variação (eixos)" }
                             ?? "Escolha um conjunto para continuar.") {
                    HStack(spacing: 8) {
                        Picker("Prompts de variação", selection: $draft.clientID) {
                            Text("Selecione…").tag(UUID?.none)
                            ForEach(clients.clients) { c in Text(c.name).tag(UUID?.some(c.id)) }
                        }
                        .labelsHidden()
                        .frame(width: 220)
                        Button { showPrompts = true } label: { Label("Editar prompts", systemImage: "square.and.pencil") }
                    }
                }
                if client?.hasPlaceholderTerms == true {
                    WarningLabel(text: "Este conjunto ainda tem os nomes de exemplo (\"Minha Bet\", @minhabet). Clique em Editar prompts e troque pelos nomes reais.")
                }
                Divider()
                FieldRow(title: "Modo", help: draft.mode == .normal
                         ? "Cada criativo ganha a quantidade de variações que você escolher."
                         : "Cada criativo passa por todos os \(axesCount) eixos do conjunto, na ordem da lista.") {
                    Picker("Modo", selection: $draft.mode) {
                        ForEach(NewJobDraft.BatchMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                if draft.mode == .normal {
                    FieldRow(title: "Variações por criativo") {
                        HStack(spacing: 10) {
                            Text("\(draft.variations)").font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                            Stepper("Variações por criativo", value: $draft.variations, in: 1...10).labelsHidden()
                        }
                    }
                } else {
                    Text(files.count <= 1
                         ? "1 imagem → \(axesCount) variações. Na revisão e no arquivo final, cada uma leva o número e o nome do eixo, para comparar."
                         : "\(files.count) imagens → \(totalVariations) variações. Para comparar os eixos, o ideal é usar 1 imagem.")
                        .font(.caption).foregroundStyle(files.count > 1 ? Brand.warning : .secondary)
                }
                Divider()
                FieldRow(title: "Limpar logo e nome antes das variações",
                         help: draft.skipClean
                             ? "Desligado: as imagens já vêm limpas e vão direto para as variações. Nenhuma IA é usada antes delas, então nada é gasto com limpeza. Se ainda houver marca escrita, o app só avisa na revisão."
                             : "Ligado: tira o logo e os dados da empresa antes de criar as variações.") {
                    Toggle("Limpar logo e nome antes das variações", isOn: Binding(get: { !draft.skipClean }, set: { draft.skipClean = !$0 }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
        }
    }

    private var outputStep: some View {
        StepCard(step: cleanOnly ? 3 : 4, title: "Saída") {
            VStack(alignment: .leading, spacing: 14) {
                FieldRow(title: "Tamanho") {
                    Group {
                        if cleanOnly {
                            Picker("Tamanho", selection: $draft.cleanSize) {
                                Text("Manter o tamanho original").tag(MetaFormat?.none)
                                ForEach(MetaFormat.allCases) { Text($0.label).tag(MetaFormat?.some($0)) }
                            }
                        } else {
                            Picker("Tamanho", selection: Binding(get: { metaFormat }, set: { draft.metaFormat = $0 })) {
                                ForEach(MetaFormat.allCases) { Text($0.label).tag($0) }
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(width: 300)
                }
                FieldRow(title: "Formato") {
                    Picker("Formato", selection: $draft.format) {
                        ForEach(OutputFormat.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                FieldRow(title: "Nome do lote", help: "Opcional. Em branco, o app usa a data.") {
                    TextField("Nome do lote", text: $draft.name, prompt: Text(cleanOnly ? "Ex.: Limpeza novembro" : "Ex.: Campanha novembro"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 300)
                }
            }
        }
    }

    private var advanced: some View {
        AdvancedCard(title: "Opções avançadas",
                     summary: cleanOnly ? "Limpeza: \(cleanAI.model) · Checagem: \(analysisAI.model)"
                                        : "Variações: \(variationAI.model) · Limpeza: \(cleaning ? cleanAI.model : "desligada") · Checagem: \(usesAnalysis ? analysisAI.model : "desligada")") {
            VStack(alignment: .leading, spacing: 14) {
                if cleaning {
                    FieldRow(title: "IA da limpeza") {
                        ModelMenu(role: .image, selection: cleanAI) { if let c = $0 { draft.cleanAI = c } }
                    }
                }
                if !cleanOnly {
                    FieldRow(title: "IA das variações") {
                        ModelMenu(role: .image, selection: variationAI) { if let c = $0 { draft.variationAI = c } }
                    }
                }
                if usesAnalysis {
                    FieldRow(title: "IA das checagens") {
                        ModelMenu(role: .text, selection: analysisAI) { if let c = $0 { draft.analysisAI = c } }
                    }
                }
                if !cleanOnly {
                    FieldRow(title: "Conferir o texto de cada variação", help: "Avisa na revisão quando o texto sai diferente do original.") {
                        Toggle("Conferir o texto de cada variação", isOn: $draft.verifyText).toggleStyle(.switch).labelsHidden()
                    }
                }
            }
        }
    }

    private var actionBar: some View {
        ActionBar {
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(estimate.usd.usd).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(files.isEmpty ? "custo estimado" : "custo estimado · \(timeLabel)").font(.callout).foregroundStyle(.secondary)
                    }
                    Text("\(estimate.imageCalls) imagens geradas · \(estimate.analysisCalls) checagens" + (cleaning && settings.planningEnabled ? " · \(estimate.planningCalls) planejamentos" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .help("Estimativa com a tabela de preços de Configurações → IA e chaves. O custo real é cobrado pelo Google ou pela OpenAI na sua conta.")
                Spacer()
                if let k = missingKey {
                    Button { model.openSettings(.ai) } label: { Label("Configurar chave do \(k.label)", systemImage: "key") }
                        .controlSize(.large)
                } else if let blocked {
                    Text(blocked).font(.callout).foregroundStyle(.secondary)
                }
                Button {
                    if needsInterpretation { interpret() }
                    else if totalVariations > Self.bigBatch { confirmBig = true }
                    else { startJob() }
                } label: {
                    Label(needsInterpretation ? "Interpretar instruções" : (cleanOnly ? "Iniciar limpeza" : "Iniciar lote"),
                          systemImage: needsInterpretation ? "text.magnifyingglass" : "play.fill")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(client == nil || files.isEmpty || missingKey != nil || interpreting)
            }
        }
    }

    /// O que falta para poder iniciar.
    private var blocked: String? {
        if files.isEmpty { return "Coloque os criativos para começar" }
        if client == nil { return "Escolha os prompts de variação" }
        return nil
    }

    private func loadDefaults() {
        guard !cleanOnly else { return }
        if clients.client(draft.clientID) == nil {
            draft.clientID = clients.clients.first?.id
            if let c = client { draft.variations = max(1, c.defaultVariations) }
        }
    }

    private func startJob() {
        guard let client, let first = files.first else { return }
        error = nil
        let axisTest = !cleanOnly && draft.mode == .axisTest
        let autoName = cleanOnly ? "Limpeza" : (axisTest ? "\(client.name) teste de eixos" : client.name)
        let jobName = draft.name.trimmed.isEmpty ? "\(autoName) \(Date().short)" : draft.name.trimmed
        let folder = first.deletingLastPathComponent()
        do {
            let job = try jobs.createJob(name: jobName, client: client, inputFolder: folder, files: files,
                                         variations: draft.variations, cleanProvider: cleanProvider,
                                         variationProvider: variationProvider, analysisProvider: analysisProvider,
                                         sizeMode: sizeMode, format: draft.format, verifyText: draft.verifyText && !cleanOnly,
                                         instructions: currentInstructions, axisTest: axisTest,
                                         cleanOnly: cleanOnly, skipCleaning: !cleanOnly && draft.skipClean)
            var info: [String] = []
            if cleanOnly {
                info.append("Só limpeza (módulo Limpar logo)")
            } else {
                info.append("Prompts: \(client.name)")
                info.append(axisTest ? "teste de eixos: \(job.variationsPerItem) eixos por criativo" : "\(draft.variations) variações")
                info.append("checagem de texto: \(draft.verifyText ? "sim" : "não")")
            }
            info.append(cleaning ? "limpeza ligada" : "limpeza desligada (nenhuma IA antes das variações)")
            info.append("\(sizeMode.label) \(draft.format.label)")
            var details = info.joined(separator: " · ")
            if let ins = job.instructions { details += "\nInstruções: \(ins.raw)\n\(ins.summary)" }
            AppLog.info(.lote, "Lote criado: \(files.count) criativos.", details: details, jobID: job.id, jobName: job.name)
            // a escolha do lote vira a principal de cada etapa (a reserva continua a de Configurações)
            if cleaning, let c = draft.cleanAI { settings.adoptForBatch(c, for: .clean) }
            if !cleanOnly {
                if let c = draft.variationAI { settings.adoptForBatch(c, for: .variation) }
                if let f = draft.metaFormat { settings.defaultFormat = f }
            }
            if usesAnalysis, let c = draft.analysisAI { settings.adoptForBatch(c, for: .analysis) }
            runner.start(job.id)
            // limpa o formulário para o próximo lote
            draft.files = []
            draft.name = ""
            draft.cleanAI = nil
            draft.variationAI = nil
            draft.analysisAI = nil
            draft.metaFormat = nil
            draft.clearInstructions()
            model.selection = .job(job.id)
        } catch {
            self.error = "Não foi possível criar o lote: \(error.localizedDescription)"
            AppLog.error(.lote, "Não foi possível criar o lote: \(error.localizedDescription)", details: folder.path)
        }
    }

    // MARK: Instruções do lote

    private var instructionsEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.instructionsText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 72, maxHeight: 140)
                if draft.instructionsText.isEmpty {
                    Text(cleanOnly ? "Ex.: tirar também o nome Aviator e o selo do canto"
                                   : "Ex.: tirar todo nome Aviator, adicionar o nome Y no topo, criar ângulos bem diferentes")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .background(Brand.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Brand.stroke))

            HStack(spacing: 8) {
                Button { interpret() } label: { Label("Interpretar", systemImage: "text.magnifyingglass") }
                    .disabled(!hasInstructions || interpreting)
                    .help("A IA lê o texto e separa o que é para remover, alterar ou variar")
                if interpreting {
                    ProgressView().controlSize(.small)
                    Text("Lendo as instruções…").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !savedInstructions.isEmpty {
                    Menu("Instruções salvas") {
                        ForEach(savedInstructions, id: \.self) { t in
                            Button(Self.menuTitle(t)) { draft.instructionsText = t }
                        }
                        Divider()
                        Menu("Apagar") {
                            ForEach(savedInstructions, id: \.self) { t in
                                Button(Self.menuTitle(t), role: .destructive) { deleteSaved(t) }
                            }
                        }
                    }
                    .fixedSize()
                }
                Button("Salvar para usar depois") { saveInstructions() }
                    .disabled(client == nil || !hasInstructions || savedInstructions.contains(draft.instructionsText.trimmed))
                    .help("Guarda este texto para usar em outros lotes")
            }

            if hasInstructions && !needsInterpretation {
                Divider().padding(.vertical, 2)
                Text("Confira como o app entendeu. Você pode editar antes de iniciar.")
                    .font(.caption).foregroundStyle(.secondary)
                instructionField("Remover também (limpeza e checagens)", text: $draft.removeText,
                                 prompt: "Um item por linha. Ex.: Nome Aviator (em qualquer lugar)", lines: 1...5)
                instructionField("Alterar o texto dos criativos", text: $draft.textChangesText,
                                 prompt: "Ex.: incluir o nome \"Nome Novo\" no topo", lines: 1...3)
                if !cleanOnly {
                    instructionField("Direção das variações", text: $draft.directionText,
                                     prompt: "Ex.: ângulos bem diferentes e variados", lines: 1...3)
                }
                if let note = draft.interpretNote { WarningLabel(text: note) }
            } else if needsInterpretation && draft.interpretedRaw != nil {
                WarningLabel(text: "O texto mudou. Clique em Interpretar de novo.")
            }
        }
    }

    private func instructionField(_ title: String, text: Binding<String>, prompt: String, lines: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold))
            TextField(text: text, prompt: Text(prompt), axis: .vertical) { EmptyView() }
                .labelsHidden()
                .lineLimit(lines)
                .textFieldStyle(.roundedBorder)
        }
    }

    private static func menuTitle(_ t: String) -> String {
        let one = t.replacingOccurrences(of: "\n", with: " ")
        return one.count > 70 ? String(one.prefix(70)) + "…" : one
    }

    private func apply(_ ins: BatchInstructions) {
        draft.removeText = ins.removeItems.joined(separator: "\n")
        draft.textChangesText = ins.textChanges
        draft.directionText = ins.direction
    }

    private func interpret() {
        let raw = draft.instructionsText
        guard !raw.trimmed.isEmpty, !interpreting else { return }
        interpreting = true
        draft.interpretNote = nil
        Task { @MainActor in
            defer { interpreting = false }
            do {
                let (ins, used) = try await InstructionInterpreter.interpret(raw.trimmed, preferred: analysisProvider, settings: settings)
                guard draft.instructionsText == raw else { return } // mudou enquanto interpretava
                apply(ins)
                if ins.isEmpty { draft.interpretNote = "Nada aproveitável nessas instruções. Preencha os campos à mão se quiser." }
                draft.interpretedRaw = raw
                AppLog.info(.lote, "Instruções do lote interpretadas com \(used.label).", details: "\(raw.trimmed)\n\n\(ins.summary)")
            } catch {
                guard draft.instructionsText == raw else { return }
                if cleanOnly {
                    apply(BatchInstructions(raw: raw.trimmed, removeItems: [raw.trimmed]))
                } else {
                    apply(BatchInstructions(raw: raw.trimmed, direction: raw.trimmed))
                }
                draft.interpretNote = "Não consegui interpretar (\(error.localizedDescription)). Coloquei tudo em \(cleanOnly ? "Remover também" : "Direção das variações"); ajuste os campos se precisar."
                draft.interpretedRaw = raw
                AppLog.warning(.lote, "Não foi possível interpretar as instruções do lote.",
                               details: [raw.trimmed, error.localizedDescription, error.aiDetails].compactMap { $0 }.joined(separator: "\n\n"))
            }
        }
    }

    private func saveInstructions() {
        let t = draft.instructionsText.trimmed
        let list = Array(([t] + savedInstructions.filter { $0 != t }).prefix(20))
        store(list)
        AppLog.info(.clientes, cleanOnly ? "Instrução salva em Limpar logo." : "Instrução de lote salva no conjunto \(client?.name ?? "").", details: t)
    }

    private func deleteSaved(_ t: String) { store(savedInstructions.filter { $0 != t }) }

    private func store(_ list: [String]) {
        if cleanOnly {
            settings.savedCleanInstructions = list
        } else if var c = client {
            c.savedInstructions = list
            clients.save(c)
        }
    }
}
