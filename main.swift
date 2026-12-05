// spotify-liked: F4 saves the current Spotify track to Liked Songs while Spotify is running.
//   spotify-liked login <client_id>   one-time OAuth (PKCE) login
//   spotify-liked                     run the agent (started by launchd)
import AppKit
import Carbon
import CryptoKit
import Network

let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/spotify-liked")
let tokenFile = support.appendingPathComponent("token.json")
let redirect = "http://127.0.0.1:8898/callback"
let spotifyBundle = "com.spotify.client"

func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

// MARK: token storage
struct Tok: Codable { var client_id: String; var refresh_token: String; var access_token: String?; var expires: Double? }
func loadTok() -> Tok? { (try? Data(contentsOf: tokenFile)).flatMap { try? JSONDecoder().decode(Tok.self, from: $0) } }
func saveTok(_ t: Tok) {
    try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    try? JSONEncoder().encode(t).write(to: tokenFile)
    chmod(tokenFile.path, 0o600)
}

func form(_ d: [String: String]) -> Data {
    d.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)" }
        .joined(separator: "&").data(using: .utf8)!
}
func tokenRequest(_ body: [String: String]) -> [String: Any]? {
    var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
    r.httpMethod = "POST"; r.httpBody = form(body)
    r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    let sem = DispatchSemaphore(value: 0); var out: [String: Any]?
    URLSession.shared.dataTask(with: r) { d, _, _ in
        out = d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }; sem.signal()
    }.resume(); sem.wait(); return out
}

func accessToken() -> String? {
    guard var t = loadTok() else { log("not logged in"); return nil }
    if let a = t.access_token, let e = t.expires, e > Date().timeIntervalSince1970 + 60 { return a }
    guard let j = tokenRequest(["grant_type": "refresh_token", "refresh_token": t.refresh_token, "client_id": t.client_id]),
          let a = j["access_token"] as? String else { log("refresh failed"); return nil }
    t.access_token = a
    t.expires = Date().timeIntervalSince1970 + ((j["expires_in"] as? Double) ?? 3600)
    if let r = j["refresh_token"] as? String { t.refresh_token = r }
    saveTok(t); return a
}

// MARK: login
func b64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}
func login(_ clientID: String) {
    var bytes = [UInt8](repeating: 0, count: 48); _ = SecRandomCopyBytes(kSecRandomDefault, 48, &bytes)
    let verifier = b64url(Data(bytes))
    let challenge = b64url(Data(SHA256.hash(data: verifier.data(using: .utf8)!)))
    var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
    c.queryItems = [.init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
                    .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: "user-library-modify user-library-read"),
                    .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge)]
    let listener = try! NWListener(using: .tcp, on: 8898)
    listener.newConnectionHandler = { conn in
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, _, _ in
            let req = String(decoding: d ?? Data(), as: UTF8.self)
            let path = req.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let code = URLComponents(string: "http://x" + path)?.queryItems?.first { $0.name == "code" }?.value
            var msg = "Login failed. Check the terminal."
            if let code, let j = tokenRequest(["grant_type": "authorization_code", "code": code, "redirect_uri": redirect,
                                               "client_id": clientID, "code_verifier": verifier]),
               let rt = j["refresh_token"] as? String {
                saveTok(Tok(client_id: clientID, refresh_token: rt, access_token: j["access_token"] as? String,
                            expires: Date().timeIntervalSince1970 + ((j["expires_in"] as? Double) ?? 3600)))
                msg = "Logged in. You can close this tab."
                print("Logged in.")
            } else if code != nil { print("Token exchange failed") }
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n\(msg)"
            conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in
                conn.cancel(); if code != nil { exit(0) } })
        }
    }
    listener.start(queue: .main)
    print("Opening browser to log in…")
    NSWorkspace.shared.open(c.url!)
    dispatchMain()
}

// MARK: agent
var currentTrack: String?   // spotify:track:…
var hotKeyRef: EventHotKeyRef?

