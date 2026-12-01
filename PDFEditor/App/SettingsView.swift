#if os(macOS)
import SwiftUI

/// PDF Editor → Settings… (⌘,)
struct SettingsView: View {
    @AppStorage(ReadingSettings.handSelectsTextKey) private var handSelectsText = true

    var body: some View {
        Form {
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
