import SwiftUI
import PDFKit
import UniformTypeIdentifiers

extension MainView {
    func parsePageRange(_ input: String, pageCount: Int) -> [Int]? {
        let parts = input.split(separator: ",", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var pages = Set<Int>()
        for part in parts {
            let token = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { return nil }
            let bounds = token.split(separator: "-", omittingEmptySubsequences: false)
            let start: Int
            let end: Int
            if bounds.count == 1, let page = Int(String(bounds[0]).trimmingCharacters(in: .whitespacesAndNewlines)) {
                start = page
                end = page
            } else if bounds.count == 2,
                      let lower = Int(String(bounds[0]).trimmingCharacters(in: .whitespacesAndNewlines)),
                      let upper = Int(String(bounds[1]).trimmingCharacters(in: .whitespacesAndNewlines)) {
                start = lower
                end = upper
            } else {
                return nil
            }
            guard start >= 1, end >= start, end <= pageCount else { return nil }
            pages.formUnion(start...end)
        }
        return pages.isEmpty ? nil : pages.sorted().map { $0 - 1 }
    }

    func reprint(_ job: PrintJob) {
        guard let path = job.sourcePath else { status = "Arquivo original indisponível para reimpressão"; statusIsError = true; return }
        let source = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { status = "Arquivo original não está mais neste local"; statusIsError = true; return }
        submit(sourceURL: source, printerID: job.printerID, copies: job.copies, profileName: job.profileName, options: job.options, layout: job)
    }

    func printDocument(test: Bool) {
        guard let sourceURL = pdfURL, PDFDocument(url: sourceURL) != nil else { return }
        let selected = profile.wrappedValue
        guard isPageSelectionValid, !selectedPageIndices.isEmpty else {
            status = "Revise a seleção de páginas antes de imprimir."; statusIsError = true; return
        }
        let pagesForJob = test ? Array(selectedPageIndices.prefix(1)) : selectedPageIndices
        let imageURL = imageSourceURL
        let reviewMedia: PaperMediaFormat? = {
            guard zplSourceURL == nil, imageURL == nil, !customSheetFormatForPDF else { return nil }
            if isLabelPrinter {
                return PaperMediaFormat(title: "Etiqueta", widthMM: effectivePaperWidthMM, heightMM: effectivePaperHeightMM)
            }
            return selectedSheetFormat
        }()
        let warnings = PrePrintReviewService().review(
            sourceURL: sourceURL,
            imageURL: imageURL,
            isZPL: zplSourceURL != nil,
            selectedPages: pagesForJob,
            paperWidthMM: effectivePaperWidthMM,
            paperHeightMM: effectivePaperHeightMM,
            profile: selected,
            selectedMedia: reviewMedia
        )
        guard warnings.isEmpty else {
            prePrintWarnings = warnings
            pendingPrintIsTest = test
            isShowingPrePrintReview = true
            return
        }
        startPrintDocument(test: test)
    }

    func startPrintDocument(test: Bool) {
        guard let sourceURL = pdfURL, PDFDocument(url: sourceURL) != nil else { return }
        let displayName = documentDisplayName.isEmpty ? sourceURL.lastPathComponent : documentDisplayName
        let sourcePath = originalDocumentPath ?? sourceURL.path
        let selected = profile.wrappedValue, printerID = selectedPrinter, count = test ? 1 : copies
        guard isPageSelectionValid, !selectedPageIndices.isEmpty else {
            status = "Revise a seleção de páginas antes de imprimir."; statusIsError = true; return
        }
        let pagesForJob = test ? Array(selectedPageIndices.prefix(1)) : selectedPageIndices
        let imageURL = imageSourceURL
        let service = cups
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-\(UUID().uuidString).pdf")
        let sourceSnapshotURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-source-\(UUID().uuidString).pdf")
        if imageURL == nil {
            do { try FileManager.default.copyItem(at: sourceURL, to: sourceSnapshotURL) }
            catch { status = "Não foi possível preparar uma cópia estável do documento: \(error.localizedDescription)"; statusIsError = true; return }
        }
        let paperWidth = effectivePaperWidthMM
        let paperHeight = effectivePaperHeightMM
        let rotateForPrinter = !isLabelPrinter && paperWidth > paperHeight
        let availableOptionNames = Set(optionsForPrinterID == printerID ? options.map(\.name) : [])
        // The PDF already has the selected sheet size and placement. Ask CUPS
        // to preserve those physical coordinates for manually placed content.
        var values: [(String, String)] = selected.contentPlacement == nil && !rotateForPrinter
            ? [("fit-to-page", "")] : [("print-scaling", "none")]
        if isLabelPrinter || customSheetFormatForPDF {
            let mediaWidth = rotateForPrinter ? paperHeight : paperWidth
            let mediaHeight = rotateForPrinter ? paperWidth : paperHeight
            values.append(("media", "Custom.\(Int(mediaWidth.rounded()))x\(Int(mediaHeight.rounded()))mm"))
        } else if let mediaOption = sheetMediaOption, let mediaValue = selectedSheetMediaValue {
            values.append((mediaOption.name, mediaValue))
        } else if let mediaValue = selectedSheetMediaValue {
            values.append(("media", mediaValue))
        }
        if !isLabelPrinter {
            // Landscape layouts are rotated into a portrait media box before
            // submission, matching the sheet as fed to the printer.
            values.append(("orientation-requested", "3"))
        }
        let supportedProfileOptions: [(String, String)] = [
            ("OP_PrintSpeed", "\(selected.speed)"),
            ("OP_PrintDensity", "\(selected.density)"),
            ("OP_LabelGAP", "\(selected.gap)"),
            ("OP_HorizontalOffset", "\(selected.horizontalOffset)"),
            ("OP_VerticalOffset", "\(selected.verticalOffset)")
        ]
        values += supportedProfileOptions.filter { availableOptionNames.contains($0.0) }
        let selectedMediaOptionName = sheetMediaOption?.name
        let profileControlledOptionNames: Set<String> = ["OP_PrintSpeed", "OP_PrintDensity", "OP_LabelGAP"]
        values += selected.driverOptions
            .filter {
                availableOptionNames.contains($0.key)
                    && $0.key != selectedMediaOptionName
                    && $0.key != "media"
                    && (isLabelPrinter || !["orientation-requested", "landscape"].contains($0.key.lowercased()))
                    && ((selected.contentPlacement == nil && !rotateForPrinter) || ($0.key != "fit-to-page" && $0.key != "print-scaling"))
                    && !profileControlledOptionNames.contains($0.key)
            }
            .map { ($0.key, $0.value) }
        // A driver option can be represented both by a dedicated profile field
        // and by the raw advanced-options dictionary. Keep the last selected
        // value and pass each CUPS key only once.
        let optionValues = Dictionary(values, uniquingKeysWith: { _, latest in latest })
        let printOptions = optionValues
            .map { ($0.key, $0.value) }
            .sorted { $0.0 < $1.0 }
        let pageCount = pagesForJob.count
        status = "Preparando documento…"; statusIsError = false
        Task.detached(priority: .userInitiated) {
            do {
                if let imageURL {
                    try PDFLayoutService().renderImage(imageURL: imageURL, outputURL: sourceSnapshotURL)
                }
                try PDFLayoutService().render(sourceURL: sourceSnapshotURL, outputURL: outputURL, paperWidthMM: paperWidth, paperHeightMM: paperHeight, scalePercent: selected.scale, rotation: selected.manualRotation, offsetXMM: selected.layoutOffsetXMM, offsetYMM: selected.layoutOffsetYMM, centered: selected.centerContent, layoutMode: selected.layoutMode ?? .fit, pageIndices: pagesForJob, placement: selected.contentPlacement, rotateLandscapeForPrinting: rotateForPrinter)
                let response = try service.printPDF(outputURL, printer: printerID, options: printOptions, copies: count)
                var job = PrintJob(documentName: displayName, printerID: printerID, profileName: selected.name, copies: count, pageCount: pageCount, options: optionValues, cupsResponse: response, pageIndices: pagesForJob, sourcePath: sourcePath, paperWidthMM: paperWidth, paperHeightMM: paperHeight, scalePercent: selected.scale, rotation: selected.manualRotation, offsetXMM: selected.layoutOffsetXMM, offsetYMM: selected.layoutOffsetYMM, centered: selected.centerContent, layoutMode: selected.layoutMode ?? .fit)
                job.contentPlacement = selected.contentPlacement
                let completedJob = job
                await MainActor.run {
                    history.insert(completedJob, at: 0); try? PrintHistoryStore.standard.save(history)
                    status = test ? "Impressão de teste enviada · \(response)" : "Trabalho enviado · \(response)"; statusIsError = false
                }
                try? FileManager.default.removeItem(at: outputURL)
                try? FileManager.default.removeItem(at: sourceSnapshotURL)
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                try? FileManager.default.removeItem(at: sourceSnapshotURL)
                await MainActor.run { status = "Falha na impressão: \(error.localizedDescription)"; statusIsError = true }
            }
        }
    }

    func submit(sourceURL: URL, printerID: String, copies: Int, profileName: String, options: [String: String], layout: PrintJob) {
        let service = cups
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-reprint-\(UUID().uuidString).pdf")
        let rotateForPrinter = layout.paperWidthMM > layout.paperHeightMM && options["orientation-requested"] != nil
        var normalizedOptions = options
        if rotateForPrinter {
            normalizedOptions["orientation-requested"] = "3"
            normalizedOptions.removeValue(forKey: "landscape")
            normalizedOptions.removeValue(forKey: "fit-to-page")
            normalizedOptions["print-scaling"] = "none"
            if normalizedOptions["media"]?.hasPrefix("Custom.") == true {
                normalizedOptions["media"] = "Custom.\(layout.paperHeightMM) x \(layout.paperWidthMM)mm".replacingOccurrences(of: " ", with: "")
            }
        }
        let jobOptions = normalizedOptions
        let cupOptions = jobOptions.map { ($0.key, $0.value) }
        let isZPL = ["zpl", "txt"].contains(sourceURL.pathExtension.lowercased())
        let isRasterImage = ["png", "jpg", "jpeg"].contains(sourceURL.pathExtension.lowercased())
        let dpmm = zplDensity(from: options["Resolution"] ?? "")
        status = "Preparando reimpressão…"; statusIsError = false
        Task.detached(priority: .userInitiated) {
            var convertedURL: URL?
            do {
                let layoutSourceURL: URL
                if isZPL {
                    let sourceData = try Data(contentsOf: sourceURL)
                    let rendered = try await ZPLRenderingService().render(sourceURL: sourceURL, sourceData: sourceData, fallbackWidthMM: layout.paperWidthMM, fallbackHeightMM: layout.paperHeightMM, dpmm: dpmm)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-reprint-zpl-\(UUID().uuidString).pdf")
                    try rendered.pdfData.write(to: url, options: .atomic)
                    convertedURL = url
                    layoutSourceURL = url
                } else if isRasterImage {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-reprint-image-\(UUID().uuidString).pdf")
                    try PDFLayoutService().renderImage(imageURL: sourceURL, outputURL: url)
                    convertedURL = url
                    layoutSourceURL = url
                } else {
                    layoutSourceURL = sourceURL
                }
                try PDFLayoutService().render(sourceURL: layoutSourceURL, outputURL: outputURL, paperWidthMM: layout.paperWidthMM, paperHeightMM: layout.paperHeightMM, scalePercent: layout.scalePercent, rotation: layout.rotation, offsetXMM: layout.offsetXMM, offsetYMM: layout.offsetYMM, centered: layout.centered, layoutMode: layout.layoutMode ?? .fit, pageIndices: layout.pageIndices, placement: layout.contentPlacement, rotateLandscapeForPrinting: rotateForPrinter)
                let response = try service.printPDF(outputURL, printer: printerID, options: cupOptions, copies: copies)
                var repeated = PrintJob(documentName: sourceURL.lastPathComponent, printerID: printerID, profileName: profileName, copies: copies, pageCount: layout.pageCount, options: jobOptions, cupsResponse: response, pageIndices: layout.pageIndices, sourcePath: sourceURL.path, paperWidthMM: layout.paperWidthMM, paperHeightMM: layout.paperHeightMM, scalePercent: layout.scalePercent, rotation: layout.rotation, offsetXMM: layout.offsetXMM, offsetYMM: layout.offsetYMM, centered: layout.centered, layoutMode: layout.layoutMode ?? .fit)
                repeated.contentPlacement = layout.contentPlacement
                let completedJob = repeated
                await MainActor.run { history.insert(completedJob, at: 0); try? PrintHistoryStore.standard.save(history); status = "Reimpressão enviada · \(response)"; statusIsError = false }
                try? FileManager.default.removeItem(at: outputURL)
                if let convertedURL { try? FileManager.default.removeItem(at: convertedURL) }
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                if let convertedURL { try? FileManager.default.removeItem(at: convertedURL) }
                await MainActor.run { status = "Falha na reimpressão: \(error.localizedDescription)"; statusIsError = true }
            }
        }
    }

}
