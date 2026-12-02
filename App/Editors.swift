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
    @State private var startPhrase = ""
    @State private var stopPhrase = ""
    @State private var note: String

    init(app: AppModel, session: Session) {
        self.app = app
        self.session = session
        _projectID = State(initialValue: session.projectID)
        _start = State(initialValue: session.start)
        _stop = State(initialValue: session.stop ?? session.start)
        _note = State(initialValue: session.note ?? "")
    }

    private var resolvedStart: Date? { NaturalSessionDate.resolve(startPhrase, relativeTo: start) }
    private var resolvedStop: Date? { NaturalSessionDate.resolve(stopPhrase, relativeTo: stop) }
    private var rangeIsInvalid: Bool {
        guard let resolvedStart, let resolvedStop else { return false }
        return resolvedStop < resolvedStart
    }
    private var durationLabel: String {
        guard let resolvedStart, let resolvedStop, resolvedStop >= resolvedStart else { return "—" }
        return elapsedLabel(resolvedStop.timeIntervalSince(resolvedStart))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Edit Session")
                    .font(.title2.weight(.semibold))
                Text("Adjust the project and time for this session.")
                    .foregroundStyle(.secondary)
            }
            TextField("Session description", text: $note)
                .textFieldStyle(.roundedBorder)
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
                    Text("")
                    NaturalDateEntry(label: "Start", text: $startPhrase, resolved: resolvedStart)
                }
                GridRow {
                    Text("End")
                    HStack {
                        CalendarField(date: $stop, label: "End date")
                        DateTimeField(date: $stop, label: "Stop time", elements: .hourMinuteSecond)
                    }
                }
                GridRow {
                    Text("")
                    NaturalDateEntry(label: "End", text: $stopPhrase, resolved: resolvedStop)
                }
                Divider()
                    .gridCellColumns(2)
                    .padding(.vertical, 4)
                GridRow {
                    Text("Duration")
                    Text(durationLabel)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .gridColumnAlignment(.leading)
            if let message = rangeIsInvalid ? TrackingError.invalidRange.localizedDescription : error {
                Text(message).foregroundStyle(.red)
            }
            HStack {
                Button("Delete", role: .destructive) {
                    do {
                        try app.commit { try $0.deleteSession(session.id) }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .accessibilityLabel("Delete Session")
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    // End native date-field editing before reading the bound values.
                    guard NSApp.keyWindow?.makeFirstResponder(nil) != false else { return }
                    guard let resolvedStart, let resolvedStop else { return }
                    do {
                        try app.commit {
                            try $0.edit(session.id, projectID: projectID, start: resolvedStart, stop: resolvedStop)
                            try $0.setNote(session.id, note: note)
                        }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(resolvedStart == nil || resolvedStop == nil || rangeIsInvalid)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onChange(of: start) { _, _ in startPhrase = "" }
        .onChange(of: stop) { _, _ in stopPhrase = "" }
        .onExitCommand { dismiss() }
    }
}

private enum NaturalSessionDate {
    static func resolve(_ input: String, relativeTo original: Date) -> Date? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return original }

        let calendar = Calendar.current
        if text.localizedCaseInsensitiveCompare("today") == .orderedSame ||
            text.localizedCaseInsensitiveCompare("yesterday") == .orderedSame {
            let offset = text.localizedCaseInsensitiveCompare("today") == .orderedSame ? 0 : -1
            guard let day = calendar.date(byAdding: .day, value: offset, to: Date()) else { return nil }
            return combining(day: day, time: original, calendar: calendar)
        }

        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        let matches = detector.matches(in: text, range: range)
        guard matches.count == 1, let match = matches.first, match.range == range,
              match.duration == 0, let date = match.date else { return nil }

        // Require an explicit time; date-only detector results can silently use noon.
        let timePattern = #"(?i)(?:\b\d{1,2}[:.]\d{2}(?::\d{2})?\s*(?:a\.?m\.?|p\.?m\.?)?\b|\b\d{1,2}\s*(?:a\.?m\.?|p\.?m\.?)\b)"#
        guard text.range(of: timePattern, options: .regularExpression) != nil else { return nil }
        let onlyTimePattern = #"(?i)^\d{1,2}(?:[:.]\d{2}(?::\d{2})?)?\s*(?:a\.?m\.?|p\.?m\.?)?$"#
        if text.range(of: onlyTimePattern, options: .regularExpression) != nil {
            return combining(day: original, time: date, calendar: calendar)
        }
        return date
    }

    private static func combining(day: Date, time: Date, calendar: Calendar) -> Date? {
        let dayParts = calendar.dateComponents([.era, .year, .month, .day], from: day)
        let timeParts = calendar.dateComponents([.hour, .minute, .second], from: time)
        var components = dayParts
        components.hour = timeParts.hour
        components.minute = timeParts.minute
        components.second = timeParts.second
        guard let result = calendar.date(from: components),
              calendar.dateComponents([.hour, .minute, .second], from: result) == timeParts else { return nil }
        return result
    }
}

private struct NaturalDateEntry: View {
    let label: String
    @Binding var text: String
    let resolved: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            TextField("e.g. 7.22pm today", text: $text)
                .accessibilityLabel("\(label) natural language date and time")
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let resolved {
                    Text(resolved.formatted(date: .complete, time: .standard))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Enter a complete date and time, or a time on the selected date.")
                        .foregroundStyle(.red)
                }
            }
        }
        .font(.caption)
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
