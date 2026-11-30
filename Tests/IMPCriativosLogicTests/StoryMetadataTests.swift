import XCTest

/// 1.0.0-beta.29: cópia dos metadados do original (chave "Limpar hash e metadados" desligada), lendo e escrevendo os bytes.
/// Os mesmos casos estão no teste do Windows (StoryMetadataTests.cs).
final class StoryMetadataTests: XCTestCase {
    private func segment(_ marker: UInt8, _ payload: [UInt8]) -> [UInt8] {
        let n = payload.count + 2
        return [0xFF, marker, UInt8(n >> 8), UInt8(n & 0xFF)] + payload
    }

    private func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
        let n = data.count
        let td = Array(type.utf8) + data
        let c = StoryMetadata.crc32(td)
        return [UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] + td
            + [UInt8(c >> 24 & 255), UInt8(c >> 16 & 255), UInt8(c >> 8 & 255), UInt8(c & 255)]
    }

    /// TIFF mínimo com uma entrada de orientação (valor 6) no IFD0.
    private func tiff(little: Bool) -> [UInt8] {
        if little {
            return [0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, 0x01, 0x00,
                    0x12, 0x01, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00,
                    0x00, 0x00, 0x00, 0x00]
        }
        return [0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, 0x00, 0x01,
                0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x06, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00]
    }

    private let soi: [UInt8] = [0xFF, 0xD8]
    private let eoi: [UInt8] = [0xFF, 0xD9]
    private var app0: [UInt8] { segment(0xE0, Array("JFIF".utf8) + [0, 1, 1, 0, 0, 1, 0, 1, 0, 0]) }
    private var body: [UInt8] { segment(0xDB, [0, 1, 2]) + [0xFF, 0xDA, 0x00, 0x02, 9, 9] + eoi }

    func testOrientationBecomesNormalInBothByteOrders() {
        let le = StoryMetadata.resetOrientation(tiff(little: true))
        XCTAssertEqual(Array(le[18...19]), [1, 0])
        let be = StoryMetadata.resetOrientation(tiff(little: false))
        XCTAssertEqual(Array(be[18...19]), [0, 1])
        XCTAssertEqual(StoryMetadata.resetOrientation([1, 2, 3]), [1, 2, 3], "lixo continua como estava")
    }

    func testJPEGToJPEGCopiesExifXmpIptcAndComments() {
        let xmp = Array("<x:xmpmeta/>".utf8)
        let original = soi + app0 + segment(0xE1, StoryMetadata.exifHeader + tiff(little: true))
            + segment(0xE1, StoryMetadata.xmpHeader + xmp) + segment(0xED, Array("Photoshop 3.0".utf8) + [0, 1, 2])
            + segment(0xFE, Array("ola".utf8)) + segment(0xE2, Array("ICC_PROFILE".utf8)) + body
        let bag = StoryMetadata.read(original)
        XCTAssertEqual(bag.exif.map { Array($0[18...19]) }, [1, 0], "orientação já zerada na leitura")
        XCTAssertEqual(bag.xmp, xmp)
        XCTAssertEqual(bag.iptc, Array("Photoshop 3.0".utf8) + [0, 1, 2])
        XCTAssertEqual(bag.comments, [Array("ola".utf8)])

        let output = soi + app0 + segment(0xE2, Array("ICC_PROFILE".utf8) + [7]) + body
        let carried = [UInt8](StoryMetadata.carry(from: Data(original), into: Data(output)))
        let expected = soi + app0 + segment(0xE1, StoryMetadata.exifHeader + StoryMetadata.resetOrientation(tiff(little: true)))
            + segment(0xE1, StoryMetadata.xmpHeader + xmp) + segment(0xED, Array("Photoshop 3.0".utf8) + [0, 1, 2])
            + segment(0xFE, Array("ola".utf8)) + segment(0xE2, Array("ICC_PROFILE".utf8) + [7]) + body
        XCTAssertEqual(carried, expected, "entra depois do APP0, e o perfil sRGB da saída fica")
    }

    func testPNGToPNGAndAcrossFormats() {
        let sig = StoryMetadata.pngSignature
        let ihdr = chunk("IHDR", Array(repeating: 1, count: 13))
        let idat = chunk("IDAT", [9, 9, 9])
        let iend = chunk("IEND", [])
        let xmp = Array("<x:xmpmeta/>".utf8)
        let original = sig + ihdr + chunk("eXIf", tiff(little: false)) + chunk("tEXt", Array("Author".utf8) + [0] + Array("Fulano".utf8))
            + chunk("iTXt", StoryMetadata.xmpKeyword + [0, 0, 0, 0, 0] + xmp) + idat + iend
        let bag = StoryMetadata.read(original)
        XCTAssertEqual(bag.exif, StoryMetadata.resetOrientation(tiff(little: false)))
        XCTAssertEqual(bag.xmp, xmp)
        XCTAssertEqual(bag.pngText, [Array("tEXt".utf8) + Array("Author".utf8) + [0] + Array("Fulano".utf8)])

        let output = sig + ihdr + chunk("sRGB", [0]) + idat + iend
        let png = [UInt8](StoryMetadata.carry(from: Data(original), into: Data(output)))
        XCTAssertEqual(png, sig + ihdr + chunk("sRGB", [0]) + chunk("eXIf", StoryMetadata.resetOrientation(tiff(little: false)))
            + chunk("iTXt", StoryMetadata.xmpKeyword + [0, 0, 0, 0, 0] + xmp)
            + chunk("tEXt", Array("Author".utf8) + [0] + Array("Fulano".utf8)) + idat + iend)

        // PNG → JPEG: EXIF e XMP passam; o texto do PNG não
        let jpeg = [UInt8](StoryMetadata.carry(from: Data(original), into: Data(soi + body)))
        XCTAssertEqual(jpeg, soi + segment(0xE1, StoryMetadata.exifHeader + StoryMetadata.resetOrientation(tiff(little: false)))
            + segment(0xE1, StoryMetadata.xmpHeader + xmp) + body)

        // JPEG → PNG: comentário vira tEXt "Comment"; IPTC não passa
        let fromJPEG = soi + segment(0xFE, Array("oi".utf8)) + segment(0xED, [1, 2]) + body
        let png2 = [UInt8](StoryMetadata.carry(from: Data(fromJPEG), into: Data(output)))
        XCTAssertEqual(png2, sig + ihdr + chunk("sRGB", [0]) + chunk("tEXt", Array("Comment".utf8) + [0] + Array("oi".utf8)) + idat + iend)
    }

    func testNothingToCarryKeepsTheOutput() {
        let output = Data(soi + app0 + body)
        XCTAssertEqual(StoryMetadata.carry(from: Data(soi + app0 + body), into: output), output)
        XCTAssertEqual(StoryMetadata.carry(from: Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), into: output), output)
    }

    func testCRC32MatchesThePNGStandard() {
        XCTAssertEqual(StoryMetadata.crc32(Array("IEND".utf8)), 0xAE42_6082)
    }
}
