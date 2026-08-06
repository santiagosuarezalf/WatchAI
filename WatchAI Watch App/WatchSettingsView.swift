//
//  WatchSettingsView.swift
//  WatchAI Watch App
//
//  Ajuste mínimo del reloj: la API key. (En la Fase 5 llegará sola desde el
//  iPhone por sincronización; esto queda como respaldo.)
//

import SwiftUI

struct WatchSettingsView: View {
    @State private var keyDraft = ""
    // Se relee en .onAppear: la key puede llegar del iPhone después de que
    // SwiftUI construyó esta vista, y el valor inicial de @State no se recalcula.
    @State private var hasKey = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Label(hasKey ? "Key guardada" : "Falta la API key",
                      systemImage: hasKey ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(hasKey ? .green : .orange)

                TextField("API key", text: $keyDraft)
                    .autocorrectionDisabled()   // que no "corrija" la key

                Button("Guardar") {
                    let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { return }
                    KeychainStore.save(key, for: KeychainStore.geminiKeyName)
                    keyDraft = ""
                    hasKey = true
                }
                .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Text("Cuando activemos la sincronización, la key llegará sola desde el iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Ajustes")
        .onAppear {
            hasKey = KeychainStore.read(KeychainStore.geminiKeyName) != nil
        }
    }
}

#Preview {
    NavigationStack {
        WatchSettingsView()
    }
}
