import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HeyLarasCore

struct MemoryView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var assistant: LarasAssistant
    @State private var items: [MemoryItem] = []
    @State private var search = ""
    @State private var editing: MemoryItem?
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Memory Manager", subtitle: "Memori lokal untuk mode AI internal (Gemini, DeepSeek, OpenAI, Ollama). Tidak otomatis tersinkron dengan memori ChatGPT Desktop.")
            Toggle("Gunakan memori saat menjawab", isOn: $engine.settings.memoryEnabled)
            HStack {
                TextField("Cari memori", text: $search).textFieldStyle(.roundedBorder).onSubmit(load)
                Button("Cari", action: load)
                Button("Tambah") { editing = MemoryItem(category: "Profil", content: "") }.buttonStyle(.borderedProminent)
                Menu("Impor/Ekspor") {
                    Button("Ekspor JSON…") { export(json: true) }
                    Button("Ekspor Markdown…") { export(json: false) }
                    Divider()
                    Button("Impor JSON atau Markdown…", action: importFile)
                }.frame(width: 130)
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
            Text("Lewat suara: \"Laras, ingat bahwa toko buka jam 8 pagi\".").font(.caption).foregroundStyle(.secondary)
            let groups = Dictionary(grouping: items, by: { $0.category })
            if items.isEmpty { Text("Belum ada memori.").foregroundStyle(.secondary) }
            ForEach(groups.keys.sorted(), id: \.self) { cat in
                Card(cat, symbol: "brain") {
                    ForEach(groups[cat]!) { m in
                        HStack(alignment: .top) {
                            if m.pinned { Image(systemName: "pin.fill").foregroundStyle(.orange).font(.caption) }
                            Text(m.content).font(.callout).textSelection(.enabled)
                            Spacer()
                            Button { editing = m } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                            Button { try? assistant.store?.deleteMemory(id: m.id); load() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .sheet(item: $editing) { m in
            MemoryEditor(item: m) { saved in
                if saved.id == 0 { try? assistant.store?.addMemory(saved) } else { try? assistant.store?.updateMemory(saved) }
                editing = nil; load()
            } cancel: { editing = nil }
        }
        .onAppear(perform: load)
        .onChange(of: assistant.dataVersion) { _, _ in load() }
    }

    func load() { items = (try? assistant.store?.memories(search: search)) ?? [] }

    func export(json: Bool) {
        let p = NSSavePanel()
        p.nameFieldStringValue = json ? "memori-laras.json" : "memori-laras.md"
        guard p.runModal() == .OK, let url = p.url else { return }
        let all = (try? assistant.store?.memories()) ?? []
        do {
            if json { try MemoryExchange.exportJSON(all).write(to: url) }
            else { try MemoryExchange.exportMarkdown(all).write(to: url, atomically: true, encoding: .utf8) }
            message = "Diekspor \(all.count) memori."
        } catch { message = "Ekspor gagal: \(error.localizedDescription)" }
    }

    func importFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json, UTType(filenameExtension: "md") ?? .plainText, .plainText]
        guard p.runModal() == .OK, let url = p.url, let data = try? Data(contentsOf: url) else { return }
        let list: [MemoryItem]
        if url.pathExtension.lowercased() == "json" {
            list = (try? MemoryExchange.importJSON(data)) ?? []
        } else {
            list = MemoryExchange.importMarkdown(String(data: data, encoding: .utf8) ?? "")
        }
        for m in list { try? assistant.store?.addMemory(MemoryItem(category: m.category, content: m.content, pinned: m.pinned)) }
        message = "Diimpor \(list.count) memori."
        load()
    }
}

struct MemoryEditor: View {
    @State var item: MemoryItem
    let save: (MemoryItem) -> Void
    let cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.id == 0 ? "Memori baru" : "Ubah memori").font(.headline)
            Picker("Kategori", selection: $item.category) {
                ForEach(MemoryItem.categories, id: \.self) { Text($0).tag($0) }
                if !MemoryItem.categories.contains(item.category) { Text(item.category).tag(item.category) }
            }
            TextEditor(text: $item.content).frame(height: 120).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Toggle("Sematkan (selalu dipakai)", isOn: $item.pinned)
            HStack { Spacer(); Button("Batal", action: cancel); Button("Simpan") { save(item) }.buttonStyle(.borderedProminent).disabled(item.content.trimmingCharacters(in: .whitespaces).isEmpty) }
        }
        .padding(20).frame(width: 460)
    }
}

