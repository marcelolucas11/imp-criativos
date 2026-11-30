import Foundation

// 1.0.0-beta.29: Otimizador em Lote — chave "Limpar hash e metadados" desligada.
//
// O motor sempre redesenha a imagem num buffer novo, então a saída nasce sem metadados. Com a chave desligada,
// este arquivo copia os metadados do arquivo original para a saída, lendo e escrevendo os bytes direto
// (os mesmos passos na versão Windows, StoryMetadata.cs):
//
// - JPEG de entrada: EXIF (APP1 "Exif"), XMP (APP1 do Adobe), IPTC (APP13) e comentários (COM).
// - PNG de entrada: EXIF (eXIf), XMP (iTXt "XML:com.adobe.xmp") e os outros textos (tEXt, zTXt, iTXt).
// - Saída JPEG: EXIF, XMP, IPTC e comentários (os textos de um PNG não entram).
// - Saída PNG: EXIF, XMP, comentários (como tEXt "Comment") e os textos de um PNG (o IPTC não entra).
//
// A orientação do EXIF vira 1 (normal): a leitura já girou os pixels, e manter o valor antigo giraria a imagem de novo.
// O perfil de cor não é copiado: os pixels novos são sRGB e a saída já leva o perfil sRGB.
// Arquivo puro (só Foundation), para os testes automáticos rodarem sem o app.
enum StoryMetadata {
    struct Bag: Equatable {
        /// TIFF do EXIF (sem o cabeçalho "Exif\0\0").
        var exif: [UInt8]?
        /// Pacote XMP (texto XML).
        var xmp: [UInt8]?
        /// Conteúdo do APP13 (Photoshop 3.0 / IPTC).
        var iptc: [UInt8]?
        /// Comentários (COM do JPEG).
        var comments: [[UInt8]] = []
        /// Blocos de texto de um PNG (tipo de 4 letras + dados), menos o XMP.
        var pngText: [[UInt8]] = []

        var isEmpty: Bool { exif == nil && xmp == nil && iptc == nil && comments.isEmpty && pngText.isEmpty }
    }

    static let exifHeader: [UInt8] = Array("Exif".utf8) + [0, 0]
    static let xmpHeader: [UInt8] = Array("http://ns.adobe.com/xap/1.0/".utf8) + [0]
    static let xmpKeyword: [UInt8] = Array("XML:com.adobe.xmp".utf8)
    static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    /// Tamanho máximo do conteúdo de um segmento JPEG (o campo de tamanho tem 16 bits e conta os próprios 2 bytes).
    static let maxSegmentPayload = 65_533

    /// Copia os metadados de `original` para `output` (JPEG ou PNG já gravado pelo motor). Sem metadados no original,
    /// ou com um formato que não seja JPEG nem PNG, devolve `output` como estava.
    static func carry(from original: Data, into output: Data) -> Data {
        let bag = read([UInt8](original))
        guard !bag.isEmpty else { return output }
        let out = [UInt8](output)
        if isJPEG(out) { return Data(writeJPEG(out, bag)) }
        if isPNG(out) { return Data(writePNG(out, bag)) }
        return output
    }

    static func isJPEG(_ b: [UInt8]) -> Bool { b.count > 4 && b[0] == 0xFF && b[1] == 0xD8 }
    static func isPNG(_ b: [UInt8]) -> Bool { b.count > 8 && Array(b[0..<8]) == pngSignature }

    static func read(_ b: [UInt8]) -> Bag {
        if isJPEG(b) { return readJPEG(b) }
        if isPNG(b) { return readPNG(b) }
        return Bag()
    }

    // MARK: - Leitura

    static func readJPEG(_ b: [UInt8]) -> Bag {
        var bag = Bag()
        var i = 2
        while i + 4 <= b.count, b[i] == 0xFF {
            let marker = b[i + 1]
            if marker == 0xFF { i += 1; continue }
            if marker == 0x01 || (0xD0...0xD8).contains(marker) { i += 2; continue }
            if marker == 0xDA || marker == 0xD9 { break }
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard len >= 2, i + 2 + len <= b.count else { break }
            let payload = Array(b[(i + 4)..<(i + 2 + len)])
            switch marker {
            case 0xE1:
                if bag.exif == nil, starts(payload, with: exifHeader) {
                    bag.exif = Array(payload[exifHeader.count...])
                } else if bag.xmp == nil, starts(payload, with: xmpHeader) {
                    bag.xmp = Array(payload[xmpHeader.count...])
                }
            case 0xED:
                if bag.iptc == nil { bag.iptc = payload }
            case 0xFE:
                bag.comments.append(payload)
            default:
                break
            }
            i += 2 + len
        }
        if let e = bag.exif { bag.exif = resetOrientation(e) }
        return bag
    }

    static func readPNG(_ b: [UInt8]) -> Bag {
        var bag = Bag()
        var i = 8
        while i + 12 <= b.count {
            let len = be32(b, i)
            let end = i + 12 + len
            guard len >= 0, end <= b.count else { break }
            let type = String(decoding: b[(i + 4)..<(i + 8)], as: UTF8.self)
            let data = Array(b[(i + 8)..<(i + 8 + len)])
            if type == "IEND" { break }
            switch type {
            case "eXIf":
                if bag.exif == nil { bag.exif = data }
            case "iTXt":
                if bag.xmp == nil, let x = xmpFromITXt(data) {
                    bag.xmp = x
                } else {
                    bag.pngText.append(Array(b[(i + 4)..<(i + 8 + len)]))
                }
            case "tEXt", "zTXt":
                bag.pngText.append(Array(b[(i + 4)..<(i + 8 + len)]))
            default:
                break
            }
            i = end
        }
        if let e = bag.exif { bag.exif = resetOrientation(e) }
        return bag
    }

