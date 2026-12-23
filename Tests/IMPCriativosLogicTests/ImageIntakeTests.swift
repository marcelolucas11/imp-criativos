import XCTest

/// Imagens arrastadas ou anexadas em Novo lote e Limpar logo (1.0.0-beta.31).
final class ImageIntakeTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("intake-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("Campanha", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("vazia", isDirectory: true), withIntermediateDirectories: true)
        for f in ["Campanha/a2.jpg", "Campanha/a10.png", "Campanha/leia.txt", "solta.webp", "nota.pdf"] {
            try Data([1]).write(to: tmp.appendingPathComponent(f))
        }
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    private func u(_ s: String) -> URL { tmp.appendingPathComponent(s) }

    func testFolderBringsOnlyItsImagesAndSuggestsTheName() {
        let r = ImageIntake.add([u("Campanha")], to: [])
        XCTAssertEqual(r.files.map(\.lastPathComponent), ["a2.jpg", "a10.png"])
        XCTAssertEqual(r.folderName, "Campanha")
        XCTAssertNil(r.notice)
    }

    func testFilesAreAddedInOrderWithoutRepeatingOrLosingTheCurrentOnes() {
        let first = ImageIntake.add([u("solta.webp")], to: [])
        let r = ImageIntake.add([u("Campanha/a2.jpg"), u("solta.webp"), u("nota.pdf")], to: first.files)
        XCTAssertEqual(r.files.map(\.lastPathComponent), ["solta.webp", "a2.jpg"])
        XCTAssertNil(r.folderName)
        XCTAssertEqual(r.notice, "1 já estavam na lista. 1 arquivo(s) ignorado(s): o app aceita JPG, PNG, WebP e HEIC.")
    }

    func testEmptyFolderWarnsAndDoesNotNameTheBatch() {
        let r = ImageIntake.add([u("vazia")], to: [])
        XCTAssertTrue(r.files.isEmpty)
        XCTAssertNil(r.folderName)
        XCTAssertEqual(r.notice, "1 pasta(s) sem imagens.")
    }
}
