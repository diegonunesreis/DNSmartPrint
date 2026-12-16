#if SWIFT_PACKAGE
@testable import DNSmartPrint
#endif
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
}
