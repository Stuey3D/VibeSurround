import AppKit
import Security
import ServiceManagement

/** ★ 12-30 UNINSTALL (for 1.0): all of it from one menu item and one password. Nothing is touched until the password is given. The sound service is never restarted here: the card, its file gone, leaves with the Mac's next restart */
@MainActor enum Uninstall { static let ME = "net.vibesdr.vibesurround"; private(set) static var gone = false
  static func ask() { guard !gone else { return }; NSApp.activate(ignoringOtherApps: true); let a = NSAlert(); a.alertStyle = .warning; a.messageText = "Uninstall VibeSurround?"
    a.informativeText = "This removes the app, its sound card and its settings. It asks for your Mac password, and your Mac needs a restart afterwards."
    let own = !Rooms.names().isEmpty || Rooms.hasUnsaved, keep = NSButton(checkboxWithTitle: "Keep my saved rooms, in case I install it again", target: nil, action: nil); keep.state = .on; if own { keep.sizeToFit(); a.accessoryView = keep }
    a.addButton(withTitle: "Uninstall").hasDestructiveAction = true; let c = a.addButton(withTitle: "Cancel"); a.buttons[0].keyEquivalent = ""; c.keyEquivalent = "\u{1b}"
    if a.runModal() == .alertFirstButtonReturn { go(keep: own && keep.state == .on) } }
  /** ★★ 12-30 macOS's own password box, in our name and words, for a small signed program. An AppleScript with a password got "Apple could not verify this script is free of malware",
   *  and the Trash refused without asking (513). AuthorizationExecuteWithPrivileges is old but works (his test, macOS 27); Swift hides it, so it is looked up by name */
  nonisolated private static func remove(_ tool: String) -> (ok: Bool, cancelled: Bool, why: String) { typealias Run = @convention(c) (AuthorizationRef, UnsafePointer<CChar>, AuthorizationFlags, UnsafePointer<UnsafeMutablePointer<CChar>?>, UnsafeMutablePointer<UnsafeMutablePointer<FILE>?>?) -> OSStatus
    guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "AuthorizationExecuteWithPrivileges") else { return (false, false, "no way to ask") }; let run = unsafeBitCast(f, to: Run.self)
    var r: AuthorizationRef?; guard AuthorizationCreate(nil, nil, [], &r) == errAuthorizationSuccess, let r else { return (false, false, "no way to ask") }; defer { AuthorizationFree(r, [.destroyRights]) }
    let say = strdup("VibeSurround will be removed from this Mac, with its sound card.")!, right = strdup(kAuthorizationRightExecute)!, key = strdup(kAuthorizationEnvironmentPrompt)!; defer { free(say); free(right); free(key) }
    var word = AuthorizationItem(name: UnsafePointer(key), valueLength: strlen(say), value: say, flags: 0), want = AuthorizationItem(name: UnsafePointer(right), valueLength: 0, value: nil, flags: 0)
    let s = withUnsafeMutablePointer(to: &word) { w in withUnsafeMutablePointer(to: &want) { x in var e = AuthorizationEnvironment(count: 1, items: w), q = AuthorizationRights(count: 1, items: x); return AuthorizationCopyRights(r, &q, &e, [.interactionAllowed, .extendRights, .preAuthorize], nil) } }
    guard s == errAuthorizationSuccess else { return (false, s == errAuthorizationCanceled, "password: \(s)") }
    var out: UnsafeMutablePointer<FILE>?; let none: [UnsafeMutablePointer<CChar>?] = [nil], t = run(r, tool, [], none, &out); guard t == errAuthorizationSuccess, let out else { return (false, t == errAuthorizationCanceled, "start: \(t)") }
    var text = "", b = [CChar](repeating: 0, count: 256); while fgets(&b, 256, out) != nil { text += String(cString: b) }; fclose(out); return (text.contains("removed"), false, text.trimmingCharacters(in: .whitespacesAndNewlines)) }
  private static func go(keep: Bool) { gone = true; let login = SMAppService.mainApp.status == .enabled, icon = NSApp.applicationIconImage, tool = Bundle.main.bundlePath + "/Contents/MacOS/VibeSurround Remover"; if login { try? SMAppService.mainApp.unregister() }
    DispatchQueue.global().async { let r = remove(tool); DispatchQueue.main.async { MainActor.assumeIsolated { vlog("uninstall: \(r.ok) \(r.why)"); if r.cancelled { gone = false; if login { try? SMAppService.mainApp.register() } } else { done(r.ok, keep, login, icon) } } } } }
  private static func done(_ ok: Bool, _ keep: Bool, _ login: Bool, _ icon: NSImage?) { let a = NSAlert(); a.icon = icon; NSApp.activate(ignoringOtherApps: true)
    guard ok else { gone = false; if login { try? SMAppService.mainApp.register() }; Surround.shared.reconcile(); a.messageText = "VibeSurround was not uninstalled"; a.informativeText = "Something could not be removed. You can try again from the menu."; a.runModal(); return }
    Surround.shared.quit(); let t = Date(); while !NSRunningApplication.runningApplications(withBundleIdentifier: TUNER).isEmpty && Date().timeIntervalSince(t) < 3 { RunLoop.main.run(until: Date() + 0.1) }   // Settings saves as it closes: wait, then clear
    let home = FileManager.default.homeDirectoryForCurrentUser; clean(home, keep: keep, ids: [ME, TUNER])
    a.messageText = "VibeSurround is uninstalled"; a.informativeText = "Restart your Mac to finish." + (keep ? " Your saved rooms are kept, and come back if you install it again." : ""); a.runModal(); clean(home, keep: keep, ids: [ME, TUNER]); exit(0) }   // twice: the log may have been written to in between
  /** what the two programs keep in someone's own folder; nothing else is looked at */
  static func clean(_ home: URL, keep: Bool, ids: [String]) { let f = FileManager.default, L = home.appendingPathComponent("Library"), S = L.appendingPathComponent("Application Support/VibeSurround")
    if keep { for n in ["log.txt", "Room.vibesurround"] { try? f.removeItem(at: S.appendingPathComponent(n)) } } else { try? f.removeItem(at: S) }
    for i in ids { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults"); p.arguments = ["delete", i]; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; if home == f.homeDirectoryForCurrentUser || i.hasPrefix("net.vibesdr.chk.") { try? p.run(); p.waitUntilExit() }
      for x in ["Preferences/\(i).plist", "Caches/\(i)", "HTTPStorages/\(i)", "Saved Application State/\(i).savedState"] { try? f.removeItem(at: L.appendingPathComponent(x)) } } } }