struct SkillView: View {
    @EnvironmentObject var assistant: LarasAssistant
    @State private var skills: [Skill] = []
    @State private var editing: Skill?
    @State private var testing: Skill?
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Skill Manager", subtitle: "Ajari Laras keterampilan baru. Skill berlaku di mode AI internal dan OpenClaw.")
            HStack {
                Button("Skill baru") { editing = Skill(name: "", triggers: "", instructions: "") }.buttonStyle(.borderedProminent)
                Button("Ekspor…", action: exportSkills)
                Button("Impor…", action: importSkills)
                Spacer()
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
            Text("Lewat suara: \"Laras, setiap kali aku meminta laporan bisnis, buat ringkasan omzet, pengeluaran, dan keuntungan.\"")
                .font(.caption).foregroundStyle(.secondary)
            let groups = Dictionary(grouping: skills, by: { $0.group })
            if skills.isEmpty { Text("Belum ada skill.").foregroundStyle(.secondary) }
            ForEach(groups.keys.sorted(), id: \.self) { g in
                Card(g, symbol: "wand.and.stars") {
                    ForEach(groups[g]!) { s in
                        HStack(alignment: .top, spacing: 10) {
                            Toggle("", isOn: Binding(get: { s.enabled }, set: { v in var c = s; c.enabled = v; try? assistant.store?.updateSkill(c); load() }))
                                .labelsHidden().toggleStyle(.switch)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.callout.weight(.medium))
                                Text("Pemicu: \(s.triggers)").font(.caption).foregroundStyle(.secondary)
                                Text(s.instructions).font(.caption).lineLimit(3)
                                Text(s.permission.label).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Uji") { testing = s }
                            Button { editing = s } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                            Button { try? assistant.store?.deleteSkill(id: s.id); load() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .sheet(item: $editing) { s in
            SkillEditor(skill: s) { saved in
                if saved.id == 0 { try? assistant.store?.addSkill(saved) } else { try? assistant.store?.updateSkill(saved) }
                editing = nil; load()
            } cancel: { editing = nil }
        }
        .sheet(item: $testing) { s in SkillTester(skill: s) { testing = nil }.environmentObject(assistant) }
        .onAppear(perform: load)
        .onChange(of: assistant.dataVersion) { _, _ in load() }
    }

    func load() { skills = (try? assistant.store?.skills()) ?? [] }

    func exportSkills() {
        let p = NSSavePanel(); p.nameFieldStringValue = "skill-laras.json"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try MemoryExchange.exportSkills(skills).write(to: url); message = "Diekspor \(skills.count) skill." }
        catch { message = "Ekspor gagal: \(error.localizedDescription)" }
    }

    func importSkills() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url, let d = try? Data(contentsOf: url) else { return }
        do {
            let list = try MemoryExchange.importSkills(d)
            for var s in list { s.id = 0; try? assistant.store?.addSkill(s) }
            message = "Diimpor \(list.count) skill."
            load()
        } catch { message = "Berkas bukan ekspor skill Hey Laras." }
    }
}

struct SkillEditor: View {
    @State var skill: Skill
    let save: (Skill) -> Void
    let cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(skill.id == 0 ? "Skill baru" : "Ubah skill").font(.headline)
            TextField("Nama", text: $skill.name).textFieldStyle(.roundedBorder)
            TextField("Grup", text: $skill.group).textFieldStyle(.roundedBorder)
            TextField("Pemicu (pisahkan koma), mis. laporan bisnis, laporan omzet", text: $skill.triggers).textFieldStyle(.roundedBorder)
            Picker("Izin", selection: $skill.permission) { ForEach(SkillPermission.allCases) { Text($0.label).tag($0) } }
            Text(skill.permission == .macAutomation ? "Instruksi = langkah workflow, satu per baris (lihat Automation Manager)." : "Instruksi untuk AI:")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $skill.instructions).frame(height: 130).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Toggle("Aktif", isOn: $skill.enabled)
            HStack { Spacer(); Button("Batal", action: cancel)
                Button("Simpan") { save(skill) }.buttonStyle(.borderedProminent)
                    .disabled(skill.name.isEmpty || skill.triggers.isEmpty || skill.instructions.isEmpty) }
        }
        .padding(20).frame(width: 520)
    }
}

struct SkillTester: View {
    @EnvironmentObject var assistant: LarasAssistant
    let skill: Skill
    let close: () -> Void
    @State private var input = ""
    @State private var output = ""
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Uji skill: \(skill.name)").font(.headline)
            TextField("Contoh permintaan", text: $input).textFieldStyle(.roundedBorder)
            Text(skill.permission == .answerOnly ? "Uji memakai provider AI yang siap (bisa memakai token berbayar)." : "").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(busy ? "Menguji…" : "Jalankan uji") { busy = true; Task { output = await assistant.testSkill(skill, input: input); busy = false } }
                    .disabled(busy || (skill.permission != .macAutomation && input.isEmpty))
                Spacer()
                Button("Tutup", action: close)
            }
            if !output.isEmpty { MonoBox(text: output) }
        }
        .padding(20).frame(width: 520)
        .onAppear { input = skill.triggerList.first ?? "" }
    }
}

