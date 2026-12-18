import SwiftUI
import PDFKit
import UniformTypeIdentifiers

extension MainView {
    func discoverPrinters() {
        let service = cups
        Task.detached(priority: .userInitiated) { [service] in
            do {
                let result = try service.printers()
                await MainActor.run {
                    printers = result
                    status = result.isEmpty ? "Nenhuma impressora CUPS encontrada" : "\(result.count) impressora(s) disponível(is)"
                    statusIsError = result.isEmpty
                    if let preferred = result.first(where: { $0.id == selectedPrinter }) ?? result.first(where: \.isDefault) ?? result.first {
                        selectedPrinter = preferred.id
                        migrateLegacyProfiles(to: preferred.id)
                        activateProfile(for: preferred.id)
                        refreshOptions()
                    }
                }
            } catch { await MainActor.run { status = "Falha ao consultar CUPS: \(error.localizedDescription)"; statusIsError = true } }
        }
    }

    func selectPrinter(_ printerID: String) {
        guard selectedPrinter != printerID,
              printers.contains(where: { $0.id == printerID }) else { return }
        selectedPrinter = printerID
        activateProfile(for: printerID)
        refreshOptions()
    }

    func activateProfile(for printerID: String) {
        if let current = profiles.first(where: { $0.id == selectedProfileID && $0.printerID == printerID }) {
            selectedProfileID = current.id
        } else if let existing = profiles.first(where: { $0.printerID == printerID }) {
            selectedProfileID = existing.id
        } else {
            let starter = PrintProfile(name: "Padrão", printerID: printerID)
            profiles.append(starter)
            savedProfiles.append(starter)
            selectedProfileID = starter.id
            do {
                try ProfileStore.standard.save(savedProfiles)
            } catch {
                status = "Não foi possível salvar o preset padrão da impressora: \(error.localizedDescription)"
                statusIsError = true
            }
        }
    }

    func migrateLegacyProfiles(to printerID: String) {
        var changed = false
        for index in profiles.indices where profiles[index].printerID == nil {
            profiles[index].printerID = printerID
            changed = true
        }
        for index in savedProfiles.indices where savedProfiles[index].printerID == nil {
            savedProfiles[index].printerID = printerID
        }
        guard changed else { return }
        do {
            try ProfileStore.standard.save(savedProfiles)
            status = "Presets existentes vinculados a \(selectedPrinterName)"
            statusIsError = false
        } catch {
            status = "Não foi possível atualizar os presets existentes: \(error.localizedDescription)"
            statusIsError = true
        }
    }

    func refreshOptions() {
        let service = cups, printerID = selectedPrinter
        options = []
        optionsForPrinterID = nil
        Task.detached(priority: .userInitiated) { [service] in
            let result = try? service.options(for: printerID)
            await MainActor.run {
                guard selectedPrinter == printerID else { return }
                options = result ?? []
                optionsForPrinterID = printerID
                selectSheetMediaForPDF()
                updatePreview()
            }
        }
    }

    func importDocument() {
        let panel = NSOpenPanel()
        let zplType = UTType(filenameExtension: "zpl") ?? .plainText
        panel.allowedContentTypes = [.pdf, zplType, .plainText, .png, .jpeg, .folder]
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK, let url = panel.url { importDocumentOrFolder(url) }
    }

    func importDocumentOrFolder(_ url: URL) {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        guard isDirectory else { loadDocument(url); return }
        do {
            let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
            let documents = files.filter { candidate in
                switch candidate.pathExtension.lowercased() {
                case "pdf", "zpl", "png", "jpg", "jpeg": return true
                case "txt": return (try? ZPLRenderingService.containsZPL(Data(contentsOf: candidate))) ?? false
                default: return false
                }
            }.sorted {
                let firstDate = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let secondDate = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return firstDate > secondDate
            }
            guard !documents.isEmpty else { status = "Nenhum PDF, ZPL ou imagem PNG/JPEG encontrado nessa pasta"; statusIsError = true; return }
            if documents.count == 1 { loadDocument(documents[0]); return }
            candidatePDFs = documents
            isShowingPDFChooser = true
            status = "\(documents.count) arquivos encontrados na pasta"; statusIsError = false
        } catch {
            status = "Não foi possível ler a pasta: \(error.localizedDescription)"; statusIsError = true
        }
    }

