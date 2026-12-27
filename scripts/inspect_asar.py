#!/usr/bin/env python3
"""Mencari potongan teks di hasil ekstrak app.asar ChatGPT (hanya membaca)."""
import os, re, sys, json
root, out = sys.argv[1], sys.argv[2]
needles = ["composer.startVoiceMode", "realtimeVoice.endCall", "\"realtimeVoice\")", "sh(\"realtimeVoice",
           "New voice chat", "New Realtime Voice Chat", "realtimeVoice.toggle", "startVoiceMode",
           "codex://launch", "destination", "voice-chat", "new-voice", "\"voice\"===", "Start voice", "End voice",
           "startVoice:", "Ctrl+Shift+V", "voiceMode", "Voice mode", "aria-label\":\"Voice", "Voice chat",
           "openNativeCompanion", "kind:\"newThread\"", "realtimeVoiceHotkey", "registrationHotkey"]
files = []
for d, _, fs in os.walk(root):
    if "node_modules" in d: continue
    for f in fs:
        if f.endswith((".js", ".mjs", ".cjs", ".json")): files.append(os.path.join(d, f))
res = {n: [] for n in needles}
for p in files:
    try: s = open(p, encoding="utf-8", errors="ignore").read()
    except Exception: continue
    for n in needles:
        i = 0; c = 0
        while c < 6:
            j = s.find(n, i)
            if j < 0: break
            res[n].append((os.path.relpath(p, root), s[max(0, j-500): j+700].replace("\n", " ")))
            i = j + len(n); c += 1
with open(out, "w") as o:
    o.write("files: %d\n" % len(files))
    for n, hits in res.items():
        o.write("\n######## %s (%d)\n" % (n, len(hits)))
        seen = set()
        for f, t in hits[:8]:
            if t in seen: continue
            seen.add(t); o.write("-- %s\n%s\n" % (f, t))
    # Menu asli bahasa Inggris dan Indonesia.
    for loc in ("en-US.json", "en.json", "id-ID.json", "id.json"):
        p = os.path.join(root, "native-menu-locales", loc)
        if os.path.exists(p):
            o.write("\n######## native-menu-locales/%s\n" % loc); o.write(open(p, encoding="utf-8").read()[:20000])
    # Berkas terjemahan UI yang berisi kata voice.
    for p in files:
        b = os.path.basename(p)
        if re.match(r"(en|en-US|id|id-ID)\.json$", b) and "native-menu" not in p:
            try: d = json.load(open(p, encoding="utf-8"))
            except Exception: continue
            if isinstance(d, dict):
                ks = {k: v for k, v in d.items() if isinstance(v, str) and re.search(r"voice|suara", k + " " + v, re.I)}
                if ks:
                    o.write("\n######## %s (%d)\n" % (os.path.relpath(p, root), len(ks)))
                    for k, v in list(ks.items())[:200]: o.write("%s = %s\n" % (k, v))
    o.write("\n######## daftar file locale\n")
    for p in files:
        if re.search(r"/(locales?|i18n|lang|messages)/", p): o.write(os.path.relpath(p, root) + "\n")
