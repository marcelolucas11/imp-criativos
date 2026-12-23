import Foundation

/// 1.0.0-beta.32: chama o ffmpeg e o ffprobe que vão junto do app (compilados por scripts/build_ffmpeg.sh).
enum VideoTools {
    /// Pasta dos programas: a variável `IMP_FFMPEG_DIR` (testes), a do app ou a do projeto (`Vendor/ffmpeg`, em desenvolvimento).
    static func find(_ tool: String) -> URL? {
        var folders: [URL] = []
        if let dir = ProcessInfo.processInfo.environment["IMP_FFMPEG_DIR"], !dir.isEmpty { folders.append(URL(fileURLWithPath: dir, isDirectory: true)) }
        if let exe = Bundle.main.executableURL { folders.append(exe.deletingLastPathComponent()) }
        #if DEBUG
        folders.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Vendor/ffmpeg", isDirectory: true))
        #endif
        return folders.map { $0.appendingPathComponent(tool) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var available: Bool { find("ffmpeg") != nil && find("ffprobe") != nil }

    /// Um processo que pode ser cancelado de outra thread, antes ou depois de começar.
    private final class Running: @unchecked Sendable {
        let process = Process()
        private let lock = NSLock()
        private var stopped = false

        var isStopped: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stopped
        }

        func start() throws -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if stopped { return false }
            try process.run()
            return true
        }

        func stop() {
            lock.lock()
            defer { lock.unlock() }
            stopped = true
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private final class Box: @unchecked Sendable { var data = Data() }

    /// Roda um programa até o fim e devolve o que ele escreveu na saída. Cancelar a tarefa mata o processo.
    @discardableResult
    static func run(_ tool: String, _ args: [String], onSeconds: (@Sendable (Double) -> Void)? = nil) async throws -> Data {
        guard let exe = find(tool) else { throw VideoFailure("Não encontrei o \(tool) junto do app. Instale o IMP Criativos de novo.") }
        let running = Running()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    let p = running.process
                    p.executableURL = exe
                    p.arguments = args
                    p.qualityOfService = .utility
                    let out = Pipe(), err = Pipe()
                    p.standardOutput = out
                    p.standardError = err
                    p.standardInput = FileHandle.nullDevice
                    do {
                        guard try running.start() else {
                            cont.resume(throwing: CancellationError())
                            return
                        }
                    } catch {
                        cont.resume(throwing: VideoFailure("Não consegui abrir o \(tool): \(error.localizedDescription)"))
                        return
                    }
                    let errors = Box()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global(qos: .utility).async {
                        errors.data = err.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    var output = Data()
                    if let onSeconds {
                        // -progress pipe:1 escreve linhas "chave=valor"
                        var pending = Data()
                        while true {
                            let chunk = out.fileHandleForReading.availableData
                            if chunk.isEmpty { break }
                            pending.append(chunk)
                            while let nl = pending.firstIndex(of: 0x0A) {
                                let line = String(decoding: pending[pending.startIndex..<nl], as: UTF8.self)
                                pending.removeSubrange(pending.startIndex...nl)
                                if let s = seconds(line) { onSeconds(s) }
                            }
                        }
                    } else {
                        output = out.fileHandleForReading.readDataToEndOfFile()
                    }
                    p.waitUntilExit()
                    group.wait()
                    if running.isStopped {
                        cont.resume(throwing: CancellationError())
                    } else if p.terminationReason == .uncaughtSignal, p.terminationStatus == SIGKILL, errors.data.isEmpty {
                        // morto antes de escrever qualquer coisa: é o bloqueio do macOS a programas de apps sem notarização
                        cont.resume(throwing: VideoFailure("O macOS não deixou o \(tool) abrir. Vá em Ajustes do Sistema → Privacidade e Segurança, clique em Abrir Mesmo Assim e tente de novo."))
                    } else if p.terminationStatus != 0 {
                        cont.resume(throwing: VideoFailure(explain(String(decoding: errors.data, as: UTF8.self))))
                    } else {
                        cont.resume(returning: output)
                    }
                }
            }
        } onCancel: {
            running.stop()
        }
    }

    /// Segundos já gravados em uma linha do `-progress`.
    static func seconds(_ line: String) -> Double? {
        let key = "out_time_us="
        guard line.hasPrefix(key), let us = Double(line.dropFirst(key.count).trimmingCharacters(in: .whitespaces)) else { return nil }
        return max(0, us / 1_000_000)
    }

    /// Troca a mensagem do FFmpeg por uma que ajude a resolver.
    static func explain(_ error: String) -> String {
        func has(_ s: String) -> Bool { error.range(of: s, options: .caseInsensitive) != nil }
        if has("No space left") { return "Acabou o espaço no disco." }
        if has("Permission denied") || has("Operation not permitted") { return "Sem permissão para ler o vídeo ou gravar na pasta de saída." }
        if has("moov atom not found") || has("Invalid data found") { return "O arquivo parece incompleto ou corrompido." }
        if has("no decoder found") { return "O vídeo usa um codec que o editor ainda não abre. Converta para H.264." }
        if has("No such file") { return "O arquivo não está mais no lugar." }
        // as últimas linhas costumam só repetir que falhou; a causa vem antes delas
        let last = error.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty && !$0.hasPrefix("Error opening output") && !$0.hasPrefix("Conversion failed") } ?? "sem detalhes"
        return "Não consegui processar o vídeo: " + String(last.prefix(200))
    }

    static func probe(_ path: String) async throws -> VideoInfo {
        guard FileManager.default.fileExists(atPath: path) else { throw VideoFailure("O arquivo não está mais no lugar.") }
        let json = try await run("ffprobe", ["-v", "error", "-of", "json", "-show_format", "-show_streams", path])
        guard let info = VideoInfo.parse(json) else { throw VideoFailure("Não consegui ler este vídeo.") }
        return info
    }

    /// Grava num arquivo provisório e só troca para o nome final quando dá certo.
    static func write(_ output: URL, duration: Double, onProgress: (@Sendable (Double) -> Void)? = nil,
                      _ args: (String) throws -> [String]) async throws {
        let temp = output.deletingLastPathComponent().appendingPathComponent(".\(output.lastPathComponent).parcial")
        defer { try? FileManager.default.removeItem(at: temp) }
        try await run("ffmpeg", args(temp.path), onSeconds: { s in onProgress?(duration > 0 ? min(max(s / duration, 0), 1) : 0) })
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: temp, to: output)
    }
}
