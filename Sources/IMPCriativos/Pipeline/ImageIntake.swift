import Foundation

/// 1.0.0-beta.31: junta à lista do lote as imagens arrastadas ou anexadas (Novo lote e Limpar logo).
/// Aceita arquivos e pastas (entra tudo o que for imagem dentro da pasta) e não repete o que já está na lista.
enum ImageIntake {
    struct Result: Equatable {
        var files: [URL]
        /// Nome da pasta, quando entrou só uma pasta (vira o nome sugerido do lote).
        var folderName: String?
        /// Aviso para a tela (repetidas, formato não aceito, pasta sem imagem).
        var notice: String?
    }

    static func add(_ urls: [URL], to current: [URL]) -> Result {
        var candidates: [URL] = []
        var unsupported = 0, emptyFolders = 0
        var folders: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let inside = Paths.listImages(in: url)
                if inside.isEmpty { emptyFolders += 1 }
                candidates += inside
                folders.append(url)
            } else if Paths.imageExtensions.contains(url.pathExtension.lowercased()) {
                candidates.append(url)
            } else {
                unsupported += 1
            }
        }
        var files = current
        var known = Set(current.map { $0.standardizedFileURL.path })
        var repeated = 0
        for url in candidates {
            if known.insert(url.standardizedFileURL.path).inserted { files.append(url) } else { repeated += 1 }
        }
        var parts: [String] = []
        if repeated > 0 { parts.append("\(repeated) já estavam na lista.") }
        if unsupported > 0 { parts.append("\(unsupported) arquivo(s) ignorado(s): o app aceita JPG, PNG, WebP e HEIC.") }
        if emptyFolders > 0 { parts.append("\(emptyFolders) pasta(s) sem imagens.") }
        let single = urls.count == 1 && folders.count == 1 && files.count > current.count ? folders[0].lastPathComponent : nil
        return Result(files: files, folderName: single, notice: parts.isEmpty ? nil : parts.joined(separator: " "))
    }
}
