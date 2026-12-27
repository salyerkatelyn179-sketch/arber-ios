# Yerba — native iPhone app (no Mac required)


Your agent as a real iOS app: Yerba orb animation (WKWebView + WebGL shader),
hold-to-talk dictation (`SFSpeechRecognizer`), on-device brain (Apple Foundation
Models via your v0.3 `Brain.swift` / `AppleLocalProvider.swift`), and replies
spoken by your Yerba voice server (`/api/speak`) via `AVAudioPlayer`.

**Honest status: this has NOT been compiled.** It was assembled on a Linux box
with no Xcode. The Swift is written to be syntactically plausible and uses only
documented APIs, but the first GitHub Actions run is the real compile test —
expect possibly a round or two of small fixes from compiler errors. Foundation
Models requires **iOS 26+, Apple Intelligence enabled, and the system model
downloaded** on the phone; if unavailable, the app reports an error instead of
falling back to a remote model (by design, from your v0.3 code).

## How it works

```
Hold sphere ──► SFSpeechRecognizer (on-device) ──► Brain (Foundation Models, local)
                                                          │ reply text + prosody
Release ──────► send transcript                           ▼
                                          POST {text} ──► your Yerba /api/speak (Modal)
                                                          │ audio/mpeg
Orb states: listening → generating (4-pill morph) → speaking → ready
```

Memory (turns + explicit corrections) is stored only on the phone, file-protected,
excluded from backup. The only network call is reply text to your own voice server.

## Build it free with GitHub Actions (no Mac)

1. Create a **public** GitHub repo (public repos get free macOS runner minutes;
   private repos burn paid minutes at 10× rate).
2. Push this whole `yerba-ios/` folder to it:
   ```bash
   cd yerba-ios
   git init && git add -A && git commit -m "Yerba iOS"
   git branch -M main
   git remote add origin https://github.com/<you>/<repo>.git
   git push -u origin main
   ```
3. The **Build Yerba iOS** workflow runs automatically (or Actions tab → Run workflow).
   It installs XcodeGen, generates `Yerba.xcodeproj` from `project.yml`, builds
   unsigned, and uploads **`Yerba-unsigned.ipa`** as an artifact.
4. Download the artifact from the workflow run page and unzip it to get the `.ipa`.

## Install on your iPhone

### Option A — SideStore / AltStore with a free Apple ID (free, 7-day refresh)
1. Install **SideStore** (sidestore.io) or **AltStore** (altstore.io) — both need a
   one-time setup; SideStore can refresh on-device over Wi-Fi after that.
2. Sideload `Yerba-unsigned.ipa` with your free Apple ID. The tool re-signs it with
   your personal certificate.
3. **Caveat:** free Apple ID signatures expire every **7 days**; the app stops
   launching until refreshed (SideStore/AltStore can auto-refresh on Wi-Fi).
   Free accounts are also limited to 3 sideloaded apps at a time.
4. First launch: allow Microphone + Speech Recognition when prompted.
   Settings → Apple Intelligence & Siri must be on, with the model downloaded.

### Option B — Apple Developer Program + TestFlight ($99/yr)
Enroll, create the app in App Store Connect, and extend the workflow to archive +
upload with your signing certificate/API key as GitHub secrets. Builds last 90 days
per TestFlight upload, no 7-day refresh, installable by link. This is the
"it just works" path if the free refresh dance gets old.

### Option C — PWA fallback (zero install friction)
The webpage version (`yerba-talk-web/index.html`) added to the Home Screen from
Safari: same orb, same Yerba voice, hold-to-talk where Safari allows dictation —
but no local Foundation Models brain (a webpage can't access it) and replies come
by paste. Good stopgap while the native build is sorted.

## Project layout

```
project.yml                  XcodeGen spec (iOS 26 deployment target)
.github/workflows/build-ios.yml
Yerba/
  YerbaApp.swift             SwiftUI shell, wiring, local memory store
  Brain.swift                your v0.3 brain (+ onReply callback hook)
  AppleLocalProvider.swift   your v0.3 Foundation Models provider, unchanged
  SpeechInput.swift          hold-to-talk SFSpeechRecognizer
  YerbaTTS.swift             POST /api/speak, chunked, AVAudioPlayer queue
  OrbView.swift              WKWebView orb + JS bridge
  Resources/orb.html         your animation CSS/JS/markup, inlined
```

## Known uncertainties to verify on first build/run

- `macos-26` runner / Xcode 26 availability on GitHub Actions; if the label fails,
  check the runner images page and adjust (an older SDK cannot compile
  `FoundationModels`).
- Foundation Models API surface (`SystemLanguageModel`, `LanguageModelSession`,
  `@Generable`) as used in your v0.3 code — taken as-is from your source.
- `AVAudioApplication.requestRecordPermission()` (iOS 17+) vs the older
  `AVAudioSession` API — the newer one is used.
- Whether the final speech transcript needs a short settle delay after release
  before sending (partial results may still refine).
- App icon is empty; add an asset catalog later if you care.