struct AutomationView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var assistant: LarasAssistant
    @State private var workflows: [Workflow] = []
    @State private var editing: Workflow?
    @State private var newTrusted = ""
    @State private var runResult = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Automation Manager", subtitle: "Atur apa saja yang boleh dikerjakan Laras di Mac. Tindakan sulit dibatalkan selalu minta konfirmasi.")
            Card("Izin tindakan", symbol: "checklist") {
                ForEach(ActionCategory.allCases) { c in
                    HStack {
                        Text(c.label)
                        Spacer()
                        Picker("", selection: Binding(get: { engine.settings.automation.level(c) },
                                                      set: { engine.settings.automation.levels[c.rawValue] = $0 })) {
                            ForEach(PermissionLevel.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden().frame(width: 140)
                    }
                }
                Text("Selalu minta konfirmasi (tidak bisa dimatikan): perintah terminal, AppleScript, menutup aplikasi, Shortcut yang belum tepercaya, dan apa pun yang menyebut mengirim pesan/email, membayar, menghapus, atau membagikan data. Saat Mac terkunci, tindakan ditunda.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Card("Shortcut tepercaya", symbol: "checkmark.shield") {
                HStack {
                    TextField("Nama Shortcut", text: $newTrusted).textFieldStyle(.roundedBorder)
                    Button("Tambah") { if !newTrusted.isEmpty { engine.settings.automation.trustedShortcuts.append(newTrusted); newTrusted = "" } }
                }
                ForEach(engine.settings.automation.trustedShortcuts, id: \.self) { s in
                    HStack { Text(s); Spacer(); Button { engine.settings.automation.trustedShortcuts.removeAll { $0 == s } } label: { Image(systemName: "trash") }.buttonStyle(.borderless) }
                }
            }
            Card("Workflow", symbol: "flowchart") {
                HStack {
                    Button("Workflow baru") { editing = Workflow(name: "", script: "buka Safari\nurl https://www.google.com\nucapkan Siap") }.buttonStyle(.borderedProminent)
                    Spacer()
                }
                Text("Jalankan dengan suara: \"Laras, jalankan workflow <nama>\".").font(.caption).foregroundStyle(.secondary)
                ForEach(workflows) { w in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(w.name).font(.callout.weight(.medium))
                            Text(AutomationStep.parse(w.script).steps.map { $0.description }.joined(separator: " → ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button("Jalankan") { Task { runResult = await assistant.run(workflow: w).message } }
                        Button { editing = w } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                        Button { try? assistant.store?.deleteWorkflow(id: w.id); load() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                    }
                }
                if !runResult.isEmpty { Text(runResult).font(.caption) }
            }
            Card("Contoh perintah suara", symbol: "text.quote") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(["Hey Laras, buka Safari", "Hey Laras, tutup Spotify", "Hey Laras, buka youtube.com", "Hey Laras, cari file laporan pajak",
                             "Hey Laras, buat catatan beli kopi", "Hey Laras, atur volume ke 30", "Hey Laras, jam berapa sekarang", "Hey Laras, sisa penyimpanan berapa",
                             "Hey Laras, ingatkan aku besok jam 9 rapat tim", "Hey Laras, jalankan shortcut Mode Fokus"], id: \.self) { Text("• " + $0).font(.callout) }
                }
            }
        }
        .sheet(item: $editing) { w in
            WorkflowEditor(workflow: w) { saved in
                if saved.id == 0 { try? assistant.store?.addWorkflow(saved) } else { try? assistant.store?.updateWorkflow(saved) }
                editing = nil; load()
            } cancel: { editing = nil }
        }
        .onAppear(perform: load)
    }

    func load() { workflows = (try? assistant.store?.workflows()) ?? [] }
}

struct WorkflowEditor: View {
    @State var workflow: Workflow
    let save: (Workflow) -> Void
    let cancel: () -> Void
    var body: some View {
        let parsed = AutomationStep.parse(workflow.script)
        VStack(alignment: .leading, spacing: 10) {
            Text(workflow.id == 0 ? "Workflow baru" : "Ubah workflow").font(.headline)
            TextField("Nama, mis. pagi", text: $workflow.name).textFieldStyle(.roundedBorder)
            TextField("Nama lain (pisahkan koma)", text: $workflow.triggers).textFieldStyle(.roundedBorder)
            Text("Satu langkah per baris: buka <app>, tutup <app>, url <alamat>, shortcut <nama>, tunggu <detik>, ucapkan <teks>, volume <0-100>, catat <teks>, shell <perintah>, applescript <kode>")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $workflow.script).font(.system(.callout, design: .monospaced)).frame(height: 150)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            ForEach(parsed.errors, id: \.self) { Text($0).font(.caption).foregroundStyle(.red) }
            Toggle("Aktif", isOn: $workflow.enabled)
            HStack { Spacer(); Button("Batal", action: cancel)
                Button("Simpan") { save(workflow) }.buttonStyle(.borderedProminent).disabled(workflow.name.isEmpty || !parsed.errors.isEmpty || parsed.steps.isEmpty) }
        }
        .padding(20).frame(width: 560)
    }
}
