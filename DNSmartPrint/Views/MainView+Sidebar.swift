import SwiftUI
import PDFKit
import UniformTypeIdentifiers

extension MainView {
    var titleBar: some View {
        ZStack {
            palette.sidebar
            Text("DN Smart Print")
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Spacer()
                Button { theme = isDarkTheme ? "light" : "dark" } label: {
                    Image(systemName: isDarkTheme ? "sun.max" : "moon")
                        .font(.system(size: 14, weight: .regular))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(isDarkTheme ? "Usar modo claro" : "Usar modo escuro")
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 38)
        .overlay(alignment: .bottom) { palette.line.frame(height: 1) }
    }

    var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(palette.muted)
                TextField("Buscar no histórico", text: $searchText).textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(palette.dim) }.buttonStyle(.plain)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.line, lineWidth: 1))
            .padding(.bottom, 17)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sidebarSectionTitle("Impressoras") {
                        iconButton("list.bullet.rectangle", help: "Abrir fila de impressão de \(selectedPrinterName)", disabled: !printers.contains(where: { $0.id == selectedPrinter })) { openSelectedPrinterQueue() }
                        iconButton("arrow.clockwise", help: "Atualizar impressoras") { discoverPrinters() }
                    }
                    VStack(spacing: 2) {
                        if printers.isEmpty {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Buscando impressoras…").foregroundStyle(palette.muted) }
                                .font(.system(size: 12)).padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(height: 36)
                        } else {
                            ForEach(printers) { printer in
                                let selected = printer.id == selectedPrinter
                                Button {
                                    selectPrinter(printer.id)
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: "printer").font(.system(size: 15)).foregroundStyle(selected ? palette.selected : palette.muted).frame(width: 18)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(printer.displayName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                            if selected { Text("Disponível").font(.system(size: 11)).foregroundStyle(palette.selected) }
                                        }
                                        Spacer(minLength: 2)
                                        if selected { Circle().fill(palette.green).frame(width: 7, height: 7) }
                                    }
                                    .padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: selected ? 50 : 38)
                                    .background(selected ? palette.select : .clear, in: RoundedRectangle(cornerRadius: 7))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(printer.isDefault ? "Impressora padrão do macOS" : printer.displayName)
                            }
                        }

                    }

                    sidebarDivider
                    sidebarSectionTitle("Perfis de impressão") {
                        iconButton("plus", help: "Novo perfil para \(selectedPrinterName)", disabled: !printers.contains(where: { $0.id == selectedPrinter })) { createProfile() }
                    }
                    Text("Para \(selectedPrinterName)")
                        .font(.system(size: 10.5)).foregroundStyle(palette.dim).lineLimit(1)
                        .padding(.horizontal, 8).padding(.top, -9)
                    VStack(spacing: 3) {
                        ForEach(printerProfiles) { item in profileRow(item) }
                    }

                    sidebarDivider
                    sidebarSectionTitle("Histórico") {
                        iconButton("trash", help: "Limpar histórico", disabled: history.isEmpty) { history = []; try? PrintHistoryStore.standard.save(history) }
                    }
                    if !filteredHistory.isEmpty {
                        Text("HOJE").font(.system(size: 10, weight: .semibold)).tracking(0.7).foregroundStyle(palette.dim).padding(.horizontal, 8).padding(.top, 1)
                        VStack(spacing: 2) {
                            ForEach(filteredHistory.prefix(30)) { job in
                                Button { selectedHistoryJob = job } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "doc.text").font(.system(size: 14)).foregroundStyle(palette.muted).frame(width: 17)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(job.documentName).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                                            Text("\(job.createdAt.formatted(date: .omitted, time: .shortened)) · \(job.copies) cópia(s)")
                                                .font(.system(size: 10.5)).foregroundStyle(palette.muted).lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 7).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Ver detalhes e reimprimir")
                            }
                        }
                    } else {
                        Text(searchText.isEmpty ? "Nenhuma impressão registrada" : "Nenhum registro")
                            .font(.system(size: 11)).foregroundStyle(palette.dim).padding(.horizontal, 8).padding(.vertical, 8)
                    }
                    Button { if let last = history.first { reprint(last) } } label: {
                        Label("Repetir última impressão", systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain).foregroundStyle(history.isEmpty ? palette.dim : palette.muted).disabled(history.isEmpty)
                }
                .padding(.horizontal, 1).padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)

            palette.line.frame(height: 1)
            HStack {
                Button { isShowingPreferences = true } label: {
                    Label("Preferências", systemImage: "gearshape")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(palette.muted)
                }.buttonStyle(.plain)
                Spacer()
                Text("v1.0").font(.system(size: 10)).foregroundStyle(palette.dim)
            }
            .padding(.horizontal, 8).padding(.vertical, 10)
        }
        .padding(.horizontal, 10).padding(.top, 13)
        .background(palette.sidebar)
    }

    func profileRow(_ item: PrintProfile) -> some View {
        let selected = item.id == selectedProfileID
        return HStack(spacing: 4) {
            Group {
                if editingProfileID == item.id {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(palette.accent)
                        TextField("Nome do perfil", text: $profileNameDraft)
                            .textFieldStyle(.plain).focused($isProfileNameFocused)
                            .onSubmit(commitProfileRename).onExitCommand(perform: cancelProfileRename)
                            .onChange(of: isProfileNameFocused) { focused in if !focused, editingProfileID == item.id { commitProfileRename() } }
                    }.padding(.horizontal, 9).frame(minHeight: 50)
                } else {
                    Button {
                        guard selectedProfileID != item.id else { return }
                        selectedProfileID = item.id
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "slider.horizontal.3").font(.system(size: 15)).foregroundStyle(selected ? palette.accent : palette.muted).frame(width: 18)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text("\(Int(item.labelWidthMM)) × \(Int(item.paperHeightMM)) mm · \(item.columns) \(item.columns == 1 ? "coluna" : "colunas")")
                                    .font(.system(size: 10.5)).foregroundStyle(palette.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if selected { Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.selected) }
                        }
                        .padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 52)
                        .background(selected ? palette.surface : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(alignment: .leading) { if selected { RoundedRectangle(cornerRadius: 2).fill(palette.accent).frame(width: 2).padding(.vertical, 3) } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { beginProfileRename(item) })
                    .help("Clique duas vezes para renomear")
                }
            }
            if hoveredProfileID == item.id || selected {
                iconButton("trash", help: "Excluir perfil", disabled: printerProfiles.count <= 1) { profilePendingDeletion = item }
                    .accessibilityLabel("Excluir perfil \(item.name)")
            }
        }
        .onHover { hoveredProfileID = $0 ? item.id : (hoveredProfileID == item.id ? nil : hoveredProfileID) }
    }

    var sidebarDivider: some View {
        palette.line.frame(height: 1).padding(.horizontal, 4).padding(.vertical, 1)
    }

    func sidebarSectionTitle<Actions: View>(_ title: String, @ViewBuilder actions: () -> Actions) -> some View {
        HStack {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(palette.muted)
            Spacer(minLength: 2)
            actions()
        }
        .padding(.horizontal, 4)
    }

    func iconButton(_ symbol: String, help: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.muted).frame(width: 25, height: 25)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).disabled(disabled).opacity(disabled ? 0.45 : 1)
    }

    func openSelectedPrinterQueue() {
        let service = cups
        let printerID = selectedPrinter
        status = "Abrindo fila de impressão de \(selectedPrinterName)…"
        statusIsError = false
        Task.detached(priority: .userInitiated) {
            do {
                let result = try service.openPrintQueue(for: printerID)
                await MainActor.run {
                    guard selectedPrinter == printerID else { return }
                    switch result {
                    case .nativeQueue:
                        status = "Fila de impressão aberta · \(selectedPrinterName)"
                    case .printerSettings:
                        status = "Configurações de impressoras abertas. Selecione \(selectedPrinterName) e abra a fila."
                    }
                    statusIsError = false
                }
            } catch {
                await MainActor.run {
                    guard selectedPrinter == printerID else { return }
                    status = "Não foi possível abrir a fila de impressão: \(error.localizedDescription)"
                    statusIsError = true
                }
            }
        }
    }
}
