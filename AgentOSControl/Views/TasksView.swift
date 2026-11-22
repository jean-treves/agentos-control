import SwiftUI

/// Tasks: what runs now, what is scheduled and when, what waits; add (`source=app`, set by the server), cancel,
/// pause, resume.
struct TasksView: View {
    @Environment(ControlModel.self) private var model
    @State private var tasks: [AgentTask] = []
    @State private var error: String?
    @State private var showingNewTask = false
    @State private var showFinished = false

    var body: some View {
        // The lines say « depuis 15 min » and « prochaine : aujourd'hui 19:00 »: they must move even while the
        // polled list stays the same.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let board = TaskSection.board(tasks, showFinished: showFinished)
            List {
                ForEach(board, id: \.section) { group in
                    Section(group.section.title) {
                        ForEach(group.tasks) { task in row(task, now: context.date) }
                    }
                }
            }
            .overlay {
                if board.isEmpty {
                    ContentUnavailableView {
                        Label((tasks.isEmpty ? error : nil) ?? "Aucune tâche en cours", systemImage: "checklist")
                    } description: {
                        if !tasks.isEmpty { Text("\(tasks.count) tâche\(tasks.count > 1 ? "s" : "") au total") }
                    }
                }
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Toggle("Afficher les terminées", isOn: $showFinished).toggleStyle(.checkbox)
                Spacer()
            }
            .padding([.horizontal, .top], 8)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
                Spacer()
                Button("Nouvelle tâche…", systemImage: "plus") { showingNewTask = true }
            }
            .padding(8)
        }
        .sheet(isPresented: $showingNewTask) {
            NewTaskSheet { draft in await create(draft) }
        }
        .task { await pollEvery(.seconds(5)) { await load() } }
    }

    private func row(_ task: AgentTask, now: Date) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(task.title).font(.headline).lineLimit(1)
                Text(TaskSection.statusLine(task, now: now))
                    .font(.callout)
                Text([task.engine, task.profile, task.project].compactMap { $0 }.filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            ForEach(TaskAction.available(for: task.status), id: \.self) { action in
                Button(action.label) { Task { await perform(action, on: task) } }
            }
        }
    }

    private func load() async {
        do {
            tasks = try await model.client.tasks()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func perform(_ action: TaskAction, on task: AgentTask) async {
        do {
            _ = try await model.client.taskAction(id: task.taskId, action: action)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Returns true when the task was created (the sheet closes).
    private func create(_ draft: NewTask) async -> Bool {
        do {
            _ = try await model.client.createTask(draft)
            await load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

private struct NewTaskSheet: View {
    let submit: (NewTask) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft = NewTask(title: "", prompt: "", project: "", engine: "claude", profile: "explore")
    @State private var sending = false

    var body: some View {
        Form {
            TextField("Titre", text: $draft.title)
            TextField("Projet (ex. quant/ai-infra-model-drift)", text: $draft.project)
            Picker("Moteur", selection: $draft.engine) {
                Text("claude").tag("claude")
                Text("hermes").tag("hermes")
            }
            Picker("Profil", selection: $draft.profile) {
                Text("explore").tag("explore")
                Text("ask").tag("ask")
                Text("trusted").tag("trusted")
            }
            TextEditor(text: $draft.prompt).frame(minHeight: 120)
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Créer") {
                    sending = true
                    Task {
                        if await submit(draft) { dismiss() }
                        sending = false
                    }
                }
                .disabled(!draft.isSubmittable || sending)
            }
        }
        .frame(minWidth: 460, minHeight: 360)
    }
}