    func loadDocument(_ url: URL, overprintChoice: Bool? = nil) {
        let loadToken = UUID()
        documentLoadToken = loadToken
        previewToken = UUID()
        removeTemporarySourcePDF()
        if let previewURL { try? FileManager.default.removeItem(at: previewURL) }
        previewURL = nil
        pdfURL = nil
        imageSourceURL = nil
        documentDisplayName = url.lastPathComponent
        originalDocumentPath = url.path
        zplPaperWidthMM = nil
        zplPaperHeightMM = nil
        zplPaperSizeSource = ""
        zplSourceURL = nil
        pdfPageDimensionsMM = nil
        customSheetFormatForPDF = false
        zplOverprintChoice = overprintChoice
        pendingOverprintURL = nil
        textOverprintWarning = nil
        zplColumnsOnSheet = 1
        pageSelectionMode = "all"
        pageRangeInput = ""
        currentPage = 0

        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { loadPDF(url, loadToken: loadToken); return }
        if ["png", "jpg", "jpeg"].contains(ext) { loadImage(url, loadToken: loadToken); return }
        if ext == "zpl" || ext == "txt" {
            guard let data = try? Data(contentsOf: url), ZPLRenderingService.containsZPL(data) else {
                status = "O arquivo de texto selecionado não contém um código ZPL válido."; statusIsError = true; return
            }
            let overprintSummary = ZPLRenderingService.textOverprintSummary(in: data)
            if overprintSummary.duplicateCount > 0, overprintChoice == nil {
                zplSourceURL = url
                pendingOverprintURL = url
                textOverprintWarning = overprintSummary
                status = "Sobreposição de texto detectada; aguardando sua escolha."; statusIsError = false
                return
            }
            let withoutOverprints = overprintChoice == true ? ZPLRenderingService.removingTextOverprints(from: data) : data
            let renderData = ZPLRenderingService.applyingTextStyle(zplTextStyle, to: withoutOverprints)
            let settings = profile.wrappedValue
            let density = zplDensity(for: settings)
            let dimensions = ZPLRenderingService.labelDimensions(in: data, fallbackWidthMM: settings.paperWidthMM, fallbackHeightMM: settings.paperHeightMM, dpmm: density)
            let declared = ZPLRenderingService.declaredDimensions(in: data)
            let repeatsToColumns = ZPLRenderingService.shouldRepeatSingleLabel(in: data, labelWidthMM: settings.labelWidthMM, columns: settings.columns, columnGapMM: settings.columnGapMM, dpmm: density)
            zplPaperWidthMM = repeatsToColumns ? settings.paperWidthMM : dimensions.width
            zplPaperHeightMM = dimensions.height
            zplColumnsOnSheet = ZPLRenderingService.columnsOnSheet(in: data, labelWidthMM: settings.labelWidthMM, columns: settings.columns, columnGapMM: settings.columnGapMM, dpmm: density)
            zplSourceURL = url
            if declared.width && declared.height {
                zplPaperSizeSource = "Dimensões declaradas no ZPL"
            } else if declared.width || declared.height {
                zplPaperSizeSource = "ZPL e perfil selecionado"
            } else if abs(dimensions.width - settings.paperWidthMM) > 0.5 || abs(dimensions.height - settings.paperHeightMM) > 0.5 {
                zplPaperSizeSource = "Estimativa pelo conteúdo do ZPL"
            } else {
                zplPaperSizeSource = "Tamanho do perfil selecionado"
            }
            convertZPL(url, sourceData: renderData, settings: settings, density: density, loadToken: loadToken)
            return
        }
        status = "Formato não suportado. Selecione um PDF, arquivo ZPL ou imagem PNG/JPEG."; statusIsError = true
    }

    func loadImage(_ url: URL, loadToken: UUID) {
        imageSourceURL = url
        status = "Carregando imagem…"
        statusIsError = false
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-image-\(UUID().uuidString).pdf")
        Task.detached(priority: .userInitiated) {
            do {
                try PDFLayoutService().renderImage(imageURL: url, outputURL: outputURL)
                await MainActor.run {
                    guard documentLoadToken == loadToken else { try? FileManager.default.removeItem(at: outputURL); return }
                    pdfURL = outputURL
                    documentDisplayName = url.lastPathComponent
                    originalDocumentPath = url.path
                    pdfPageDimensionsMM = nil
                    customSheetFormatForPDF = false
                    currentPage = 0
                    status = "Imagem carregada"; statusIsError = false
                    updatePreview()
                }
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                await MainActor.run {
                    guard documentLoadToken == loadToken else { return }
                    imageSourceURL = nil
                    status = "Não foi possível abrir esta imagem: \(error.localizedDescription)"; statusIsError = true
                }
            }
        }
    }

    func loadPDF(_ url: URL, loadToken: UUID) {
        guard PDFDocument(url: url) != nil else { status = "Não foi possível abrir este PDF"; statusIsError = true; return }
        guard documentLoadToken == loadToken else { return }
        pdfURL = url
        pdfPageDimensionsMM = PDFLayoutService.pageSizeMM(at: url)
        selectSheetMediaForPDF()
        currentPage = 0; status = "PDF carregado"; statusIsError = false; updatePreview()
    }

    func selectSheetMediaForPDF() {
        guard imageSourceURL == nil, !isLabelPrinter, let pdfPageDimensionsMM else {
            customSheetFormatForPDF = false
            return
        }
        guard let option = sheetMediaOption else {
            if let value = PaperMediaFormat.matchingStandardValue(widthMM: pdfPageDimensionsMM.width, heightMM: pdfPageDimensionsMM.height) {
                customSheetFormatForPDF = false
                if profile.wrappedValue.driverOptions["media"] != value {
                    var updated = profile.wrappedValue
                    updated.driverOptions["media"] = value
                    profile.wrappedValue = updated
                }
            } else {
                customSheetFormatForPDF = true
                var updated = profile.wrappedValue
                updated.driverOptions.removeValue(forKey: "media")
                profile.wrappedValue = updated
            }
            return
        }
        guard let value = PaperMediaFormat.matchingValue(in: option, widthMM: pdfPageDimensionsMM.width, heightMM: pdfPageDimensionsMM.height) else {
            customSheetFormatForPDF = false
            return
        }
        customSheetFormatForPDF = false
        guard profile.wrappedValue.driverOptions[option.name] != value else { return }
        var updated = profile.wrappedValue
        updated.driverOptions[option.name] = value
        profile.wrappedValue = updated
    }

