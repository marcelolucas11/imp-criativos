import Foundation
import ServiceManagement
import UserNotifications
import AppKit
import UniformTypeIdentifiers

/// "Abrir ao ligar o Mac" — aparece em Ajustes do Sistema → Geral → Itens de Início.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
        } else {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// Notificações — aparecem em Ajustes do Sistema → Notificações com nome e ícone do app.
enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    static var updateRepo: String {
        Bundle.main.object(forInfoDictionaryKey: "IMPUpdateRepo") as? String ?? "marcelolucas11/imp-criativos"
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

/// Seletores de pasta/arquivo do macOS.
enum Pickers {
    @MainActor
    static func folder(title: String, start: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = "Escolher"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if let start { panel.directoryURL = URL(fileURLWithPath: start) }
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func openFile(title: String, extensions: [String]) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// 1.0.0-beta.21: várias imagens (ou pastas) de uma vez — Otimizador em Lote.
    @MainActor
    static func images(title: String) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = "Adicionar"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = ["jpg", "jpeg", "png", "webp", "heic", "heif"].compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.urls : []
    }

    /// 1.0.0-beta.32: vídeos (ou pastas) de uma vez, para o Editor de vídeo.
    @MainActor
    static func videos(title: String) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = "Adicionar"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = types(Paths.videoExtensions)
        return panel.runModal() == .OK ? panel.urls : []
    }

    /// Um arquivo de qualquer um dos tipos (capa, final, logo e trilha do Editor de vídeo).
    @MainActor
    static func file(title: String, extensions: Set<String>) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = "Escolher"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = types(extensions)
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func types(_ extensions: Set<String>) -> [UTType] {
        extensions.sorted().compactMap { UTType(filenameExtension: $0) }
    }

    @MainActor
    static func saveFile(title: String, name: String) -> URL? {
        let panel = NSSavePanel()
        panel.title = title
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}