// Raycast-style HUD: 52pt capsule, glass material, bottom-center, non-activating, click-through.
var hud: NSPanel?
var hudHide: DispatchWorkItem?
func notify(_ text: String, symbol: String = "heart.fill") {
    DispatchQueue.main.async {
        hud?.orderOut(nil)
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let label = NSTextField(labelWithString: text)
        label.font = font; label.textColor = .labelColor
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!)
        icon.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
        icon.contentTintColor = symbol == "heart.fill" ? .systemPink : .secondaryLabelColor
        let textW = ceil(label.intrinsicContentSize.width)
        let w = min(500, 15 + 22 + 12 + textW + 24), h: CGFloat = 52
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let f = screen.visibleFrame
        let panel = NSPanel(contentRect: NSRect(x: f.midX - w / 2, y: f.minY + 80, width: w, height: h),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        fx.material = .hudWindow; fx.blendingMode = .behindWindow; fx.state = .active
        fx.wantsLayer = true; fx.layer?.cornerRadius = h / 2; fx.layer?.masksToBounds = true
        icon.frame = NSRect(x: 15, y: (h - 22) / 2, width: 22, height: 22)
        label.frame = NSRect(x: 15 + 22 + 12, y: (h - label.intrinsicContentSize.height) / 2,
                             width: textW, height: label.intrinsicContentSize.height)
        fx.addSubview(icon); fx.addSubview(label)
        panel.contentView = fx
        panel.alphaValue = 0; panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        hud = panel
        hudHide?.cancel()
        let hide = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 },
                                                 completionHandler: { panel.orderOut(nil) })
        }
        hudHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: hide)
    }
}

func likeCurrent() {
    guard let uri = currentTrack, uri.hasPrefix("spotify:track:") else { notify("No track playing", symbol: "music.note"); return }
    DispatchQueue.global().async {
        guard let tok = accessToken() else { notify("Not logged in. Run: spotify-liked login <client_id>"); return }
        var c = URLComponents(string: "https://api.spotify.com/v1/me/library/contains")!
        c.queryItems = [.init(name: "uris", value: uri)]
        var check = URLRequest(url: c.url!)
        check.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        let sem = DispatchSemaphore(value: 0); var already = false
        URLSession.shared.dataTask(with: check) { d, _, _ in
            already = (d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [Bool] })?.first == true
            sem.signal()
        }.resume(); sem.wait()
        if already { notify("Already in Liked Songs", symbol: "checkmark"); return }
        c.path = "/v1/me/library"
        var r = URLRequest(url: c.url!); r.httpMethod = "PUT"
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: r) { d, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code) { notify("Added to Liked Songs"); log("liked \(uri)") }
            else { notify("Couldn't like song (\(code))"); log("error \(code): \(String(decoding: d ?? Data(), as: UTF8.self))") }
        }.resume()
    }
}

// Remap the top-row F4 (Spotlight 0x0C/0x221 on newer Macs, Launchpad 0xFF01/0x04 on older) to a real F4 only while Spotify runs.
func hidutil(_ on: Bool) {
    let map = on ? #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0xC00000221,"HIDKeyboardModifierMappingDst":0x70000003D},{"HIDKeyboardModifierMappingSrc":0xFF0100000004,"HIDKeyboardModifierMappingDst":0x70000003D}]}"#
                 : #"{"UserKeyMapping":[]}"#
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
    p.arguments = ["property", "--set", map]; p.standardOutput = FileHandle.nullDevice
    try? p.run(); p.waitUntilExit()
}

func setActive(_ on: Bool) {
    if on, hotKeyRef == nil {
        RegisterEventHotKey(UInt32(kVK_F4), 0, EventHotKeyID(signature: 0x53504c4b, id: 1),
                            GetApplicationEventTarget(), 0, &hotKeyRef)
        hidutil(true); log("active")
    } else if !on, let h = hotKeyRef {
        UnregisterEventHotKey(h); hotKeyRef = nil; hidutil(false); currentTrack = nil; log("inactive")
    }
}

func runAgent() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in likeCurrent(); return noErr }, 1, &spec, nil, nil)

    DistributedNotificationCenter.default().addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"),
                                                        object: nil, queue: .main) { n in
        if let id = n.userInfo?["Track ID"] as? String { currentTrack = id }
    }
    let ws = NSWorkspace.shared.notificationCenter
    for (name, on) in [(NSWorkspace.didLaunchApplicationNotification, true), (NSWorkspace.didTerminateApplicationNotification, false)] {
        ws.addObserver(forName: name, object: nil, queue: .main) { n in
            if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == spotifyBundle { setActive(on) }
        }
    }
    let running = !NSRunningApplication.runningApplications(withBundleIdentifier: spotifyBundle).isEmpty
    setActive(running)
    if running {  // seed current track once (playback notifications only arrive on change)
        if let s = NSAppleScript(source: "tell application \"Spotify\" to id of current track")?.executeAndReturnError(nil).stringValue {
            currentTrack = s
        }
    }
    signal(SIGTERM) { _ in hidutil(false); exit(0) }
    app.run()
}

let args = CommandLine.arguments
if args.count >= 3, args[1] == "login" { login(args[2]) } else { runAgent() }
