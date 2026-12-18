import SwiftUI
import PDFKit
import UniformTypeIdentifiers

extension MainView {
    func createProfile() {
        guard printers.contains(where: { $0.id == selectedPrinter }) else {
            status = "Selecione uma impressora disponível antes de criar um preset."; statusIsError = true
            return
        }
        let newProfile = PrintProfile(name: "Novo perfil \(printerProfiles.count + 1)", printerID: selectedPrinter)
        profiles.append(newProfile)
        selectedProfileID = newProfile.id
    }

    func beginCreateProfile() {
        guard printers.contains(where: { $0.id == selectedPrinter }) else {
            status = "Selecione uma impressora disponível antes de criar um preset."; statusIsError = true
            return
        }
        newProfileNameDraft = "\(profile.wrappedValue.name) (cópia)"
        newProfileNameError = nil
        isShowingNewProfileSheet = true
    }

    func createNamedProfile() {
        guard printers.contains(where: { $0.id == selectedPrinter }) else {
            newProfileNameError = "Selecione uma impressora disponível antes de criar um preset."
            return
        }
        let name = newProfileNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let activeDrafts = profiles.filter { $0.printerID == selectedPrinter }
        let activeSaved = savedProfiles.filter { $0.printerID == selectedPrinter }
        guard !(activeDrafts + activeSaved).contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            newProfileNameError = "Já existe um preset com esse nome."
            return
        }

        let sourceProfile = profile.wrappedValue
        var created = sourceProfile
        created.id = UUID()
        created.name = name
        created.printerID = selectedPrinter

        var updatedProfiles = profiles
        if let savedSourceProfile = savedProfiles.first(where: { $0.id == sourceProfile.id }),
           let sourceIndex = updatedProfiles.firstIndex(where: { $0.id == sourceProfile.id }) {
            updatedProfiles[sourceIndex] = savedSourceProfile
        }
        updatedProfiles.append(created)

        var persistedProfiles = savedProfiles
        persistedProfiles.append(created)
        do {
            try ProfileStore.standard.save(persistedProfiles)
            profiles = updatedProfiles
            savedProfiles = persistedProfiles
            selectedProfileID = created.id
            isShowingNewProfileSheet = false
            newProfileNameError = nil
            status = "Preset \(name) criado e salvo"; statusIsError = false
        } catch {
            newProfileNameError = "Não foi possível salvar o preset: \(error.localizedDescription)"
        }
    }

    func saveProfiles() {
        let updatedSavedProfiles = savedProfiles.filter { $0.printerID != selectedPrinter } + printerProfiles
        do {
            try ProfileStore.standard.save(updatedSavedProfiles)
            savedProfiles = updatedSavedProfiles
            status = "Presets de \(selectedPrinterName) salvos"; statusIsError = false
        } catch {
            status = "Falha ao salvar perfis: \(error.localizedDescription)"; statusIsError = true
        }
    }

    func discardProfileChanges() {
        let previousSelection = selectedProfileID
        profiles = profiles.filter { $0.printerID != selectedPrinter } + savedPrinterProfiles
        if let previousSelection, printerProfiles.contains(where: { $0.id == previousSelection }) {
            selectedProfileID = previousSelection
        } else {
            selectedProfileID = printerProfiles.first?.id
        }
        editingProfileID = nil
        isProfileNameFocused = false
        status = "Alterações de \(selectedPrinterName) descartadas"; statusIsError = false
    }

    func restoreProfileDefaults() {
        let current = profile.wrappedValue
        profile.wrappedValue = PrintProfile(id: current.id, name: current.name, printerID: selectedPrinter)
        status = "Padrões originais restaurados. Salve para manter as alterações."; statusIsError = false
    }

    func beginProfileRename(_ item: PrintProfile) {
        selectedProfileID = item.id
        editingProfileID = item.id
        profileNameDraft = item.name
        DispatchQueue.main.async { isProfileNameFocused = true }
    }

    func commitProfileRename() {
        guard let id = editingProfileID, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let name = profileNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { profiles[index].name = name }
        editingProfileID = nil
        isProfileNameFocused = false
    }

    func cancelProfileRename() {
        editingProfileID = nil
        isProfileNameFocused = false
    }

    func deleteProfile(_ item: PrintProfile) {
        guard item.printerID == selectedPrinter,
              printerProfiles.count > 1,
              profiles.contains(where: { $0.id == item.id && $0.printerID == selectedPrinter }) else { return }

        let updatedProfiles = profiles.filter { $0.id != item.id }
        let updatedSavedProfiles = savedProfiles.filter { $0.id != item.id }
        do {
            // Deletion is an explicit confirmed action, so persist it immediately
            // without saving any unrelated profile edits that are still drafts.
            try ProfileStore.standard.save(updatedSavedProfiles)
            profiles = updatedProfiles
            savedProfiles = updatedSavedProfiles
            if selectedProfileID == item.id {
                selectedProfileID = updatedProfiles.first(where: { $0.printerID == selectedPrinter })?.id
            }
            if editingProfileID == item.id {
                editingProfileID = nil
                isProfileNameFocused = false
            }
            status = "Preset \(item.name) excluído"; statusIsError = false
        } catch {
            status = "Não foi possível excluir o preset: \(error.localizedDescription)"
            statusIsError = true
        }
    }
}