    func resolveTextOverprint(remove: Bool) {
        guard let url = pendingOverprintURL else { return }
        pendingOverprintURL = nil
        textOverprintWarning = nil
        loadDocument(url, overprintChoice: remove)
    }

    func convertZPL(_ url: URL, sourceData: Data, settings: PrintProfile, density: Int, loadToken: UUID) {
        status = "Convertendo ZPL localmente…"; statusIsError = false
        Task.detached(priority: .userInitiated) {
            do {
                let rendered = try await ZPLRenderingService().render(
                    sourceURL: url,
                    sourceData: sourceData,
                    fallbackWidthMM: settings.paperWidthMM,
                    fallbackHeightMM: settings.paperHeightMM,
                    dpmm: density,
                    labelWidthMM: settings.labelWidthMM,
                    columns: settings.columns,
                    columnGapMM: settings.columnGapMM
                )
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-zpl-\(UUID().uuidString).pdf")
                try rendered.pdfData.write(to: output, options: .atomic)
                await MainActor.run {
                    guard documentLoadToken == loadToken else { try? FileManager.default.removeItem(at: output); return }
                    pdfURL = output
                    documentDisplayName = url.lastPathComponent
                    originalDocumentPath = url.path
                    zplPaperWidthMM = rendered.paperWidthMM; zplPaperHeightMM = rendered.paperHeightMM
                    zplColumnsOnSheet = rendered.columnsOnSheet
                    currentPage = 0
                    status = "ZPL convertido localmente · \(Int(rendered.paperWidthMM)) × \(Int(rendered.paperHeightMM)) mm"; statusIsError = false
                    updatePreview()
                }
            } catch {
                await MainActor.run {
                    guard documentLoadToken == loadToken else { return }
                    status = "Falha ao converter ZPL: \(error.localizedDescription)"; statusIsError = true
                }
            }
        }
    }

    func zplDensity(for settings: PrintProfile) -> Int {
        let configured = settings.driverOptions["Resolution"] ?? options.first(where: { $0.name == "Resolution" })?.defaultValue ?? ""
        return zplDensity(from: configured)
    }

    func zplDensity(from configured: String) -> Int {
        let digits = configured.prefix(while: { $0.isNumber })
        guard let dpi = Int(digits), dpi > 0 else { return 8 }
        if dpi >= 500 { return 24 }
        if dpi >= 250 { return 12 }
        return 8
    }

    func removeTemporarySourcePDF() {
        guard let url = pdfURL,
              (url.lastPathComponent.hasPrefix("dn-smart-print-zpl-") || url.lastPathComponent.hasPrefix("dn-smart-print-image-")) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func updatePreview() {
        guard let source = pdfURL else { previewURL = nil; return }
        let settings = profile.wrappedValue
        let paperWidth = effectivePaperWidthMM
        let paperHeight = effectivePaperHeightMM
        let imageURL = imageSourceURL
        let token = UUID(); previewToken = token
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-preview-\(token.uuidString).pdf")
        Task.detached(priority: .utility) {
            var imagePDFURL: URL?
            do {
                let layoutSource: URL
                if let imageURL {
                    let convertedURL = FileManager.default.temporaryDirectory.appendingPathComponent("dn-smart-print-preview-image-\(token.uuidString).pdf")
                    try PDFLayoutService().renderImage(imageURL: imageURL, outputURL: convertedURL)
                    imagePDFURL = convertedURL
                    layoutSource = convertedURL
                } else {
                    layoutSource = source
                }
                try PDFLayoutService().render(sourceURL: layoutSource, outputURL: output, paperWidthMM: paperWidth, paperHeightMM: paperHeight, scalePercent: settings.scale, rotation: settings.manualRotation, offsetXMM: settings.layoutOffsetXMM, offsetYMM: settings.layoutOffsetYMM, centered: settings.centerContent, layoutMode: settings.layoutMode ?? .fit)
                if let imagePDFURL { try? FileManager.default.removeItem(at: imagePDFURL) }
                await MainActor.run {
                    guard previewToken == token else { try? FileManager.default.removeItem(at: output); return }
                    let oldURL = previewURL; previewURL = output
                    if let oldURL { try? FileManager.default.removeItem(at: oldURL) }
                }
            } catch {
                if let imagePDFURL { try? FileManager.default.removeItem(at: imagePDFURL) }
                await MainActor.run {
                    guard previewToken == token else { return }
                    status = "Falha ao gerar prévia: \(error.localizedDescription)"; statusIsError = true
                }
            }
        }
    }
}
