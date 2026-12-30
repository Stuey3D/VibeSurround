import AppKit
import SwiftUI

/** 12-30, for 1.0: the About and Welcome windows. Nothing here goes online by itself: the version link only opens the browser */
@MainActor enum Extras { static let home = URL(string: "https://github.com/Stuey3D/VibeSurround")!, releases = home.appendingPathComponent("releases/latest"); private static var open = [String: NSWindow]()
  static func show(_ title: String, _ v: some View) { NSApp.activate(ignoringOtherApps: true); if let w = open[title], w.isVisible { w.makeKeyAndOrderFront(nil); return }
    let w = NSWindow(contentViewController: NSHostingController(rootView: v)); w.title = title; w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false; w.center(); open[title] = w; w.makeKeyAndOrderFront(nil) }
  static func about() { show("About VibeSurround", About()) }
  static func welcome() { UserDefaults.standard.set(true, forKey: "welcomed"); show("Welcome to VibeSurround", Welcome { open["Welcome to VibeSurround"]?.close() }) }
  /** the first start: an app with only a menu bar icon looks as if nothing happened */
  static func first() { if !UserDefaults.standard.bool(forKey: "welcomed") { welcome() } } }

struct Welcome: View { @ObservedObject var s = Surround.shared; var done: () -> Void
  private func step(_ icon: String, _ t: String, _ x: String) -> some View { HStack(alignment: .top, spacing: 12) { (icon == "bar" ? Image(nsImage: BarIcon.on) : Image(systemName: icon)).font(.title2).frame(width: 30).foregroundStyle(.tint); VStack(alignment: .leading, spacing: 2) { Text(t).font(.headline); Text(x).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } } }
  var body: some View { VStack(alignment: .leading, spacing: 16) { Text("Your headphones, as a room full of speakers").font(.title2).bold()
    step("headphones", "1. Put your headphones on", "Any headphones work. Turn off their own spatial audio, so the sound is not placed in a room twice.")
    step("play.circle", "2. Play something", "Films and Atmos music play in the room. Stereo is spread around you, or choose Passthrough to leave it alone.")
    step("bar", "3. Find it in the menu bar", "Everything is behind the speaker with headphones at the top of the screen. VibeSurround does not use the microphone.")
    if s.installing || !s.status.isEmpty && !s.hasCard { Text(s.status).font(.callout).foregroundStyle(.orange) }
    HStack { Spacer(); if !s.hasCard { Button("Close", action: done); if !CA.waiting { Button("Install the sound card") { s.installer() }.buttonStyle(.borderedProminent).disabled(s.installing) } } else { Button("Done", action: done).buttonStyle(.borderedProminent) } } }.padding(22).frame(width: 440) } }

struct About: View { private let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  private func file(_ n: String) { if let u = Bundle.main.url(forResource: n, withExtension: n == "LICENSE" ? nil : "txt") { NSWorkspace.shared.open([u], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: NSWorkspace.OpenConfiguration()) } }
  var body: some View { VStack(alignment: .leading, spacing: 12) { HStack(spacing: 12) { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56); VStack(alignment: .leading) { Text("VibeSurround").font(.title2).bold(); Text("Version \(v)").foregroundStyle(.secondary) } }
    Text("Free software under the GNU GPL, version 3. It comes with no warranty.").fixedSize(horizontal: false, vertical: true)
    Text("The sound card is a modified version of BlackHole by Existential Audio, GPL-3.0. They did not make this version and do not support it.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    Text("The head measurements are from the SADIE II database, University of York, Apache License 2.0, adapted for VibeSurround.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    Text("Undecoded Dolby Atmos is decoded with OpenJOC, Apache License 2.0, slightly changed for VibeSurround. VibeSurround is not made, approved or supported by Dolby.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    HStack { Button("Source code") { NSWorkspace.shared.open(Extras.home) }; Button("GPL licence") { file("LICENSE") }; Button("SADIE II licence") { file("SADIE-II") }; Button("OpenJOC licence") { file("OpenJOC") } } }.padding(22).frame(width: 420) } }
