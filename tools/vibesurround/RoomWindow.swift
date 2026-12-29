/* ★★ 12-29 THE ROOM PICTURE ON ITS OWN (Stuart: "can we make this bit a MacOS widget so I dont have to have the full settings open to see it"): a real widget is redrawn a few times an
 * hour, so this is a small window that looks like one. The figures are Steer's viz() (20 bands, whole room + a ring each for the surrounds and heights); drawn with layers the graphics
 * chip moves, nothing repainted, asleep when nothing plays or it is covered. The dots wait for the headphones' delay: they show what is HEARD now. */
import SwiftUI
import AppKit
import Accelerate
import Combine
import AVFoundation

/** the window: glass, no title bar, dragged anywhere, any size; right-click for its choices */
@MainActor final class RoomWindow: NSObject, NSWindowDelegate, ObservableObject { static let shared = RoomWindow(); private let d = UserDefaults.standard; private var win: NSPanel?, pic: RoomPic?, link: CADisplayLink?, subs = [AnyCancellable](), still = 0
  @Published var shown = UserDefaults.standard.bool(forKey: "roomWin") { didSet { guard shown != oldValue else { return }; d.set(shown, forKey: "roomWin"); shown ? open() : close() } }
  @Published var onTop = UserDefaults.standard.object(forKey: "roomTop") as? Bool ?? true { didSet { d.set(onTop, forKey: "roomTop"); level() } }
  var both: Bool { get { d.object(forKey: "roomBoth") as? Bool ?? true } set { d.set(newValue, forKey: "roomBoth"); pic?.both = newValue; if let w = win { shape(w); var f = w.frame; f.size = newValue ? NSSize(width: f.height * 1.62, height: f.height) : NSSize(width: f.height * 0.87, height: f.height); w.setFrame(f, display: true) } } }
  private func shape(_ w: NSPanel) { w.contentAspectRatio = both ? NSSize(width: 1.62, height: 1) : NSSize(width: 0.87, height: 1); w.contentMinSize = both ? NSSize(width: 420, height: 259) : NSSize(width: 226, height: 260) }
  private func level() { win?.isFloatingPanel = onTop; win?.level = onTop ? .floating : .normal
    win?.collectionBehavior = onTop ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle] : [.managed, .participatesInCycle, .fullScreenAuxiliary]; front() }   // .managed: Exposé shows it   // ★ 12-29 not on the desktop itself (Stuart: "disappears fully"): his windows fill the screen and hid it for good
  /** as the menu opens: an ordinary window that went under others comes back */
  func front() { win?.orderFrontRegardless() }
  func start() { if shown { open() } }
  static func body(_ p: RoomPic) -> NSView { let g = NSVisualEffectView(); g.material = .hudWindow; g.blendingMode = .behindWindow; g.state = .active; g.appearance = NSAppearance(named: .darkAqua); g.wantsLayer = true; g.layer?.cornerRadius = 20; g.layer?.cornerCurve = .continuous; g.layer?.masksToBounds = true
    let t = NSView(frame: g.bounds); t.wantsLayer = true; t.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.72).cgColor; t.autoresizingMask = [.width, .height]; g.addSubview(t)   // dark over any wallpaper: the colours are made for it
    p.autoresizingMask = [.width, .height]; g.addSubview(p); return g }
  private func open() { guard win == nil else { return }; let s = Surround.shared, p = RoomPic(RoomSense(s.place)); p.both = both; let sz = both ? NSSize(width: 520, height: 321) : NSSize(width: 279, height: 321)
    let w = Pane(contentRect: NSRect(origin: .zero, size: sz), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true; w.isMovableByWindowBackground = true; w.hidesOnDeactivate = false; w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]; w.title = "VibeSurround room"
    let g = Self.body(p); w.contentView = g; p.frame = g.bounds; shape(w); w.delegate = self; win = w; pic = p; level()
    if !w.setFrameUsingName("room") || !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(w.frame) }), let v = NSScreen.main?.visibleFrame { w.setFrame(NSRect(x: v.maxX - sz.width - 20, y: v.minY + 20, width: sz.width, height: sz.height), display: true) }; w.setFrameAutosaveName("room")
    w.menus = { [weak self] in self?.menu() ?? NSMenu() }; w.orderFrontRegardless()
    let l = p.displayLink(target: self, selector: #selector(beat)); l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30); l.add(to: .main, forMode: .common); link = l
    subs = [s.$playing.sink { [weak self] v in if v { self?.wake() } }, s.$yielded.sink { [weak self] _ in DispatchQueue.main.async { self?.wake() } }, s.$made.sink { [weak self] _ in DispatchQueue.main.async { self?.again() } }]; wake() }
  private func close() { link?.invalidate(); link = nil; subs = []; win?.orderOut(nil); win = nil; pic = nil }
  /** another room: the speakers may stand elsewhere */
  private func again() { guard let p = pic, let w = win, let g = w.contentView else { return }; let q = RoomPic(RoomSense(Surround.shared.place)); q.both = both; q.frame = p.frame; q.autoresizingMask = p.autoresizingMask; g.replaceSubview(p, with: q); pic = q; link?.invalidate(); let l = q.displayLink(target: self, selector: #selector(beat)); l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30); l.add(to: .main, forMode: .common); link = l; wake() }
  private func wake() { still = 0; if win?.occlusionState.contains(.visible) ?? false || still == 0 { link?.isPaused = false } }
  func windowDidChangeOcclusionState(_ n: Notification) { if win?.occlusionState.contains(.visible) == true { wake() } else { link?.isPaused = true } }
  @objc private func beat() { guard let p = pic else { return }; let s = Surround.shared
    if s.yielded || !s.playing { if still == 0 { p.note = s.yielded ? "Settings are open: the picture is there" : "" }; still += 1; if s.yielded || still > 60 { p.sense.clear(); p.note = s.yielded ? "Settings are open: the picture is there" : "Nothing playing"; p.show(true); link?.isPaused = true; return } } else { still = 0; p.note = "" }
    p.sense.step(s.core, s.heardLag); p.show() }
  private func menu() -> NSMenu { let m = NSMenu(); func add(_ t: String, _ on: Bool?, _ f: Selector) { let i = NSMenuItem(title: t, action: f, keyEquivalent: ""); i.target = self; if let on { i.state = on ? .on : .off }; m.addItem(i) }
    add("Keep on top of other windows", onTop, #selector(mTop)); add("Show the side view too", both, #selector(mBoth)); m.addItem(.separator()); add("Close", nil, #selector(mClose)); return m }
  @objc private func mTop() { onTop.toggle() }; @objc private func mBoth() { both.toggle() }; @objc private func mClose() { shown = false }
  final class Pane: NSPanel { var menus: (() -> NSMenu)?; override var canBecomeKey: Bool { false }
    override func rightMouseDown(with e: NSEvent) { if let m = menus?(), let v = contentView { NSMenu.popUpContextMenu(m, with: e, for: v) } } } }

/** test: a file through the engine in virtual time, pictures of the window at the seconds asked, and what a picture costs. No sound card, no sound */
@MainActor func roomTest(_ i: String, _ room: String, _ out: String) { guard let f = RoomFile.read(URL(fileURLWithPath: room)), let a = try? AVAudioFile(forReading: URL(fileURLWithPath: i)), let b = AVAudioPCMBuffer(pcmFormat: a.processingFormat, frameCapacity: AVAudioFrameCount(a.length)), (try? a.read(into: b)) != nil, let d = b.floatChannelData else { print("cannot read"); return }
  let k = LiveCore(), n = Int(b.frameLength), ch = Int(b.format.channelCount); f.statics(); k.foldC = f.foldC; k.set(f.sur.spectra(0, 5, clear: true, away: 10), f.st.spectra(0, 5, clear: false, up: true), LiveUp(f.up)); let pl = RoomPlace(f.about); print("speakers", pl.s.map { String(format: "%@(%.2f %.2f %.2f %.1f)", $0.name, $0.x, $0.y, $0.z, 10 * log10($0.g2)) }.joined(separator: " "), "sub", 10 * log10(pl.sub2))
  var subs = [(Float, Float, CGFloat)]()
  for (nm, both, sz) in [("both", true, NSSize(width: 520, height: 321)), ("above", false, NSSize(width: 279, height: 321)), ("small", true, NSSize(width: 420, height: 259))] { let s = RoomSense(pl), p = RoomPic(s); p.both = both; p.frame = NSRect(origin: .zero, size: sz); p.layout(); var x = [Float](repeating: 0, count: 1600 * ch), j = 0, m = 0, cost = 0.0; var l = [Float](repeating: 0, count: 1600), r = l
    while j + 1600 <= n { for q in 0..<1600 { for c in 0..<ch { x[q * ch + c] = d[c][j + q] } }; k.feed(x, ch, 1600); k.pull(&l, &r, 1, 1600, 48000); j += 1600; let t = CFAbsoluteTimeGetCurrent(); s.step(k, 4000); p.show(); cost += CFAbsoluteTimeGetCurrent() - t; m += 1; if nm == "both" { subs.append((s.sub, s.top, p.subHeat)) }
      if m % 90 == 0, m <= 270, let g = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(sz.width) * 2, pixelsHigh: Int(sz.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) { let c = NSGraphicsContext(bitmapImageRep: g)!.cgContext; c.setFillColor(CGColor(gray: 0.17, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 4000, height: 4000)); c.scaleBy(x: 2, y: 2); p.layer!.render(in: c); try? g.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/room-\(nm)-\(m / 30)s.png")) } }
    print(nm, String(format: "%.3f ms a picture = %.1f %% of a core at 30 a second · mode %d · ", cost / Double(m) * 1000, cost / Double(m) * 3000, k.mode), s.words) }
  /* the subwoofer's ring second by second: its own level, the loudest thing then, and how hot it is drawn (0.8 up is red) */
  for q in stride(from: 0, to: subs.count - 29, by: 30) { let w = subs[q..<(q + 30)]; print(String(format: "SUB %2ds  level %6.1f  loudest %6.1f  heat %.2f…%.2f", q / 30, w.map(\.0).max()!, w.map(\.1).max()!, w.map(\.2).min()!, w.map(\.2).max()!)) } }