    /// Texto XMP de um bloco iTXt "XML:com.adobe.xmp" sem compressão (nil se for outro bloco ou estiver comprimido).
    static func xmpFromITXt(_ d: [UInt8]) -> [UInt8]? {
        guard let k = d.firstIndex(of: 0), Array(d[0..<k]) == xmpKeyword, k + 2 < d.count, d[k + 1] == 0 else { return nil }
        var j = k + 3
        // idioma e palavra-chave traduzida, cada um terminado em zero
        for _ in 0..<2 {
            guard let z = d[j...].firstIndex(of: 0) else { return nil }
            j = z + 1
        }
        return Array(d[j...])
    }

    /// Põe a orientação do EXIF (tag 0x0112 do IFD0) em 1. Qualquer coisa fora do esperado devolve o TIFF como estava.
    static func resetOrientation(_ tiff: [UInt8]) -> [UInt8] {
        var t = tiff
        guard t.count >= 8 else { return t }
        let little: Bool
        if t[0] == 0x49, t[1] == 0x49 { little = true } else if t[0] == 0x4D, t[1] == 0x4D { little = false } else { return t }
        func u16(_ o: Int) -> Int { little ? Int(t[o]) | Int(t[o + 1]) << 8 : Int(t[o]) << 8 | Int(t[o + 1]) }
        func u32(_ o: Int) -> Int {
            little ? Int(t[o]) | Int(t[o + 1]) << 8 | Int(t[o + 2]) << 16 | Int(t[o + 3]) << 24
                : Int(t[o]) << 24 | Int(t[o + 1]) << 16 | Int(t[o + 2]) << 8 | Int(t[o + 3])
        }
        let ifd = u32(4)
        guard ifd >= 8, ifd + 2 <= t.count else { return t }
        let n = u16(ifd)
        for k in 0..<n {
            let e = ifd + 2 + k * 12
            guard e + 12 <= t.count else { break }
            if u16(e) == 0x0112, u16(e + 2) == 3 {
                t[e + 8] = little ? 1 : 0
                t[e + 9] = little ? 0 : 1
            }
        }
        return t
    }

    // MARK: - Escrita

    /// Segmentos novos logo depois do SOI (e do APP0 JFIF, se houver), na ordem EXIF, XMP, IPTC, comentários.
    static func writeJPEG(_ jpeg: [UInt8], _ bag: Bag) -> [UInt8] {
        var segments: [UInt8] = []
        func add(_ marker: UInt8, _ payload: [UInt8]) {
            guard payload.count <= maxSegmentPayload else { return }
            let len = payload.count + 2
            segments += [0xFF, marker, UInt8(len >> 8), UInt8(len & 0xFF)]
            segments += payload
        }
        if let e = bag.exif { add(0xE1, exifHeader + e) }
        if let x = bag.xmp { add(0xE1, xmpHeader + x) }
        if let p = bag.iptc { add(0xED, p) }
        for c in bag.comments { add(0xFE, c) }
        guard !segments.isEmpty else { return jpeg }
        var at = 2
        if jpeg.count > 6, jpeg[2] == 0xFF, jpeg[3] == 0xE0 {
            let len = Int(jpeg[4]) << 8 | Int(jpeg[5])
            if 4 + len <= jpeg.count { at = 4 + len }
        }
        return Array(jpeg[0..<at]) + segments + Array(jpeg[at...])
    }

    /// Blocos novos logo antes do primeiro IDAT, na ordem eXIf, XMP, comentários, textos do PNG original.
    static func writePNG(_ png: [UInt8], _ bag: Bag) -> [UInt8] {
        var chunks: [UInt8] = []
        func add(_ typeAndData: [UInt8]) {
            let len = typeAndData.count - 4
            chunks += [UInt8(len >> 24 & 0xFF), UInt8(len >> 16 & 0xFF), UInt8(len >> 8 & 0xFF), UInt8(len & 0xFF)]
            chunks += typeAndData
            let c = crc32(typeAndData)
            chunks += [UInt8(c >> 24 & 0xFF), UInt8(c >> 16 & 0xFF), UInt8(c >> 8 & 0xFF), UInt8(c & 0xFF)]
        }
        if let e = bag.exif { add(Array("eXIf".utf8) + e) }
        if let x = bag.xmp { add(Array("iTXt".utf8) + xmpKeyword + [0, 0, 0, 0, 0] + x) }
        for c in bag.comments { add(Array("tEXt".utf8) + Array("Comment".utf8) + [0] + c.filter { $0 != 0 }) }
        for t in bag.pngText { add(t) }
        guard !chunks.isEmpty, isPNG(png) else { return png }
        var i = 8
        while i + 12 <= png.count {
            let len = be32(png, i)
            let type = String(decoding: png[(i + 4)..<(i + 8)], as: UTF8.self)
            if type == "IDAT" || type == "IEND" { return Array(png[0..<i]) + chunks + Array(png[i...]) }
            guard len >= 0, i + 12 + len <= png.count else { break }
            i += 12 + len
        }
        return png
    }

    // MARK: - Utilidades

    static func starts(_ b: [UInt8], with prefix: [UInt8]) -> Bool {
        b.count >= prefix.count && Array(b[0..<prefix.count]) == prefix
    }

    static func be32(_ b: [UInt8], _ i: Int) -> Int {
        Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
    }

    static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    /// CRC-32 do PNG (sobre o tipo e os dados do bloco).
    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}
