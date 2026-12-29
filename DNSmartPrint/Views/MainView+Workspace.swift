import SwiftUI
import PDFKit
import UniformTypeIdentifiers

extension MainView {
    var workspace: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Preparação de impressão").font(.system(size: 21, weight: .bold, design: .default)).tracking(-0.45)
                    Text("Importe, ajuste e imprima documentos e imagens.").font(.system(size: 12)).foregroundStyle(palette.muted)
                }
                Spacer()
            }
            .padding(.bottom, 16)

            HStack(spacing: 8) {
                surfaceButton(action: importDocument) {
                    Label("Importar PDF, ZPL ou imagem", systemImage: "plus")
                }
                if !documentDisplayName.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: imageSourceURL != nil ? "photo" : (documentDisplayName.lowercased().hasSuffix(".pdf") ? "doc.richtext" : "doc.text"))
                        Text(documentDisplayName).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 12)).foregroundStyle(palette.muted).frame(maxWidth: 200, alignment: .leading)
                }
                Spacer(minLength: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Documento").font(.system(size: 10)).foregroundStyle(palette.muted)
                    Text(documentSizeDescription).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))
                .help(effectivePaperSizeSource)
            }
            .padding(.bottom, 12)

            labelCanvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.line, lineWidth: 1))

            HStack(spacing: 7) {
                Button {
                    let nextPage = max(0, currentPage - 1)
                    guard nextPage != currentPage else { return }
                    currentPage = nextPage
                } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(currentPage > 0 ? palette.muted : palette.dim).disabled(currentPage == 0)
                Text(pdfDocument.map { "Página \(currentPage + 1) de \($0.pageCount)" } ?? "Página 1 de 1")
                    .font(.system(size: 11)).foregroundStyle(palette.muted).monospacedDigit()
                Button {
                    let nextPage = min((pdfDocument?.pageCount ?? 1) - 1, currentPage + 1)
                    guard nextPage != currentPage else { return }
                    currentPage = nextPage
                } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain).foregroundStyle(currentPage + 1 < (pdfDocument?.pageCount ?? 1) ? palette.muted : palette.dim).disabled(currentPage + 1 >= (pdfDocument?.pageCount ?? 1))
                Spacer()
                Text(pdfURL == nil ? "Pré-visualização do documento" : (imageSourceURL != nil ? "Imagem · prévia" : (originalDocumentPath?.lowercased().hasSuffix(".pdf") == true ? "PDF · prévia" : "ZPL · conversão local")))
                    .font(.system(size: 11)).foregroundStyle(palette.muted)
            }
            .padding(.horizontal, 3).padding(.vertical, 10)

            HStack(spacing: 7) {
                Circle().fill(statusIsError ? palette.red : palette.green).frame(width: 7, height: 7)
                Text(status).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 10)
                Text(selectedPrinter.isEmpty ? "Nenhuma impressora" : "Impressora · \(selectedPrinterName)").lineLimit(1)
            }
            .font(.system(size: 11)).foregroundStyle(statusIsError ? palette.red : palette.muted)
            .padding(.vertical, 9)
            .overlay(alignment: .top) { palette.line.frame(height: 1) }
        }
        .padding(.horizontal, 22).padding(.top, 17).padding(.bottom, 0)
        .background(palette.window)
    }

    var documentSizeDescription: String {
        guard let page = originalPDFDocument?.page(at: currentPage) else {
            return "\(Int(effectivePaperWidthMM)) × \(Int(effectivePaperHeightMM)) mm"
        }
        let bounds = page.bounds(for: .mediaBox)
        if let pdfURL, let dimensions = PDFLayoutService.pageSizeMM(at: pdfURL, pageIndex: currentPage) {
            return "\(Int(dimensions.width.rounded())) × \(Int(dimensions.height.rounded())) mm"
        }
        return "\(Int((bounds.width * 25.4 / 72).rounded())) × \(Int((bounds.height * 25.4 / 72).rounded())) mm"
    }

    var labelCanvas: some View {
        GeometryReader { geometry in
            let widthMM = max(1, effectivePaperWidthMM)
            let heightMM = max(1, effectivePaperHeightMM)
            let fit = min((geometry.size.width - 60) / widthMM, (geometry.size.height - 88) / heightMM, 9)
            let scale = max(0.05, fit) * zoom / 100
            let pageWidth = max(25, widthMM * scale)
            let pageHeight = max(25, heightMM * scale)

            ZStack {
                palette.canvas
                if isShowingGrid { canvasGrid }
                if let document = pdfDocument, document.pageCount > 0 {
                    VStack(spacing: 10) {
                        dimensionBracket(widthMM: widthMM, width: pageWidth)
                        canvasSheet(document: document, width: pageWidth, height: pageHeight, pointsPerMM: scale)
                            .shadow(color: palette.shadow, radius: 8, x: 0, y: 4)
                            .overlay(Rectangle().stroke(Color.black.opacity(0.12), lineWidth: 0.6))
                        Text(isLabelPrinter
                             ? "\(columnCount) \(columnCount == 1 ? "coluna" : "colunas") · \(Int(widthMM / Double(columnCount))) × \(Int(heightMM)) mm"
                             : "\(selectedSheetFormat.title) · \(Int(widthMM.rounded())) × \(Int(heightMM.rounded())) mm")
                            .font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(1)
                    }
                    .position(x: geometry.size.width / 2 + 9, y: geometry.size.height / 2 + 8)
                } else {
                    VStack(spacing: 9) {
                        Image(systemName: "doc.viewfinder").font(.system(size: 34, weight: .light)).foregroundStyle(palette.dim)
                        Text("Nenhum documento carregado").font(.system(size: 16, weight: .semibold))
                        Text("Arraste um PDF, ZPL, PNG ou JPEG para cá, ou importe um arquivo.").font(.system(size: 12)).foregroundStyle(palette.muted)
                        surfaceButton(action: importDocument) { Label("Selecionar arquivo…", systemImage: "folder") }
                            .padding(.top, 3)
                    }
                    .multilineTextAlignment(.center)
                    .position(x: geometry.size.width / 2 + 9, y: geometry.size.height / 2)
                }

                if isShowingGrid {
                    rulerHorizontal(widthMM: widthMM, canvasWidth: geometry.size.width)
                        .frame(height: 18).frame(maxHeight: .infinity, alignment: .top)
                    rulerVertical(heightMM: heightMM, canvasHeight: geometry.size.height)
                        .frame(width: 18).frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack {
                    HStack {
                        Spacer()
                        iconButton(isShowingGrid ? "grid" : "square.grid.3x3", help: "Alternar grade") {
                            isShowingGrid.toggle()
                        }
                            .padding(5).background(palette.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        iconButton("minus", help: "Reduzir zoom") {
                            let nextZoom = max(40, zoom - 10)
                            guard nextZoom != zoom else { return }
                            zoom = nextZoom
                        }
                        Text("\(Int(zoom))%").font(.system(size: 11)).monospacedDigit().frame(width: 44)
                        iconButton("plus", help: "Ampliar zoom") {
                            let nextZoom = min(200, zoom + 10)
                            guard nextZoom != zoom else { return }
                            zoom = nextZoom
                        }
                        iconButton("viewfinder", help: "Ajustar à janela") {
                            guard zoom != 100 else { return }
                            zoom = 100
                        }
                    }
                    .padding(4).background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.line, lineWidth: 1))
                    .shadow(color: palette.shadow, radius: 4, x: 0, y: 2)
                }
                .padding(.top, 25).padding(.bottom, 11).padding(.horizontal, 10)
            }
        }
    }

    func canvasSheet(document: PDFDocument, width: CGFloat, height: CGFloat, pointsPerMM: CGFloat) -> some View {
        let placement = profile.wrappedValue.contentPlacement
        return ZStack {
            Color.white
            PDFKitView(document: document, pageIndex: min(currentPage, document.pageCount - 1))
                .id(isDarkTheme)
                .frame(width: width, height: height)
                .offset(placement == nil ? .zero : placementDrag)
            if let placement {
                Rectangle()
                    .strokeBorder(palette.blue.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(width: max(1, placement.widthMM * pointsPerMM), height: max(1, placement.heightMM * pointsPerMM))
                    .position(x: (placement.xMM + placement.widthMM / 2) * pointsPerMM + placementDrag.width,
                              y: (placement.yMM + placement.heightMM / 2) * pointsPerMM + placementDrag.height)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .overlay {
            if placement != nil {
                Color.clear.contentShape(Rectangle())
                    .gesture(placementDragGesture(pointsPerMM: pointsPerMM))
                    .help("Arraste para posicionar o conteúdo na folha")
            }
        }
    }

    func placementDragGesture(pointsPerMM: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .updating($placementDrag) { value, state, _ in state = value.translation }
            .onEnded { value in
                guard pointsPerMM > 0 else { return }
                var updated = profile.wrappedValue
                guard var placement = updated.contentPlacement else { return }
                placement.xMM = min(max(0, effectivePaperWidthMM - placement.widthMM), max(0, placement.xMM + value.translation.width / pointsPerMM))
                placement.yMM = min(max(0, effectivePaperHeightMM - placement.heightMM), max(0, placement.yMM + value.translation.height / pointsPerMM))
                updated.contentPlacement = placement
                profile.wrappedValue = updated
            }
    }

    var canvasGrid: some View {
        Canvas { context, size in
            var path = Path()
            stride(from: 0.0, through: size.width, by: 24).forEach { x in path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)) }
            stride(from: 0.0, through: size.height, by: 24).forEach { y in path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)) }
            context.stroke(path, with: .color(palette.grid), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }

    func dimensionBracket(widthMM: Double, width: Double) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(palette.dim).frame(height: 1).overlay(alignment: .leading) { Rectangle().fill(palette.dim).frame(width: 1, height: 6) }
            Text("\(Int(widthMM)) mm").font(.system(size: 11)).foregroundStyle(palette.muted)
            Rectangle().fill(palette.dim).frame(height: 1).overlay(alignment: .trailing) { Rectangle().fill(palette.dim).frame(width: 1, height: 6) }
        }
        .frame(width: width)
    }

    func rulerHorizontal(widthMM: Double, canvasWidth: Double) -> some View {
        let step = widthMM > 120 ? 20 : 10
        let values = Array(stride(from: 0, through: Int(widthMM), by: step))
        return GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                palette.canvas.opacity(0.93)
                Path { path in
                    for x in stride(from: 18.0, through: proxy.size.width, by: 12) {
                        path.move(to: CGPoint(x: x, y: 13)); path.addLine(to: CGPoint(x: x, y: 18))
                    }
                }.stroke(palette.line, lineWidth: 0.6)
                ForEach(values, id: \.self) { value in
                    Text("\(value)").font(.system(size: 9)).foregroundStyle(palette.dim)
                        .position(x: 18 + (proxy.size.width - 22) * CGFloat(value) / max(1, widthMM), y: 7)
                }
            }
            .overlay(alignment: .bottom) { palette.line.frame(height: 1) }
        }
        .padding(.leading, 18).allowsHitTesting(false)
    }

    func rulerVertical(heightMM: Double, canvasHeight: Double) -> some View {
        let step = heightMM > 80 ? 25 : 10
        let values = Array(stride(from: 0, through: Int(heightMM), by: step))
        return GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                palette.canvas.opacity(0.93)
                Path { path in
                    for y in stride(from: 0.0, through: proxy.size.height, by: 12) {
                        path.move(to: CGPoint(x: 13, y: y)); path.addLine(to: CGPoint(x: 18, y: y))
                    }
                }.stroke(palette.line, lineWidth: 0.6)
                ForEach(values, id: \.self) { value in
                    Text("\(value)").font(.system(size: 9)).foregroundStyle(palette.dim)
                        .position(x: 7, y: 18 + (proxy.size.height - 22) * CGFloat(value) / max(1, heightMM))
                }
            }
            .overlay(alignment: .trailing) { palette.line.frame(width: 1) }
        }
        .padding(.top, 18).allowsHitTesting(false)
    }
}
