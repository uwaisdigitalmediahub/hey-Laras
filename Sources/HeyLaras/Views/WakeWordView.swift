import SwiftUI
import HeyLarasCore

struct WakeWordView: View {
    @EnvironmentObject var engine: LarasEngine
    @State private var newAlias = ""
    @State private var locales: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Wake Word", subtitle: "Pilih kata pemicu. Pendeteksian memakai pengenal ucapan Apple dalam mode lokal (on-device); audio tidak dikirim ke cloud dan tidak disimpan.")

            Card("Kata pemicu", symbol: "text.bubble") {
                ForEach(WakePhrase.allCases) { p in
                    Toggle(isOn: Binding(
                        get: { engine.settings.wakePhrases.contains(p) },
                        set: { on in
                            var s = engine.settings.wakePhrases.filter { $0 != p }
                            if on { s.append(p) }
                            engine.settings.wakePhrases = s
                        })) {
                        Text(p == .custom ? "Custom wake word" : p.label)
                    }
                }
                if engine.settings.wakePhrases.contains(.custom) {
                    TextField("Contoh: oke laras", text: $engine.settings.customWakeWord)
                        .textFieldStyle(.roundedBorder)
                }
                if engine.settings.wakePhrases.contains(.laras) {
                    Text("\"Laras\" saja lebih mudah salah aktif. Laras hanya menerimanya bila diucapkan di awal kalimat.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }

            Card("Kepekaan", symbol: "dial.medium") {
                HStack {
                    Text("Sensitivitas")
                    Slider(value: $engine.settings.sensitivity, in: 0.1...0.95, step: 0.05)
                    Text(String(format: "%.2f", engine.settings.sensitivity)).monospacedDigit().frame(width: 44)
                }
                Text("Rendah = jarang salah aktif tapi perlu bicara lebih jelas. Tinggi = cepat aktif tapi bisa terpicu kata mirip.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("Jeda antaraktivasi")
                    Slider(value: $engine.settings.cooldownSeconds, in: 1...15, step: 1)
                    Text("\(Int(engine.settings.cooldownSeconds)) dtk").monospacedDigit().frame(width: 54)
                }
                HStack {
                    Text("Tunggu perintah lanjutan")
                    Slider(value: $engine.settings.commandGraceMs, in: 300...2000, step: 100)
                    Text("\(Int(engine.settings.commandGraceMs)) ms").monospacedDigit().frame(width: 64)
                }
                Text("Setelah \"Hey Laras\", Laras menunggu sebentar kalau ada perintah seperti \"buka Skydive\". Bila diam, ChatGPT Voice langsung dibuka.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Card("Bahasa pengenalan", symbol: "globe") {
                Picker("Bahasa", selection: $engine.settings.recognitionLocale) {
                    ForEach(localeOptions, id: \.self) { l in
                        Text(locales.contains(l) ? "\(l) (lokal)" : "\(l) (tidak lokal, tidak dipakai)").tag(l)
                    }
                }
                let st = WakeWordDetector.status(localeID: engine.settings.recognitionLocale)
                Label(st.message, systemImage: st.onDevice ? "checkmark.seal" : "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(st.onDevice ? .green : .orange)
                Toggle("Pilih bahasa lokal lain secara otomatis bila bahasa ini belum tersedia", isOn: $engine.settings.autoLocaleFallback)
                Toggle("Model bahasa khusus untuk \"Laras\" (dibuat di Mac ini)", isOn: $engine.settings.customLanguageModel)
                if engine.settings.customLanguageModel {
                    Text(engine.languageModelActive ? "Model khusus aktif." : "Model khusus disiapkan saat mulai mendengarkan.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !engine.activeLocale.isEmpty {
                    Text("Sedang dipakai: \(engine.activeLocale). Pengenal bahasa Inggris (en-US / en-ID) juga mengenali \"Hey Laras\" dengan baik.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Untuk mengenali Bahasa Indonesia secara lokal, unduh bahasa dikte Indonesia di Pengaturan Sistem > Keyboard > Dikte (bila tersedia di versi macOS Anda).")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Card("Ejaan alternatif", symbol: "character.cursor.ibeam") {
                Text("Kalau pengujian menunjukkan nama terbaca lain (mis. \"Larras\"), tambahkan di sini agar dikenali.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    TextField("mis. larras", text: $newAlias).textFieldStyle(.roundedBorder)
                    Button("Tambah") {
                        let a = newAlias.trimmingCharacters(in: .whitespaces)
                        if !a.isEmpty && !engine.settings.wakeAliases.contains(a) { engine.settings.wakeAliases.append(a) }
                        newAlias = ""
                    }
                }
                ForEach(engine.settings.wakeAliases, id: \.self) { a in
                    HStack {
                        Text(a)
                        Spacer()
                        Button(role: .destructive) { engine.settings.wakeAliases.removeAll { $0 == a } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
            }

            Card("Uji wake word", symbol: "testtube.2") {
                Toggle("Mode uji (deteksi tidak membuka ChatGPT)", isOn: $engine.testMode)
                HStack(spacing: 18) {
                    VoiceVisualizer(meter: engine.meter, active: engine.isCapturing, bars: 20).frame(width: 160)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Terdengar: \(engine.testTranscript.isEmpty ? "–" : engine.testTranscript)").font(.callout)
                        Text("Sesi suara: \(engine.testSessions) · Terdeteksi: \(engine.testHits.count)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !engine.isCapturing {
                    Button("Mulai mendengarkan") { Task { await engine.startListening() } }
                }
                ForEach(engine.testHits, id: \.self) { h in
                    Label(h, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                }
                HStack {
                    Button("Hapus hasil") { engine.clearTestResults() }
                    Spacer()
                    Text("Teks uji hanya tampil di sini dan tidak disimpan.").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { locales = WakeWordDetector.onDeviceLocales() }
    }

    var localeOptions: [String] {
        var base = ["id-ID", "en-US", "en-GB", "ms-MY"]
        for l in locales where !base.contains(l) { base.append(l) }
        if !base.contains(engine.settings.recognitionLocale) { base.insert(engine.settings.recognitionLocale, at: 0) }
        return base
    }
}
