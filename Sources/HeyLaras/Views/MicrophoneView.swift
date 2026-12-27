import SwiftUI
import HeyLarasCore

struct MicrophoneView: View {
    @EnvironmentObject var engine: LarasEngine
    @State private var calibrationResult = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Mikrofon", subtitle: "Pilih mikrofon (bawaan, webcam USB, atau eksternal), lalu kalibrasi sesuai ruangan.")

            Card("Perangkat input", symbol: "mic") {
                Picker("Mikrofon", selection: $engine.settings.inputDeviceUID) {
                    Text("Ikuti default sistem").tag("")
                    ForEach(engine.inputDevices) { d in
                        Text("\(d.name) · \(d.transport)").tag(d.uid)
                    }
                }
                HStack {
                    Button("Segarkan daftar") { engine.refreshDevices() }
                    Spacer()
                    Text(engine.isCapturing ? "Aktif: \(engine.micName)" : "Mikrofon tidak aktif").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Peredam bising & peredam gema Apple (voice processing)", isOn: $engine.settings.voiceProcessing)
                Text("Membantu di ruangan bising atau saat memakai speaker. Pada beberapa webcam USB bisa membuat suara lebih pelan; matikan bila deteksi memburuk.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Card("Uji & kalibrasi", symbol: "waveform.badge.magnifyingglass") {
                HStack(alignment: .center, spacing: 20) {
                    VoiceVisualizer(level: engine.micLevel, threshold: engine.vadThreshold, active: engine.isCapturing, bars: 24).frame(width: 200)
                    VStack(alignment: .leading, spacing: 6) {
                        LevelBar(level: engine.micLevel, threshold: engine.vadThreshold)
                        Text(String(format: "Level %.0f dBFS · ambang suara %.0f dBFS", engine.micLevel, engine.vadThreshold))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if !engine.isCapturing {
                        Button("Test Microphone") { Task { await engine.startListening() } }
                    }
                    Button(engine.isCalibrating ? "Diam sebentar…" : "Kalibrasi (3 detik hening)") {
                        Task { calibrationResult = await engine.calibrate() }
                    }
                    .disabled(engine.isCalibrating)
                }
                if !calibrationResult.isEmpty { Text(calibrationResult).font(.callout) }
                if engine.settings.calibratedNoiseFloorDB < 0 {
                    Text(String(format: "Kebisingan tersimpan: %.0f dBFS", engine.settings.calibratedNoiseFloorDB)).font(.caption).foregroundStyle(.secondary)
                }
            }

            Card("Speaker", symbol: "speaker.wave.2") {
                let outs = AudioDevices.outputs()
                ForEach(outs) { d in
                    HStack {
                        Text(d.name)
                        Spacer()
                        Text(d.transport + (d.id == AudioDevices.defaultOutputID() ? " · default" : "")).foregroundStyle(.secondary)
                    }.font(.callout)
                }
                Text("ChatGPT memakai speaker default macOS. Ganti di Pengaturan Sistem > Suara.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { engine.refreshDevices() }
    }
}

struct LevelBar: View {
    let level: Float
    let threshold: Float
    var body: some View {
        GeometryReader { g in
            let norm = CGFloat(max(0, min(1, (level + 90) / 90)))
            let th = CGFloat(max(0, min(1, (threshold + 90) / 90)))
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(level >= threshold ? Color.green : Color.accentColor).frame(width: g.size.width * norm)
                Rectangle().fill(Color.orange).frame(width: 2).offset(x: g.size.width * th)
            }
        }
        .frame(height: 10)
        .frame(maxWidth: 360)
    }
}

struct AlwaysOnView: View {
    @EnvironmentObject var engine: LarasEngine
    @State private var loginStatus = LoginItem.statusText
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Always On & Pintasan", subtitle: "Untuk Mac mini yang menyala sepanjang hari. Layar boleh mati; Laras tetap mendengarkan selama Mac tidak tidur.")

            Card("Berjalan terus", symbol: "bolt.circle") {
                Toggle("Buka Hey Laras saat login", isOn: Binding(
                    get: { LoginItem.isEnabled },
                    set: { on in loginError = LoginItem.set(on); loginStatus = LoginItem.statusText }))
                Text("Status: \(loginStatus)").font(.caption).foregroundStyle(.secondary)
                if let e = loginError { Text(e).font(.caption).foregroundStyle(.red) }
                Toggle("Mulai mendengarkan saat aplikasi dibuka", isOn: $engine.settings.listenOnLaunch)
                Toggle("Always On: cegah Mac tidur otomatis", isOn: $engine.settings.alwaysOn)
                Text("Memakai power assertion resmi macOS (seperti aplikasi pemutar video). Layar tetap boleh mati untuk hemat listrik. Wake word tidak bisa membangunkan Mac yang benar-benar tidur.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Card("Saat Mac terkunci", symbol: "lock") {
                Text("Laras tetap mendengarkan bila macOS mengizinkan. Kalau Anda memanggil saat Mac terkunci, Laras memberi tahu lewat suara agar membuka kunci, menyimpan permintaan sementara, lalu membuka ChatGPT setelah Mac dibuka. Laras tidak menyimpan password Mac dan tidak menjalankan tindakan sensitif saat terkunci.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Simpan permintaan selama")
                    TextField("", value: $engine.settings.lockedRequestMinutes, format: .number).frame(width: 50).textFieldStyle(.roundedBorder)
                    Text("menit")
                }
            }

            Card("Umpan balik", symbol: "speaker.wave.1") {
                Toggle("Bunyi saat wake word terdeteksi", isOn: $engine.settings.activationSound)
                Toggle("Pemberitahuan suara (mis. saat Mac terkunci atau terjadi error)", isOn: $engine.settings.spokenFeedback)
                HStack {
                    Text("Jeda sebelum mendengarkan lagi")
                    Slider(value: $engine.settings.resumeDelaySeconds, in: 0.5...5, step: 0.5)
                    Text(String(format: "%.1f dtk", engine.settings.resumeDelaySeconds)).monospacedDigit().frame(width: 54)
                }
            }

            Card("Pintasan global", symbol: "command") {
                ShortcutField(title: "Panggil Laras (buka ChatGPT Voice)", text: $engine.settings.hotkeyActivate)
                ShortcutField(title: "Kembali ke standby", text: $engine.settings.hotkeyStandby)
                Text("Format: opt+cmd+l, ctrl+shift+space, dan seterusnya. Pintasan ini tidak butuh izin tambahan.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ShortcutField: View {
    let title: String
    @Binding var text: String
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("", text: $text).textFieldStyle(.roundedBorder).frame(width: 170)
            Image(systemName: KeyShortcut.parse(text) != nil ? "checkmark.circle" : "xmark.circle")
                .foregroundStyle(KeyShortcut.parse(text) != nil ? .green : .red)
        }
    }
}
