import AppKit
import SwiftUI
import TimelyCore

struct SessionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var app: AppModel
    let session: Session
    @State private var projectID: UUID
    @State private var start: Date
    @State private var stop: Date
    @State private var error: String?

    init(app: AppModel, session: Session) {
        self.app = app
        self.session = session
        _projectID = State(initialValue: session.projectID)
        _start = State(initialValue: session.start)
        _stop = State(initialValue: session.stop ?? session.start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Edit Session")
                    .font(.title2.weight(.semibold))
                Text("Adjust the project and time for this session.")
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text("Project").frame(width: 70, alignment: .leading)
                    Picker("Project", selection: $projectID) {
                        ForEach(app.ledger.projects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
                            Text($0.name).tag($0.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                    .gridCellColumns(2)
                    .padding(.vertical, 4)
                GridRow {
                    Text("Start")
                    HStack {
                        CalendarField(date: $start, label: "Start date")
                        DateTimeField(date: $start, label: "Start time", elements: .hourMinuteSecond)
                    }
                }
                GridRow {
                    Text("End")
                    HStack {
                        CalendarField(date: $stop, label: "End date")
                        DateTimeField(date: $stop, label: "Stop time", elements: .hourMinuteSecond)
                    }
                }
                Divider()
                    .gridCellColumns(2)
                    .padding(.vertical, 4)
                GridRow {
                    Text("Duration")
                    Text(stop >= start ? elapsedLabel(stop.timeIntervalSince(start)) : "—")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .gridColumnAlignment(.leading)
            if let message = stop < start ? TrackingError.invalidRange.localizedDescription : error {
                Text(message).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    // End native date-field editing before reading the bound values.
                    guard NSApp.keyWindow?.makeFirstResponder(nil) != false else { return }
                    do {
                        try app.commit { try $0.edit(session.id, projectID: projectID, start: start, stop: stop) }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(stop < start)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onExitCommand { dismiss() }
    }
}

private struct CalendarField: View {
    @Binding var date: Date
    let label: String
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label(date.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
        }
        .accessibilityLabel(label)
        .popover(isPresented: $isPresented) {
            DatePicker(label, selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding()
        }
    }
}

private struct DateTimeField: NSViewRepresentable {
    @Binding var date: Date
    let label: String
    let elements: NSDatePicker.ElementFlags

    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = elements == .yearMonthDay ? .textField : .textFieldAndStepper
        picker.presentsCalendarOverlay = elements == .yearMonthDay
        picker.datePickerElements = elements
        picker.isContinuous = true
        picker.setAccessibilityLabel(label)
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        picker.dateValue = date
        picker.setContentHuggingPriority(.required, for: .horizontal)
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.date = $date
        if picker.dateValue != date { picker.dateValue = date }
    }

    @MainActor
    final class Coordinator: NSObject {
        var date: Binding<Date>
        init(date: Binding<Date>) { self.date = date }
        @objc func changed(_ sender: NSDatePicker) { date.wrappedValue = sender.dateValue }
    }
}

struct RenameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    let app: AppModel
    let project: Project
    @State private var name: String
    @State private var error: String?

    init(app: AppModel, project: Project) {
        self.app = app
        self.project = project
        _name = State(initialValue: project.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename Project").font(.headline)
            TextField("Project name", text: $name).focused($nameFocused)
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        try app.commit { try $0.rename(project.id, to: name) }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(Ledger.trimmed(name).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear { nameFocused = true }
        .onExitCommand { dismiss() }
    }
}
