import Foundation
import CryptoKit

/// 1.0.0-beta.33: conferência depois do lote. Compara o arquivo original com o novo (SHA-256 e MD5) e lê de volta os metadados com o ffprobe.
/// Os textos e a planilha são os mesmos de VideoReport.cs (Windows).
struct VideoReportRow: Identifiable, Equatable, Sendable {
    let id = UUID()
    var source = ""
    var output = ""
    var before = VideoHashes()
    var after = VideoHashes()
    /// A limpeza estava ligada?
    var cleaned = true
    /// Metadados que sobraram no arquivo novo.
    var leftovers: [String] = []
    /// Por que a conferência não terminou, ou nil.
    var problem: String?
    /// 1.0.0-beta.35: o que esta versão usou, na ordem de `VideoReport.columns`.
    var applied: [String] = []

    /// "Capa: a.png · Abertura: 3,5 s · …", para a janela do relatório.
    var choices: String { zip(VideoReport.columns, applied).filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }.joined(separator: " · ") }

    var newHash: Bool { problem == nil && before.sha256 != after.sha256 && before.md5 != after.md5 }
    var fine: Bool { newHash && (!cleaned || leftovers.isEmpty) }

    var metadata: String {
        if let problem { return "Não conferido: " + problem }
        if !cleaned { return "Mantidos (limpeza desligada)" }
        return leftovers.isEmpty ? "Limpos" : "Sobrou: " + leftovers.joined(separator: ", ")
    }
}

struct VideoHashes: Equatable, Sendable {
    var sha256 = ""
    var md5 = ""
}

enum VideoReport {
    static let fileName = "relatorio.csv"

    /// Colunas com o que cada versão usou, depois das de hash e metadados.
    static let columns = ["Seed", "Capa", "Abertura", "Velocidade", "Título", "Chamada", "CTA", "Trilha", "Final", "Ajustes"]

    /// O que a versão `v` do vídeo na posição `index` usou, na ordem de `columns`.
    static func applied(_ o: VideoOptions, _ v: VideoVersion, index: Int) -> [String] {
        func file(_ path: String?) -> String { path?.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? "" }
        func line(_ slot: VideoTextSlot) -> String {
            (o.text(v, slot) ?? "").replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
        }
        let r = o.resolved(v)
        if o.mode == .clean { return columns.indices.map { $0 == columns.count - 1 ? VideoPlan.adjustments(r) : "" } }
        return [
            o.drawing ? "\(VideoDraw.clean(o.seed)) (vídeo \(index + 1))" : "", file(o.cover(v, index: index)), "\(VideoPlan.plain(r.trimStart)) s", "\(VideoPlan.plain(r.speed))×",
            line(.title), line(.call), line(.cta), file(o.music(v)), o.usesEnd ? file(o.endFile) : "", VideoPlan.adjustments(r),
        ]
    }

    /// Lê o arquivo em pedaços: vídeo grande não vai inteiro para a memória.
    static func hashes(_ path: String) throws -> VideoHashes {
        guard let file = FileHandle(forReadingAtPath: path) else { throw VideoFailure("O arquivo não está mais no lugar.") }
        defer { try? file.close() }
        var sha = SHA256(), md5 = Insecure.MD5()
        while try autoreleasepool(invoking: { () -> Bool in
            guard let part = try file.read(upToCount: 1 << 20), !part.isEmpty else { return false }
            sha.update(data: part)
            md5.update(data: part)
            return true
        }) {}
        func hex<D: Sequence>(_ d: D) -> String where D.Element == UInt8 { d.map { String(format: "%02x", $0) }.joined() }
        return VideoHashes(sha256: hex(sha.finalize()), md5: hex(md5.finalize()))
    }

    /// O que ainda identifica a origem do arquivo, na resposta do `ffprobe -show_format -show_streams -show_chapters`.
    /// Os campos que todo MP4 tem, com valores neutros, não contam.
    static func leftovers(_ json: Data) -> [String] {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return ["não consegui ler o arquivo"] }
        var found = Set<String>()
        func look(_ any: Any?) {
            for (key, value) in any as? [String: Any] ?? [:] where !neutral(key.lowercased(), "\(value)") { found.insert(key.lowercased()) }
        }
        look((root["format"] as? [String: Any])?["tags"])
        for s in root["streams"] as? [[String: Any]] ?? [] {
            look(s["tags"])
            if !["video", "audio"].contains(s["codec_type"] as? String ?? "") { found.insert("faixa de dados") }
        }
        if !(root["chapters"] as? [Any] ?? []).isEmpty { found.insert("capítulos") }
        return found.sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
    }

    private static func neutral(_ key: String, _ value: String) -> Bool {
        switch key {
        case "major_brand", "minor_version", "compatible_brands", "duration": return true
        case "language": return value == "und"
        case "handler_name": return value == "VideoHandler" || value == "SoundHandler"
        case "vendor_id": return value == "[0][0][0][0]"
        case "encoder": return ["H.264", "Lavf", "Lavc"].contains(value)
        default: return false
        }
    }

    static func check(_ path: String) async throws -> [String] {
        leftovers(try await VideoTools.run("ffprobe", ["-v", "error", "-of", "json", "-show_format", "-show_streams", "-show_chapters", path]))
    }

    /// Planilha do lote (ponto e vírgula, como o Excel em português espera).
    static func csv(_ rows: [VideoReportRow]) -> String {
        func cell(_ s: String) -> String {
            // aspas, ponto e vírgula e quebra de linha precisam de aspas em volta; texto que começa como fórmula ganha um apóstrofo para o Excel não calcular
            let s = "=+-@".contains(s.first ?? " ") ? "'" + s : s
            return s.contains { "\";\n\r".contains($0) } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var lines = ["Original;Arquivo novo;SHA-256 original;SHA-256 novo;MD5 original;MD5 novo;Hash novo;Metadados;" + columns.joined(separator: ";")]
        for r in rows {
            let used = columns.indices.map { $0 < r.applied.count ? r.applied[$0] : "" }
            let base = [r.source, r.output, r.before.sha256, r.after.sha256, r.before.md5, r.after.md5, r.newHash ? "sim" : "não", r.metadata]
            lines.append((base + used).map(cell).joined(separator: ";"))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    /// "12 arquivos conferidos: hash novo e metadados limpos em todos."
    static func summary(_ rows: [VideoReportRow]) -> String {
        if rows.isEmpty { return "" }
        let count = rows.count == 1 ? "1 arquivo conferido" : "\(rows.count) arquivos conferidos"
        let bad = rows.filter { !$0.fine }.count
        if bad > 0 { return "\(count): \(bad) com algo a rever." }
        return count + (rows.allSatisfy(\.cleaned) ? ": hash novo e metadados limpos em todos." : ": hash novo em todos, metadados mantidos.")
    }
}
