import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

extension MainView {
    var inspector: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Configurações").font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 4)
                if hasUnsavedProfileChanges {
                    iconButton("arrow.uturn.backward", help: "Descartar alterações não salvas") {
                        isShowingDiscardConfirmation = true
                    }
                }
                iconButton("arrow.clockwise", help: "Restaurar os padrões originais desta predefinição") { restoreProfileDefaults() }
                HStack(spacing: 0) {
                    Button { isShowingSaveConfirmation = true } label: {
                        Label("Salvar", systemImage: "square.and.arrow.down")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.leading, 11).padding(.trailing, 9).padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasUnsavedProfileChanges)
                    .opacity(hasUnsavedProfileChanges ? 1 : 0.55)
                    Rectangle().fill(Color.white.opacity(0.24)).frame(width: 1, height: 18)
                    Menu {
                        Button("Salvar como novo preset…", systemImage: "plus") { beginCreateProfile() }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 30, height: 36)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .buttonStyle(.plain)
                    .help("Criar um novo preset com as configurações atuais")
                }
                .foregroundStyle(Color.white)
                .background(palette.blue, in: RoundedRectangle(cornerRadius: 6))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .help(hasUnsavedProfileChanges ? "Salvar alterações de \(selectedPrinterName) (será pedida confirmação)" : (hasUnsavedChangesForOtherPrinters ? "Selecione a impressora com alterações pendentes para salvá-las" : "Criar um novo preset pelo menu"))
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .overlay(alignment: .bottom) { palette.line.frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    paperSettings
                    inspectorDivider
                    layoutSettings
                    inspectorDivider
                    printerSettings
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)

            printDock
        }
        .background(palette.panel)
    }

    var paperSettings: some View {
        VStack(alignment: .leading, spacing: 9) {
            inspectorSectionTitle("Papel")
            if isLabelPrinter {
                HStack(spacing: 8) {
                    dimensionField("Largura da etiqueta", value: profile.labelWidthMM)
                    dimensionField("Altura", value: profile.paperHeightMM)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Stepper(value: profile.columns, in: 1...4) {
                        Text("Colunas: \(profile.wrappedValue.columns)").font(.system(size: 11)).foregroundStyle(palette.muted)
                    }
                    .controlSize(.small)
                    Stepper(value: profile.columnGapMM, in: 0...20, step: 0.5) {
                        Text("Espaço: \(formatted(profile.wrappedValue.columnGapMM)) mm").font(.system(size: 11)).foregroundStyle(palette.muted)
                    }
                    .controlSize(.small)
                }
                Text("Rolo: \(Int(profile.wrappedValue.paperWidthMM)) × \(Int(profile.wrappedValue.paperHeightMM)) mm · etiqueta: \(Int(profile.wrappedValue.labelWidthMM)) × \(Int(profile.wrappedValue.paperHeightMM)) mm")
                    .font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(2)
            } else {
                if let mediaOption = sheetMediaOption, !mediaOption.values.isEmpty {
                    Picker("Formato do papel", selection: sheetMediaBinding(for: mediaOption)) {
                        ForEach(mediaOption.values.indices, id: \.self) { index in
                            let value = mediaOption.values[index]
                            Text(paperFormatOptionTitle(value, in: mediaOption, at: index)).tag(value)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 11))
                    .help("Os formatos disponíveis vêm do driver da impressora.")
                } else {
                    Picker("Formato do papel", selection: commonSheetMediaBinding) {
                        ForEach(PaperMediaFormat.standardSheetFormats, id: \.cupsValue) { format in
                            Text("\(format.title) · \(Int(format.widthMM.rounded())) × \(Int(format.heightMM.rounded())) mm")
                                .tag(format.cupsValue ?? "")
                        }
                        if customSheetFormatForPDF {
                            Text("Tamanho original do PDF · Personalizado")
                                .tag("__pdf_custom")
                        }
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 11))
                    .help("Formatos padrão enviados ao CUPS. O driver pode limitar os tamanhos aceitos.")
                }
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                    Text("\(selectedSheetFormat.title) · \(Int(effectivePaperWidthMM.rounded())) × \(Int(effectivePaperHeightMM.rounded())) mm")
                        .lineLimit(2)
                }
                .font(.system(size: 11)).foregroundStyle(palette.muted)
                if sheetMediaOption == nil {
                    Text("O driver não publicou os tamanhos aceitos. Os formatos padrão são enviados ao CUPS; um tamanho personalizado segue o tamanho do PDF.")
                        .font(.system(size: 10)).foregroundStyle(palette.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let zplPaperWidthMM, let zplPaperHeightMM {
                Label("Documento: \(Int(zplPaperWidthMM)) × \(Int(zplPaperHeightMM)) mm", systemImage: "info.circle")
                    .font(.system(size: 10.5)).foregroundStyle(palette.muted).lineLimit(2)
            }
        }
        .padding(.bottom, 13)
    }

    func dimensionField(_ title: String, value: Binding<Double>, stepperRange: ClosedRange<Double>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(palette.muted)
            HStack(spacing: 3) {
                TextField(title, value: value, format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.plain).font(.system(size: 13)).monospacedDigit()
                    .frame(minWidth: 32).accessibilityLabel(title)
                Text("mm").font(.system(size: 11)).foregroundStyle(palette.dim)
                if let stepperRange {
                    Stepper(value: value, in: stepperRange, step: 0.5) { EmptyView() }
                        .labelsHidden().controlSize(.small).fixedSize()
                        .accessibilityLabel("Ajustar \(title)")
                        .help("Aumentar ou diminuir 0,5 mm")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))
        }
    }

    func sheetMediaBinding(for option: PrinterOption) -> Binding<String> {
        Binding(
            get: { selectedSheetMediaValue ?? "" },
            set: { value in
                var updated = profile.wrappedValue
                updated.driverOptions[option.name] = value
                profile.wrappedValue = updated
                customSheetFormatForPDF = false
            }
        )
    }

    var commonSheetMediaBinding: Binding<String> {
        Binding(
            get: { customSheetFormatForPDF ? "__pdf_custom" : (selectedSheetMediaValue ?? "iso_a4_210x297mm") },
            set: { value in
                var updated = profile.wrappedValue
                if value == "__pdf_custom" {
                    updated.driverOptions.removeValue(forKey: "media")
                    customSheetFormatForPDF = true
                } else {
                    updated.driverOptions["media"] = value
                    customSheetFormatForPDF = false
                }
                profile.wrappedValue = updated
            }
        )
    }

    var layoutSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            inspectorSectionTitle("Layout")
            Toggle("Posicionar livremente", isOn: Binding(get: { profile.wrappedValue.contentPlacement != nil }, set: { enabled in
                var updated = profile.wrappedValue
                updated.contentPlacement = enabled ? initialContentPlacement() : nil
                profile.wrappedValue = updated
            }))
            .toggleStyle(.switch).controlSize(.small)

            if profile.wrappedValue.contentPlacement != nil {
                if !isLabelPrinter {
                    Toggle("Papel na horizontal", isOn: Binding(get: { profile.wrappedValue.paperLandscape ?? false }, set: { value in
                        var updated = profile.wrappedValue
                        updated.paperLandscape = value
                        profile.wrappedValue = updated
                    }))
                    .toggleStyle(.switch).controlSize(.small)
                }
                Text("Arraste na folha ou informe a posição a partir do canto superior esquerdo. Largura e altura são ajustadas juntas para manter a proporção do conteúdo.")
                    .font(.system(size: 10)).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    dimensionField("Largura", value: placementDimensionBinding(width: true), stepperRange: 1...1000)
                    dimensionField("Altura", value: placementDimensionBinding(width: false), stepperRange: 1...1000)
                }
                HStack(spacing: 8) {
                    dimensionField("Da esquerda", value: placementBinding(\.xMM), stepperRange: -1000...1000)
                    dimensionField("Do topo", value: placementBinding(\.yMM), stepperRange: -1000...1000)
                }
                Menu {
                    Button("Canto superior esquerdo") { alignPlacement(right: false, bottom: false) }
                    Button("Canto superior direito") { alignPlacement(right: true, bottom: false) }
                    Button("Canto inferior esquerdo") { alignPlacement(right: false, bottom: true) }
                    Button("Canto inferior direito") { alignPlacement(right: true, bottom: true) }
                } label: {
                    Label("Posição rápida", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .font(.system(size: 11))
                Button("Centralizar na folha") {
                    var updated = profile.wrappedValue
                    if var placement = updated.contentPlacement {
                        placement.xMM = (effectivePaperWidthMM - placement.widthMM) / 2
                        placement.yMM = (effectivePaperHeightMM - placement.heightMM) / 2
                        updated.contentPlacement = placement
                        profile.wrappedValue = updated
                    }
                }
                .font(.system(size: 11))
            } else {
            Picker("Dimensionamento", selection: Binding(get: { profile.wrappedValue.layoutMode ?? .fit }, set: { mode in
                var updated = profile.wrappedValue
                updated.layoutMode = mode
                profile.wrappedValue = updated
            })) {
                ForEach(PrintScaleMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
            }
            .pickerStyle(.menu)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))
            }

            sliderControl("Escala", value: profile.scale, range: 50...150, step: 1, unit: "%", snapTo: 100, snapTolerance: 2.5, hapticInterval: 10)
            if profile.wrappedValue.contentPlacement == nil {
            sliderControl("Deslocamento horizontal", value: profile.layoutOffsetXMM, range: -10...10, step: 0.5, unit: "mm", snapTo: 0, snapTolerance: 0.75, hapticInterval: 2)
            sliderControl("Deslocamento vertical", value: profile.layoutOffsetYMM, range: -10...10, step: 0.5, unit: "mm", snapTo: 0, snapTolerance: 0.75, hapticInterval: 2)
            }

            HStack {
                Text("Rotação").font(.system(size: 12)).foregroundStyle(palette.muted)
                Spacer()
                Text("\(profile.wrappedValue.manualRotation)°").font(.system(size: 11)).foregroundStyle(palette.muted).monospacedDigit()
            }
            HStack(spacing: 2) {
                ForEach([0, 90, 180, 270] as [Int], id: \.self) { degrees in
                    let isSelected = profile.wrappedValue.manualRotation == degrees
                    let weight: Font.Weight = isSelected ? .semibold : .regular
                    Button {
                        guard profile.wrappedValue.manualRotation != degrees else { return }
                        profile.manualRotation.wrappedValue = degrees
                    } label: {
                        Text("\(degrees)°").font(.system(size: 11, weight: weight))
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                            .background(isSelected ? palette.hover : .clear, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain).foregroundStyle(isSelected ? palette.text : palette.muted)
                }
            }
            .padding(2).background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.line, lineWidth: 1))

            if profile.wrappedValue.contentPlacement == nil {
            Toggle(isOn: profile.centerContent) {
                Text("Centralizar conteúdo").font(.system(size: 12)).foregroundStyle(palette.muted)
            }
            .toggleStyle(.switch).controlSize(.small)
            }
        }
        .padding(.vertical, 13)
    }

    func initialContentPlacement() -> ContentPlacement {
        let paperWidth = max(1, effectivePaperWidthMM)
        let paperHeight = max(1, effectivePaperHeightMM)
        let source = pdfURL.flatMap { PDFLayoutService.pageSizeMM(at: $0, pageIndex: currentPage) }
        let ratio = source.map { $0.width / max(1, $0.height) } ?? (2.0 / 3.0)
        let width = min(paperWidth, imageSourceURL == nil ? (source?.width ?? 100) : 100, paperHeight * ratio)
        let height = width / max(0.01, ratio)
        return ContentPlacement(widthMM: width, heightMM: height, xMM: (paperWidth - width) / 2, yMM: (paperHeight - height) / 2)
    }

    func alignPlacement(right: Bool, bottom: Bool) {
        var updated = profile.wrappedValue
        guard var placement = updated.contentPlacement else { return }
        placement.xMM = right ? max(0, effectivePaperWidthMM - placement.widthMM) : 0
        placement.yMM = bottom ? max(0, effectivePaperHeightMM - placement.heightMM) : 0
        updated.contentPlacement = placement
        profile.wrappedValue = updated
    }

    func placementDimensionBinding(width: Bool) -> Binding<Double> {
        Binding(get: {
            guard let placement = profile.wrappedValue.contentPlacement else { return 0 }
            return width ? placement.widthMM : placement.heightMM
        }, set: { value in
            guard value.isFinite, (1...1000).contains(value) else { return }
            var updated = profile.wrappedValue
            guard var placement = updated.contentPlacement else { return }
            let source = pdfURL.flatMap { PDFLayoutService.pageSizeMM(at: $0, pageIndex: currentPage) }
            let quarterTurn = updated.manualRotation % 180 != 0
            let sourceRatio = source.flatMap { size -> Double? in
                guard size.width > 0, size.height > 0 else { return nil }
                return quarterTurn ? size.height / size.width : size.width / size.height
            }
            let ratio = sourceRatio ?? (placement.widthMM / max(1, placement.heightMM))
            guard ratio.isFinite, ratio > 0 else { return }
            if width {
                placement.widthMM = value
                placement.heightMM = value / ratio
            } else {
                placement.heightMM = value
                placement.widthMM = value * ratio
            }
            updated.contentPlacement = placement
            profile.wrappedValue = updated
        })
    }

    func placementBinding(_ keyPath: WritableKeyPath<ContentPlacement, Double>, dimension: Bool = false) -> Binding<Double> {
        Binding(get: { profile.wrappedValue.contentPlacement?[keyPath: keyPath] ?? 0 }, set: { value in
            guard value.isFinite, !dimension || value >= 1 else { return }
            var updated = profile.wrappedValue
            guard var placement = updated.contentPlacement else { return }
            placement[keyPath: keyPath] = value
            updated.contentPlacement = placement
            profile.wrappedValue = updated
        })
    }

    var printerSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            inspectorSectionTitle("Impressora")
            if !isLabelPrinter {
                Text("O driver não publicou controles de densidade ou velocidade.")
                    .font(.system(size: 10)).foregroundStyle(palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            if isLabelPrinter {
                if let density = options.first(where: { $0.name == "OP_PrintDensity" }) {
                    optionSlider(density, value: profile.density, fallback: 1...15)
                }
                if let speed = options.first(where: { $0.name == "OP_PrintSpeed" }) {
                    optionSlider(speed, value: profile.speed, fallback: 1...12)
                }
            }

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isShowingAdvancedDriver.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isShowingAdvancedDriver ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Opções avançadas do driver")
                        .font(.system(size: 12))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(palette.muted)
                .contentShape(Rectangle())
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isShowingAdvancedDriver ? "Expandido" : "Recolhido")
            .accessibilityHint("Mostra ou oculta as opções avançadas da impressora.")
            .padding(.top, 3)

            if isShowingAdvancedDriver {
                VStack(spacing: 7) {
                    if let gap = options.first(where: { $0.name == "OP_LabelGAP" }) { optionPicker(gap, selected: profile.gap) }
                    ForEach(options.filter { !["OP_PrintDensity", "OP_PrintSpeed", "OP_LabelGAP", "PageSize"].contains($0.name) }) { option in
                        if !option.values.isEmpty { dynamicOptionPicker(option) }
                    }
                    Text("\(options.count) opções descobertas no driver").font(.system(size: 10)).foregroundStyle(palette.muted).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 13)
    }

    var inspectorDivider: some View {
        palette.line.frame(height: 1).padding(.vertical, 1)
    }

    func inspectorSectionTitle(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(palette.muted)
    }

    func sliderControl(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String, snapTo neutralValue: Double? = nil, snapTolerance: Double = 0, hapticInterval: Double = 0) -> some View {
        basicSliderControl(label, value: value, range: range, step: step, unit: unit, snapTo: neutralValue, snapTolerance: snapTolerance, hapticInterval: hapticInterval)
    }

    func basicSliderControl(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double = 1, unit: String, valueLabel: String? = nil, snapTo neutralValue: Double? = nil, snapTolerance: Double = 0, hapticInterval: Double = 0) -> some View {
        let sliderValue = Binding<Double>(get: { value.wrappedValue }, set: { proposedValue in
            if let neutralValue, abs(proposedValue - neutralValue) <= snapTolerance {
                guard value.wrappedValue != neutralValue else { return }
                value.wrappedValue = neutralValue
                let milestone = Int(((neutralValue - range.lowerBound) / max(hapticInterval, step)).rounded(.down))
                sliderHapticMilestones[label] = milestone
                performSliderHaptic(for: label, pattern: .alignment)
            } else {
                if hapticInterval > 0 {
                    let previousMilestone = sliderHapticMilestones[label]
                        ?? Int(((value.wrappedValue - range.lowerBound) / hapticInterval).rounded(.down))
                    let milestone = Int(((proposedValue - range.lowerBound) / hapticInterval).rounded(.down))
                    if previousMilestone != milestone {
                        performSliderHaptic(for: label, pattern: .generic)
                    }
                    sliderHapticMilestones[label] = milestone
                }
                value.wrappedValue = proposedValue
            }
        })
        return VStack(spacing: 2) {
            HStack(spacing: 5) {
                Text(label).font(.system(size: 12)).foregroundStyle(palette.muted).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 3)
                Text(valueLabel ?? "\(formatted(value.wrappedValue)) \(unit)").font(.system(size: 11)).foregroundStyle(palette.muted).monospacedDigit().lineLimit(1)
            }
            Slider(value: sliderValue, in: range, step: step).controlSize(.small).tint(palette.accent)
        }
    }

    func performSliderHaptic(for slider: String, pattern: NSHapticFeedbackManager.FeedbackPattern) {
        let now = ProcessInfo.processInfo.systemUptime
        if let lastTime = sliderHapticLastTimes[slider], now - lastTime < 0.09 { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
        sliderHapticLastTimes[slider] = now
    }

    func optionSlider(_ option: PrinterOption, value: Binding<Int>, fallback: ClosedRange<Int>) -> some View {
        let values = option.values.compactMap(Int.init).sorted()
        let choices = values.isEmpty ? Array(fallback) : values
        let current = value.wrappedValue
        let currentIndex = choices.firstIndex(of: current) ?? choices.enumerated().min(by: { abs($0.element - current) < abs($1.element - current) })?.offset ?? 0
        let position = Binding<Double>(get: { Double(currentIndex) }, set: { index in
            guard !choices.isEmpty else { return }
            value.wrappedValue = choices[min(choices.count - 1, max(0, Int(index.rounded())))]
        })
        let displayedValue = choices.isEmpty ? current : choices[currentIndex]
        return basicSliderControl(
            friendlyOptionName(option),
            value: position,
            range: 0...Double(max(1, choices.count - 1)),
            unit: "",
            valueLabel: "\(displayedValue) / \(choices.last ?? fallback.upperBound)",
            hapticInterval: 3
        )
            .help("Opção CUPS \(option.name); as escolhas seguem os valores publicados pelo driver.")
    }

    func formatted(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    var printDock: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Cópias").font(.system(size: 12)).foregroundStyle(palette.muted)
                Spacer()
                Stepper(value: $copies, in: 1...999) {
                    Text("\(copies)").font(.system(size: 12)).monospacedDigit().frame(width: 48, alignment: .trailing)
                }
                .controlSize(.small)
                .accessibilityLabel("Número de cópias")
            }
            if documentPageCount > 1 {
                HStack {
                    Text("Páginas").font(.system(size: 12)).foregroundStyle(palette.muted)
                    Spacer()
                    Picker("Páginas", selection: $pageSelectionMode) {
                        Text("Todas").tag("all")
                        Text("Personalizadas").tag("custom")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                }
                if pageSelectionMode == "custom" {
                    TextField("Ex.: 1-5, 8, 11-13", text: $pageRangeInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    if isPageSelectionValid {
                        Text("\(selectedPageCount) de \(documentPageCount) páginas selecionadas")
                            .font(.system(size: 10)).foregroundStyle(palette.muted)
                    } else {
                        Text("Informe páginas entre 1 e \(documentPageCount), separadas por vírgula.")
                            .font(.system(size: 10)).foregroundStyle(palette.red)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(printItemTitle)
                    .font(.system(size: 19, weight: .bold)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text("\(copies * selectedPageCount) \(copies * selectedPageCount == 1 ? "página" : "páginas")")
                    .font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(1)
            }
            VStack(spacing: 6) {
                surfaceButton(fullWidth: true, action: { printDocument(test: true) }) {
                    Label("Imprimir teste", systemImage: "testtube.2")
                }
                .disabled(pdfURL == nil || !printers.contains(where: { $0.id == selectedPrinter }) || !isPageSelectionValid)
                surfaceButton(primary: true, fullWidth: true, action: { printDocument(test: false) }) {
                    Label("Imprimir \(printItemTitle)", systemImage: "printer")
                }
                .disabled(pdfURL == nil || !printers.contains(where: { $0.id == selectedPrinter }) || !isPageSelectionValid)
            }
            HStack(spacing: 5) {
                Image(systemName: hasAnyUnsavedProfileChanges ? "circle.fill" : "checkmark")
                    .font(.system(size: hasAnyUnsavedProfileChanges ? 6 : 9, weight: .semibold))
                Text(profileSaveStatusText)
                    .font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(hasAnyUnsavedProfileChanges ? palette.accent : palette.dim).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 11)
        .background(palette.panel)
        .overlay(alignment: .top) { palette.line.frame(height: 1) }
    }

    var newProfileSheet: some View {
        return VStack(alignment: .leading, spacing: 14) {
            Text("Salvar como novo preset").font(.system(size: 17, weight: .semibold))
            Text("O novo preset será criado com as configurações atuais.")
                .font(.system(size: 12)).foregroundStyle(palette.muted)
            TextField("Nome do preset", text: $newProfileNameDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit(createNamedProfile)
            if let newProfileNameError {
                Text(newProfileNameError).font(.system(size: 11)).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                surfaceButton(action: { isShowingNewProfileSheet = false }) { Text("Cancelar") }
                surfaceButton(primary: true, action: createNamedProfile) { Text("Criar preset") }
                    .disabled(newProfileNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22).frame(width: 380)
        .background(palette.panel)
        .preferredColorScheme(isDarkTheme ? .dark : .light)
    }

    var preferencesSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Preferências").font(.system(size: 18, weight: .semibold)); Spacer(); iconButton("xmark", help: "Fechar") { isShowingPreferences = false } }
            Toggle("Exibir grade no canvas", isOn: $isShowingGrid).toggleStyle(.switch)
            Toggle("Modo escuro", isOn: Binding(get: { isDarkTheme }, set: { theme = $0 ? "dark" : "light" })).toggleStyle(.switch)
            Toggle("Verificar atualizações automaticamente", isOn: Binding(
                get: { UserDefaults.standard.bool(forKey: "automaticUpdateChecks") },
                set: { UserDefaults.standard.set($0, forKey: "automaticUpdateChecks") }
            )).toggleStyle(.switch)
            Text("A verificação automática ocorre no máximo uma vez por dia.").font(.system(size: 11)).foregroundStyle(palette.muted)
            HStack { Spacer(); surfaceButton(action: { isShowingPreferences = false }) { Text("Concluir") } }
        }
        .padding(22).frame(width: 360)
        .background(palette.panel)
        .preferredColorScheme(isDarkTheme ? .dark : .light)
    }

    func surfaceButton<Label: View>(primary: Bool = false, fullWidth: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) { label().font(.system(size: 12, weight: .medium)).frame(maxWidth: fullWidth ? .infinity : nil).padding(.horizontal, 10).padding(.vertical, primary ? 9 : 7) }
            .buttonStyle(.plain)
            .foregroundStyle(primary ? Color.white : palette.text)
            .background(primary ? palette.blue : palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(primary ? .clear : palette.line, lineWidth: 1))
            .opacity(primary ? 1 : 1)
    }

    private func optionPicker(_ option: PrinterOption, selected value: Binding<Int>) -> some View {
        HStack(spacing: 8) {
            Text(friendlyOptionName(option))
                .font(.system(size: 11))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Picker("", selection: value) {
                ForEach(option.values, id: \.self) { Text(friendlyOptionValue($0, for: option)).tag(Int($0) ?? 0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Nome CUPS: \(option.name). Os valores são enviados ao driver sem alteração.")
    }

    func dynamicOptionPicker(_ option: PrinterOption) -> some View {
        let selection = Binding<String>(get: { profile.wrappedValue.driverOptions[option.name] ?? option.defaultValue ?? option.values.first ?? "" }, set: { profile.wrappedValue.driverOptions[option.name] = $0 })
        return AnyView(HStack(spacing: 8) {
            Text(friendlyOptionName(option))
                .font(.system(size: 11))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Picker("", selection: selection) {
                ForEach(option.values, id: \.self) { Text(friendlyOptionValue($0, for: option)).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Nome CUPS: \(option.name). Os valores são enviados ao driver sem alteração."))
    }

    func friendlyOptionName(_ option: PrinterOption) -> String {
        if let label = option.displayName, !label.isEmpty, label != option.name {
            return translatedDriverLabel(label)
        }
        return friendlyOptionName(option.name)
    }

    func friendlyOptionName(_ name: String) -> String {
        let known: [String: String] = [
            "OP_PrintDensity": "Densidade de impressão",
            "OP_PrintSpeed": "Velocidade de impressão",
            "OP_LabelGAP": "Espaçamento entre etiquetas (driver)",
            "ColorModel": "Modo de cor",
            "Resolution": "Resolução",
            "OP_PaperSel": "Seleção de papel (driver)",
            "OP_AfterDo": "Ação após impressão (driver)",
            "OP_CutPage": "Corte de papel (driver)",
            "OP_OFFSet": "Compensação do driver",
            "OP_Rotate": "Rotação do driver",
            "OP_Mirror": "Espelhar impressão (driver)",
            "OP_ReversePhase": "Inversão de fase (driver)",
            "OP_HorizontalOffset": "Deslocamento horizontal (driver)",
            "OP_VerticalOffset": "Deslocamento vertical (driver)",
            "PageSize": "Tamanho do papel"
        ]
        if let label = known[name] { return label }
        let withoutPrefix = name.hasPrefix("OP_") ? String(name.dropFirst(3)) : name
        let separated = withoutPrefix.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return separated.prefix(1).uppercased() + separated.dropFirst()
    }

    func translatedDriverLabel(_ label: String) -> String {
        let key = label.lowercased().filter { $0.isLetter || $0.isNumber }
        let translations: [String: String] = [
            "pagesetup": "Configuração da página", "papersize": "Tamanho do papel",
            "mediatype": "Tipo de papel", "printquality": "Qualidade de impressão",
            "quality": "Qualidade de impressão", "resolution": "Resolução",
            "colorsettings": "Configurações de cor", "colormode": "Modo de cor",
            "inputslot": "Origem do papel", "papersource": "Origem do papel",
            "ink": "Tinta", "inktype": "Tipo de tinta", "duplex": "Impressão frente e verso",
            "copies": "Cópias", "orientation": "Orientação"
        ]
        return translations[key] ?? label
    }

    func paperFormatOptionTitle(_ value: String, in option: PrinterOption, at index: Int) -> String {
        if let format = PaperMediaFormat.resolve(value) {
            let base = "\(format.title) · \(Int(format.widthMM.rounded())) × \(Int(format.heightMM.rounded())) mm"
            let previousEquivalent = option.values[..<index].contains { previous in
                guard let prior = PaperMediaFormat.resolve(previous) else { return false }
                return abs(prior.widthMM - format.widthMM) < 0.5 && abs(prior.heightMM - format.heightMM) < 0.5 && prior.title == format.title
            }
            let occurrence = option.values[..<index].filter { previous in
                guard let prior = PaperMediaFormat.resolve(previous) else { return false }
                return abs(prior.widthMM - format.widthMM) < 0.5 && abs(prior.heightMM - format.heightMM) < 0.5 && prior.title == format.title
            }.count
            return previousEquivalent ? "\(base) · alternativa \(occurrence + 1)" : base
        }
        let normalized = value.lowercased().filter { $0.isLetter || $0.isNumber }
        if normalized == "customwidthxheight" { return "Tamanho personalizado (definido pelo perfil)" }
        return friendlyOptionValue(value, for: option)
    }

    func friendlyOptionValue(_ value: String, for option: PrinterOption) -> String {
        let name = option.name
        let normalizedName = "\(name) \(option.displayName ?? "")".lowercased().filter { $0.isLetter || $0.isNumber }
        if normalizedName.contains("mediatype") {
            let known: [String: String] = [
                "stationery": "Papel comum",
                "photographicglossy": "Papel fotográfico brilhante",
                "stationeryinkjet": "Papel comum para jato de tinta",
                "combrotherbp71": "Papel fotográfico Brother BP71",
                "any": "Automático (qualquer tipo)"
            ]
            let normalizedValue = value.lowercased().filter { $0.isLetter || $0.isNumber }
            if let label = known[normalizedValue] { return label }
        }
        if name == "ColorModel", value.caseInsensitiveCompare("Gray") == .orderedSame { return "Tons de cinza" }
        if name == "Resolution", value.lowercased().hasSuffix("dpi") {
            return String(value.dropLast(3)) + " dpi"
        }
        return value
    }
}
