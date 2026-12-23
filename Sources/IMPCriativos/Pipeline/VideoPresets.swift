import Foundation

/// 1.0.0-beta.33: opções do Editor de vídeo guardadas com um nome (por exemplo, um preset por cliente).
struct VideoPreset: Codable, Equatable, Identifiable {
    var name: String
    var options: VideoOptions
    var id: String { name }
}

/// As regras da lista de presets, iguais às de VideoPresets.cs (Windows).
enum VideoPresets {
    static let max = 30
    static let maxName = 40

    static func clean(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxName))
    }

    static func same(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }

    /// Por que não dá para salvar com este nome, ou nil.
    static func problem(_ list: [VideoPreset], _ name: String) -> String? {
        let name = clean(name)
        if name.isEmpty { return "Escreva um nome para o preset." }
        if list.count >= max, !list.contains(where: { same($0.name, name) }) { return "O limite é de \(max) presets. Apague um para salvar outro." }
        return nil
    }

    /// Salva ou, se o nome já existe, atualiza no mesmo lugar.
    static func save(_ list: [VideoPreset], _ name: String, _ options: VideoOptions) -> [VideoPreset] {
        guard problem(list, name) == nil else { return list }
        var list = list
        let made = VideoPreset(name: clean(name), options: options)
        if let i = list.firstIndex(where: { same($0.name, made.name) }) { list[i] = made } else { list.append(made) }
        return list
    }

    static func remove(_ list: [VideoPreset], _ name: String) -> [VideoPreset] { list.filter { !same($0.name, name) } }

    /// Tira das opções os arquivos que não existem mais e devolve o nome deles.
    static func forgetMissing(_ o: inout VideoOptions, exists: (String) -> Bool) -> [String] {
        var gone: [String] = []
        func there(_ path: String) -> Bool {
            if exists(path) { return true }
            gone.append(path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? path)
            return false
        }
        o.coverFiles = o.coverFiles.filter(there)
        if let f = o.endFile, !there(f) { o.endFile = nil }
        if let f = o.logoFile, !there(f) { o.logoFile = nil }
        o.musicFiles = o.musicFiles.filter(there)
        return gone
    }
}
