//
//  SettingsView.swift
//  WatchAI
//
//  Ajustes: API key (va al Keychain), proveedor de IA y perfil académico.
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var sync: SyncManager
    @AppStorage("academicProfile") private var profile = SystemPrompt.defaultProfile
    @State private var apiKeyDraft = ""
    // Igual que en el Watch: se relee en .onAppear en vez de congelarse
    // en el valor que hubiera al construir la vista.
    @State private var hasSavedKey = false

    var body: some View {
        Form {
            Section {
                Label("Gemini 2.5 Flash (gratis)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.primary)
                Label("Claude — próximamente", systemImage: "circle.dashed")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Proveedor de IA")
            } footer: {
                Text("Claude se activará cuando cargues créditos en console.anthropic.com.")
            }

            Section {
                if hasSavedKey {
                    Label("Hay una key guardada en el Keychain", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                }
                SecureField(hasSavedKey ? "Pegá una key nueva para reemplazarla" : "Pegá tu API key",
                            text: $apiKeyDraft)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Guardar en el Keychain") {
                    let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { return }
                    KeychainStore.save(key, for: KeychainStore.geminiKeyName)
                    sync.sendAPIKey(key)   // viaja sola al Watch
                    apiKeyDraft = ""
                    hasSavedKey = true
                }
                .disabled(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("API key de Gemini")
            } footer: {
                Text("Se guarda cifrada en el Keychain y se envía automáticamente al Watch.")
            }

            Section {
                TextEditor(text: $profile)
                    .frame(minHeight: 120)
            } header: {
                Text("Perfil académico")
            } footer: {
                Text("La IA usa este perfil para calibrar todas sus respuestas a tu nivel y materias. Actualizalo cada semestre.")
            }
        }
        .navigationTitle("Ajustes")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            hasSavedKey = KeychainStore.read(KeychainStore.geminiKeyName) != nil
        }
    }
}

#Preview {
    NavigationStack {
        SettingsView()
            .environmentObject(SyncManager(store: ChatStore()))
    }
}
