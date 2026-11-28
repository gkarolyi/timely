import AppKit
import SwiftUI
import TimelyCore

struct ProjectPicker: View {
    @ObservedObject var model: PickerModel
    @ObservedObject var app: AppModel
    var openJournal: (() -> Void)? = nil

    var body: some View {
        let choices = model.choices
        VStack(alignment: .leading, spacing: 12) {
            if let active = app.ledger.active {
                HStack(spacing: 10) {
                    Image(systemName: "circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.ledger.project(active.projectID)?.name ?? "Project")
                            .font(.headline)
                            .lineLimit(1)
                        Text("Tracking")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(elapsedLabel(context.date.timeIntervalSince(active.start)))
                            .monospacedDigit()
                    }
                    Button("Stop") { model.run(.stop) }
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            } else {
                Label("Not tracking", systemImage: "stopwatch")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            }
            ProjectField(model: model)
                .frame(height: 24)
            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            if !choices.isEmpty {
                if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Recent Projects")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(choices.indices, id: \.self) { index in
                                let choice = choices[index]
                                Button { model.run(choice) } label: {
                                    HStack {
                                        Text(choice.title)
                                            .lineLimit(1)
                                        Spacer()
                                        if case .project = choice {
                                            Text(app.ledger.active == nil ? "Start" : "Switch")
                                                .font(.caption)
                                        }
                                    }
                                        .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
                                        .padding(.horizontal, 6)
                                        .foregroundStyle(index == model.selection ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary)
                                        .background {
                                            if index == model.selection {
                                                RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .alternateSelectedControlColor))
                                            }
                                        }
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(index == model.selection ? .isSelected : [])
                                .id(index)
                            }
                        }
                    }
                    .frame(height: CGFloat(min(choices.count, 8) * 25))
                    .onChange(of: model.selection) { _, index in proxy.scrollTo(index) }
                    .onChange(of: model.query) { _, _ in if !choices.isEmpty { proxy.scrollTo(0) } }
                }
            }
            if let openJournal {
                Divider()
                Button(action: openJournal) {
                    Label("Open Timely", systemImage: "macwindow")
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(12)
        .frame(width: 310)
    }
}

private struct ProjectField: NSViewRepresentable {
    let model: PickerModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusedField(string: "")
        field.placeholderString = "Find or create a project"
        field.setAccessibilityLabel("Find or create a project")
        field.controlSize = .regular
        field.lineBreakMode = .byClipping
        field.usesSingleLineMode = true
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != model.query { field.stringValue = model.query }
    }

    final class FocusedField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.makeKey()
                window.makeFirstResponder(self)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: PickerModel
        init(model: PickerModel) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { model.query = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if textView.hasMarkedText() { return false }
            switch command {
            case #selector(NSResponder.moveUp(_:)): model.move(-1)
            case #selector(NSResponder.moveDown(_:)): model.move(1)
            case #selector(NSResponder.insertNewline(_:)): model.confirm()
            case #selector(NSResponder.cancelOperation(_:)): model.dismiss()
            default: return false
            }
            return true
        }
    }
}
