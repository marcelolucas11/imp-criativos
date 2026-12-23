import Foundation
import Combine

enum SidebarItem: Hashable {
    case home
    case newJob
    /// 1.0.0-beta.20: módulo "Limpar logo" (só limpeza, sem variações).
    case cleanOnly
    /// 1.0.0-beta.21: Camuflador (Stories 9:16; até a beta.30, "Otimizador em Lote"), 100% local, sem IA.
    case storyOptimizer
    /// 1.0.0-beta.32: Editor de vídeo, 100% local, sem IA.
    case videoEditor
    case job(UUID)
    case logs
    case settings
}

/// 1.0.0-beta.31: abas de Configurações.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, ai, performance, updates, help

    var id: String { rawValue }

    var label: String {
        switch self {
        case .general: return "Geral"
        case .ai: return "IA e chaves"
        case .performance: return "Desempenho"
        case .updates: return "Atualizações"
        case .help: return "Como usar"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .ai: return "key"
        case .performance: return "speedometer"
        case .updates: return "arrow.triangle.2.circlepath"
        case .help: return "book"
        }
    }
}

/// Ponto central do app: guarda as lojas de dados, o executor de lotes e o atualizador.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let settings = AppSettings()
    let clients = ClientStore()
    let customAxes = CustomAxisStore()
    let jobs = JobStore()
    let updater = Updater()
    let log = ActivityLog.shared
    lazy var runner = JobRunner(store: jobs, settings: settings)

    @Published var selection: SidebarItem? = .home
    /// Aba aberta em Configurações.
    @Published var settingsTab: SettingsTab = .general
    /// 1.0.0-beta.31: o que já foi preenchido em cada tela (não se perde ao trocar de aba).
    let newJobDraft = NewJobDraft()
    let cleanDraft = NewJobDraft()
    /// Lote a filtrar quando o Histórico é aberto a partir de um lote.
    @Published var logJobFilter: UUID?

    private var bag = Set<AnyCancellable>()

    private init() {
        customAxes.seedIfNeeded(from: clients.clients)
        // repassa mudanças das lojas para quem observa o modelo (barra de menus, Dock)
        jobs.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        settings.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
    }

    /// Abre Configurações já na aba certa.
    func openSettings(_ tab: SettingsTab) {
        settingsTab = tab
        selection = .settings
    }

    var missingKeys: Bool { !APIKeyStore.hasKey(.gemini) && !APIKeyStore.hasKey(.openai) }
}
