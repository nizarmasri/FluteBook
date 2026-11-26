import FluteEngine
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    /// Set when shown as a sheet inside the main window (the Settings window from the menu bar has its own close button).
    var onDone: (() -> Void)? = nil

    var body: some View {
        @Bindable var s = app.settings
        Form {
            Section("Starting to play") {
                Picker("Get-ready time", selection: $s.getReadySeconds) {
                    Text("None").tag(0.0); Text("2 seconds").tag(2.0); Text("3 seconds").tag(3.0); Text("5 seconds").tag(5.0)
                }
                Picker("Count-in", selection: $s.countInBars) {
                    Text("None").tag(0); Text("1 bar").tag(1); Text("2 bars").tag(2)
                }
            }
            Section("Follow mode") {
                LabeledContent("Listening sensitivity") {
                    Slider(value: $s.followSensitivity, in: 0...1) { EmptyView() } minimumValueLabel: { Text("Quiet room") } maximumValueLabel: { Text("Soft playing") }
                        .frame(width: 260)
                }
            }
            Section("Display") {
                Picker("Appearance", selection: $s.appearance) {
                    Text("Match system").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                }
                Picker("Score view for new pieces", selection: $s.defaultView) {
                    Text("Two pages").tag("spread"); Text("Scroll").tag("scroll")
                }
                Picker("Note names", selection: $s.latinNoteNames) {
                    Text("C D E F G A B").tag(false)
                    Text("Do Re Mi Fa Sol La Si").tag(true)
                }
            }
            Section("Library") {
                LabeledContent("Pieces", value: app.totalWorks.formatted())
                LabeledContent("Built", value: app.library?.builtAt ?? "—")
                LabeledContent("Location") { Text(app.library?.url.path ?? "—").textSelection(.enabled).lineLimit(2).font(DS.caption) }
                TextField("Builder folder (for imports and PDF conversion)", text: $s.builderPath)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: onDone == nil ? 560 : 520)
        .safeAreaInset(edge: .bottom) {
            if let onDone {
                HStack {
                    Spacer()
                    Button("Done", action: onDone).keyboardShortcut(.defaultAction).controlSize(.large)
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background(.bar)
            }
        }
    }
}
