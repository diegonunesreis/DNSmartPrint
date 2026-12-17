@testable import DNSmartPrint
import XCTest
final class CUPSTests: XCTestCase {
    func testPrinterParsingAndDefault() {
        let printers = CUPSService.parsePrinters("printer _LABEL_9X20 is idle. enabled since today\nsystem default destination: _LABEL_9X20")
        XCTAssertEqual(printers.count, 1)
        XCTAssertTrue(printers[0].isDefault)
        XCTAssertEqual(printers[0].displayName, " LABEL 9X20")
    }
    func testOptionParsing() {
        let options = CUPSService.parseOptions("PageSize/Paper Size: 100mmx150mm *Custom.80x25mm\nOP_PrintSpeed: *8 1 2 3")
        XCTAssertEqual(options[0].defaultValue, "Custom.80x25mm")
        XCTAssertEqual(options[1].values, ["8", "1", "2", "3"])
    }

    func testPrintArgumentsMatchValidatedCUPSOptions() {
        let pdf = URL(fileURLWithPath: "/tmp/etiqueta teste.pdf")
        let args = CUPSService.printArguments(
            url: pdf,
            printer: "_LABEL_9X20",
            options: [
                ("media", "Custom.80x25mm"),
                ("fit-to-page", ""),
                ("OP_PrintSpeed", "8"),
                ("OP_PrintDensity", "6"),
                ("OP_LabelGAP", "2"),
                ("OP_Rotate", "0"),
                ("OP_HorizontalOffset", "0"),
                ("OP_VerticalOffset", "0")
            ],
            copies: 1
        )

        XCTAssertEqual(args, [
            "-d", "_LABEL_9X20", "-n", "1",
            "-o", "media=Custom.80x25mm",
            "-o", "fit-to-page",
            "-o", "OP_PrintSpeed=8",
            "-o", "OP_PrintDensity=6",
            "-o", "OP_LabelGAP=2",
            "-o", "OP_Rotate=0",
            "-o", "OP_HorizontalOffset=0",
            "-o", "OP_VerticalOffset=0",
            pdf.path
        ])
    }

    func testPrintArgumentsClampCopiesToAtLeastOne() {
        let args = CUPSService.printArguments(
            url: URL(fileURLWithPath: "/tmp/test.pdf"),
            printer: "printer",
            options: [],
            copies: 0
        )
        XCTAssertEqual(args, ["-d", "printer", "-n", "1", "/tmp/test.pdf"])
    }

    func testProfileMigratesLegacyRollWidthToLabelWidthAndColumns() throws {
        let legacy = Data(#"{"name":"Mercado Livre Full","paperWidthMM":80,"paperHeightMM":25}"#.utf8)
        let profile = try JSONDecoder().decode(PrintProfile.self, from: legacy)
        XCTAssertEqual(profile.labelWidthMM, 40)
        XCTAssertEqual(profile.paperHeightMM, 25)
        XCTAssertEqual(profile.columns, 2)
        XCTAssertEqual(profile.paperWidthMM, 80)
    }

    func testProfileCalculatesRollWidthFromLabelSizeColumnsAndSpacing() {
        let profile = PrintProfile(name: "Duas colunas", labelWidthMM: 40, paperHeightMM: 25, columns: 2, columnGapMM: 2)
        XCTAssertEqual(profile.paperWidthMM, 82)
    }

    func testZPLSingleLabelCanBeRepeatedAcrossSelectedColumns() {
        let single = Data("^XA^FO22,115^A0N,18,18^FB300,2,0,L^FDProduto^FS^XZ".utf8)
        XCTAssertTrue(ZPLRenderingService.shouldRepeatSingleLabel(in: single, labelWidthMM: 40, columns: 2, columnGapMM: 0, dpmm: 8))
        XCTAssertEqual(ZPLRenderingService.columnsOnSheet(in: single, labelWidthMM: 40, columns: 2, columnGapMM: 0, dpmm: 8), 2)
        XCTAssertFalse(ZPLRenderingService.shouldRepeatSingleLabel(in: single, labelWidthMM: 40, columns: 1, columnGapMM: 0, dpmm: 8))
    }

    func testZPLAlreadyContainingTwoColumnsIsNotRepeatedAgain() {
        let double = Data("^XA^FO16,115^FB300,2,2,L^FDProduto^FS^FO346,115^FB300,2,2,L^FDProduto^FS^XZ".utf8)
        XCTAssertFalse(ZPLRenderingService.shouldRepeatSingleLabel(in: double, labelWidthMM: 40, columns: 2, columnGapMM: 0, dpmm: 8))
        XCTAssertEqual(ZPLRenderingService.columnsOnSheet(in: double, labelWidthMM: 40, columns: 2, columnGapMM: 0, dpmm: 8), 2)
    }

    func testZPLDetectsNearIdenticalOverprintedText() {
        let zpl = Data("^XA^FT110,98^A0N,22,22^FH^FDGEVD47042^FS^FT109,98^A0N,22,22^FH^FDGEVD47042^FS^XZ".utf8)
        let summary = ZPLRenderingService.textOverprintSummary(in: zpl)
        XCTAssertEqual(summary.duplicateCount, 1)
        XCTAssertEqual(summary.examples, ["GEVD47042"])
    }

    func testZPLRemovingOverprintKeepsOriginalAndOtherText() {
        let zpl = Data("^XA^FT110,98^A0N,22,22^FH^FDGEVD47042^FS^FT109,98^A0N,22,22^FH^FDGEVD47042^FS^FO22,115^A0N,18,18^FDProduto^FS^XZ".utf8)
        let result = ZPLRenderingService.removingTextOverprints(from: zpl)
        let renderedSource = String(decoding: result, as: UTF8.self)

        XCTAssertEqual(renderedSource.components(separatedBy: "GEVD47042").count - 1, 1)
        XCTAssertTrue(renderedSource.contains("Produto"))
        XCTAssertEqual(String(decoding: zpl, as: UTF8.self).components(separatedBy: "GEVD47042").count - 1, 2)
    }
}
