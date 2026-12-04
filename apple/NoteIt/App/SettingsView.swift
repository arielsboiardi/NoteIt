#if os(macOS)
import SwiftUI

/// NoteIt → Settings… (⌘,)
struct SettingsView: View {
    @AppStorage(ReadingSettings.handSelectsTextKey) private var handSelectsText = true
    @AppStorage(ReadingSettings.autosaveKey) private var autosave = false

    var body: some View {
        Form {
            Section("Saving") {
                Toggle("Save and reload automatically", isOn: $autosave)
                Text(autosave
                     ? "Changes are saved shortly after you make them, and a file changed by another app is read again. Digitally signed PDFs are still saved only when you choose Save."
                     : "Changes are saved when you choose Save (⌘S); closing asks about unsaved changes. When another app changes a file, NoteIt asks before reading it again.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section("Hand Tool") {
                Toggle("Select text under the pointer", isOn: $handSelectsText)
                Text(handSelectsText
                     ? "Over text, the hand selects it; elsewhere it moves the page."
                     : "The hand always moves the page.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
