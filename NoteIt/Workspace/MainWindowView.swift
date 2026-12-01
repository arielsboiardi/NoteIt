#if os(macOS)
import SwiftUI

/// The single main window: the tab bar in the title bar, then Home or a document.
struct MainWindowView: View {
    @ObservedObject var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            TabBar(workspace: workspace)

            // Only the selected tab is built. Each document keeps its own PDF view
            // (with scroll position and zoom) and panel state in its EditorState.
            Group {
                if let document = workspace.activeDocument {
                    DocumentView(editor: document.editor)
                        .id(document.id)
                } else {
                    HomeView(workspace: workspace, recents: workspace.recents)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Backgrounds and scrolled content would otherwise spread up into the title
            // bar area (the window draws under it) and cover the tabs.
            .clipped()
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(WindowConfigurator())
        .background(Theme.canvas)
        .frame(minWidth: 860, minHeight: 520)
        .alert("Couldn't open the document", isPresented: Binding(
            get: { workspace.alertMessage != nil },
            set: { if !$0 { workspace.alertMessage = nil } }
        )) {
            Button("OK") { workspace.alertMessage = nil }
        } message: {
            Text(workspace.alertMessage ?? "")
        }
    }
}

#endif
