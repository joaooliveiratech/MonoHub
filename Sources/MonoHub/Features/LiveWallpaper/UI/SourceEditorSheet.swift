import SwiftUI

struct SourceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existingSource: WallpaperSource?
    let onSave: (WallpaperSource, String?) -> Void

    @State private var name: String = ""
    @State private var kind: WallpaperSourceKind = .monoHubJSON
    @State private var endpointURL: String = ""
    @State private var defaultQuery: String = ""
    @State private var defaultCategory: String = "Nature"
    @State private var isEnabled: Bool = true
    @State private var requiresAPIKey: Bool = false
    @State private var preferredQuality: WallpaperPreferredQuality = .hd1080
    @State private var customHeaderName: String = ""
    @State private var notes: String = ""
    @State private var apiKeyInput: String = ""
    @State private var hasStoredKey: Bool = false

    init(existingSource: WallpaperSource?, onSave: @escaping (WallpaperSource, String?) -> Void) {
        self.existingSource = existingSource
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(existingSource == nil ? localized("Add Wallpaper Source") : localized("Edit Wallpaper Source"))
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(localized("Cancel")) { dismiss() }
            }

            Form {
                TextField(localized("Source Name"), text: $name)
                Picker(localized("Source Type"), selection: $kind) {
                    ForEach(WallpaperSourceKind.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                TextField(localized("Endpoint URL or Local Path"), text: $endpointURL)
                TextField(localized("Default Category"), text: $defaultCategory)

                if kind == .pexelsAPI || kind == .pixabayAPI || kind == .monoHubJSON || kind == .archiveOrg {
                    TextField(localized("Default Search Query"), text: $defaultQuery)
                }

                Picker(localized("Preferred Quality"), selection: $preferredQuality) {
                    ForEach(WallpaperPreferredQuality.allCases) { q in
                        Text(q.label).tag(q)
                    }
                }

                Toggle(localized("Enabled"), isOn: $isEnabled)

                if kind.supportsAPIKey {
                    Toggle(localized("Requires API Key"), isOn: $requiresAPIKey)
                    TextField(localized("Custom Auth Header (optional)"), text: $customHeaderName)
                    SecureField(
                        hasStoredKey ? localized("API Key (saved in Keychain — leave blank to keep)") : localized("API Key (stored in macOS Keychain)"),
                        text: $apiKeyInput
                    )
                }

                TextField(localized("Notes"), text: $notes)
            }
            .formStyle(.grouped)

            HStack {
                if hasStoredKey, let id = existingSource?.id {
                    Button(localized("Clear Keychain Key"), role: .destructive) {
                        WallpaperKeychainStore.deleteAPIKey(forSourceID: id)
                        hasStoredKey = false
                        apiKeyInput = ""
                    }
                }
                Spacer()
                Button(localized("Save Source")) {
                    let source = WallpaperSource(
                        id: existingSource?.id ?? UUID().uuidString,
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        kind: kind,
                        endpointURL: endpointURL.trimmingCharacters(in: .whitespacesAndNewlines),
                        defaultQuery: defaultQuery.trimmingCharacters(in: .whitespacesAndNewlines),
                        defaultCategory: defaultCategory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "General" : defaultCategory,
                        isEnabled: isEnabled,
                        isBuiltIn: existingSource?.isBuiltIn ?? false,
                        requiresAPIKey: requiresAPIKey,
                        preferredQuality: preferredQuality,
                        customHeaderName: customHeaderName.trimmingCharacters(in: .whitespacesAndNewlines),
                        notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    let keyToPersist: String? = apiKeyInput.isEmpty ? nil : apiKeyInput
                    onSave(source, keyToPersist)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 540)
        .onAppear {
            if let existingSource {
                name = existingSource.name
                kind = existingSource.kind
                endpointURL = existingSource.endpointURL
                defaultQuery = existingSource.defaultQuery
                defaultCategory = existingSource.defaultCategory
                isEnabled = existingSource.isEnabled
                requiresAPIKey = existingSource.requiresAPIKey
                preferredQuality = existingSource.preferredQuality
                customHeaderName = existingSource.customHeaderName
                notes = existingSource.notes
                hasStoredKey = WallpaperKeychainStore.hasAPIKey(forSourceID: existingSource.id)
            }
        }
    }
}
