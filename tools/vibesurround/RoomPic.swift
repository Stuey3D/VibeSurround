/* ★★ THE ROOM PICTURE, one for the floating window and for Settings (12-29: Settings had its own, tiny, and a quarter of a core) */
import SwiftUI
import AppKit
import Accelerate

/** where the speakers of a room file are, from its own description */
struct RoomPlace { struct S { var name: String, x: CGFloat, y: CGFloat, z: CGFloat, g2: Float; var top: Bool { name.count == 3 } }
  var s: [S], sub2: Float
  static let std: [(String, Double, Double, Double, Double)] = [("L", -2.13, 0, 2.15, 0), ("R", 2.13, 0, 2.15, 0), ("C", 0, 0, 3, 0.5), ("Ls", -2, 0, 0, 0), ("Rs", 2, 0, 0, 0), ("Lb", -1.34, 0, -1.34, 1), ("Rb", 1.34, 0, -1.34, 1), ("Ltf", -0.95, 1.34, 0.95, 1), ("Rtf", 0.95, 1.34, 0.95, 1), ("Ltr", -0.95, 1.34, -0.95, 2.5), ("Rtr", 0.95, 1.34, -0.95, 2.5)]
  init(_ about: String) { var m = [String: [Double]](), sb = 7.5
    for l in about.split(separator: "\n") { let w = l.split(whereSeparator: { $0 == " " }).map(String.init)
      if w.count > 7, w[1] == "x", w[3] == "y", w[5] == "z", let x = Double(w[2]), let y = Double(w[4]), let z = Double(w[6]), let i = w.firstIndex(of: "level"), i + 1 < w.count, let g = Double(w[i + 1]) { m[w[0]] = [x, y, z, g] }
      if w.count > 2, w[0] == "sub", let v = Double(w[2]) { sb = v } }
    s = Self.std.map { n in let v = m[n.0] ?? [n.1, n.2, n.3, n.4]; return S(name: n.0, x: v[0], y: v[1], z: v[2], g2: Float(pow(10, v[3] / 10))) }; sub2 = Float(pow(10, sb / 10)) } }

/** what the room is carrying now: Steer's viz(), on buffers made once */
final class RoomSense { static let VB = 20, VN = 2048
  struct Dot { var x: CGFloat = 0, y: CGFloat = 0, z: CGFloat = 0, db: Float = -120 }
  var place: RoomPlace; private(set) var dots = [Dot](repeating: Dot(), count: 60), spk = [Float](repeating: -120, count: 11), sub: Float = -120
  private let fs = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!, win = buf(2048), x = buf(2048), re = buf(1024), im = buf(1024), pw = buf(1024); private var edges = [Int](), E = [Float](repeating: 0, count: 220), layers: [[Int]]
  init(_ p: RoomPlace) { place = p; layers = [Array(0..<11), (3..<11).filter { !p.s[$0].top }, (0..<11).filter { p.s[$0].top }]
    vDSP_hann_window(win, 2048, Int32(vDSP_HANN_NORM)); for b in 0...Self.VB { edges.append(min(1023, max(1, Int(80 * powf(200, Float(b) / 20) * 2048 / 48000)))) } }
  deinit { vDSP_destroy_fftsetup(fs); for b in [win, x, re, im, pw] { b.deallocate() } }
  func clear() { dots = .init(repeating: Dot(), count: 60); spk = .init(repeating: -120, count: 11); sub = -120 }
  private func power(_ k: LiveCore, _ c: Int, _ p: Int) { for i in 0..<2048 { x[i] = k.seenRing[c * 32768 + ((p + i) & 32767)] * win[i] }
    var z = DSPSplitComplex(realp: re, imagp: im); x.withMemoryRebound(to: DSPComplex.self, capacity: 1024) { vDSP_ctoz($0, 2, &z, 1, 1024) }; vDSP_fft_zrip(fs, &z, 1, 11, FFTDirection(kFFTDirection_Forward)); vDSP_zvmags(&z, 1, pw, 1, 1024); pw[0] = 0 }
  /** one picture; lag: how long ago (frames) what is heard now came past */
  func step(_ k: LiveCore, _ lag: Int) { let p = k.seenPos - max(0, min(30000, lag)) - 1024; guard p >= 0 else { return }; let VB = Self.VB, db = { (e: Float) -> Float in 10 * log10f(max(e, 1e-12)) }; var low: Float = 0
    for s in 0..<11 { power(k, s < 3 ? s : s + 1, p); let g = place.s[s].g2; for b in 0..<VB { var t: Float = 0; for i in edges[b]..<max(edges[b] + 1, edges[b + 1]) { t += pw[i] }; E[s * VB + b] = t * g }
      var a: Float = 0; vDSP_sve(pw + 4, 1, &a, 1020); spk[s] = max(db(a * g), spk[s] - 1.5); low += (pw[1] + pw[2] + pw[3]) * g }
    power(k, 3, p); sub = max(db((low + 5 * (pw[1] + pw[2] + pw[3] + pw[4] + pw[5])) * place.sub2), sub - 1.5)
    for (g, grp) in layers.enumerated() { for b in 0..<VB { var t: Float = 0, ax: CGFloat = 0, ay: CGFloat = 0, az: CGFloat = 0
      for s in grp { let e = E[s * VB + b], q = place.s[s], c = CGFloat(e); t += e; ax += c * q.x; ay += c * q.y; az += c * q.z }
      var o = dots[g * VB + b]; if t > 1e-9 { let c = CGFloat(t), f: CGFloat = o.db <= -119 ? 1 : 0.4; o.x += (ax / c - o.x) * f; o.y += (ay / c - o.y) * f; o.z += (az / c - o.z) * f }
      o.db = max(db(t), o.db - 1.5); dots[g * VB + b] = o } } }
  /** the loudest thing now, but never lower than about −60 dBFS: silence stays dark */
  var top: Float { max(6, max(spk.max()!, sub)) }
  var words: String { let P = { (d: Float) in powf(10, d / 10) }, f = P(spk[0]) + P(spk[1]), c = P(spk[2]), su = (3..<11).filter { !place.s[$0].top }.reduce(Float(0)) { $0 + P(spk[$1]) }, h = (3..<11).filter { place.s[$0].top }.reduce(Float(0)) { $0 + P(spk[$1]) }
    guard top > 6 else { return "" }; let (t, b) = Self.tell([f, c, su, h, P(sub)], base); base = b; return t }
  private var base = 0
  /** ★ 12-30 the readout (Stuart, Protect Ya Neck in Atmos: only the heights playing: "nothing in the fronts", then +40). Powers of fronts, centre, surrounds, heights, sub. Against the fronts as long as they are
   *  playing; once they are 20 dB under the loudest it is against that one, by name, until they are back within 14 (no flicker). The sub is never what it is measured against. was: the one last time */
  static func tell(_ e: [Float], _ was: Int = 0) -> (String, Int) { let N = ["fronts", "centre", "surrounds", "heights", "sub"], m = (0..<4).max { e[$0] < e[$1] }!, d = { (a: Float, b: Float) in 10 * log10f(max(a, 1e-9) / max(b, 1e-9)) }
    guard e[m] >= 1 else { return (e[4] >= 1 ? "only the sub is playing" : "", 0) }
    var b = d(e[m], e[0]) < (was == 0 ? 20 : 14) && e[0] >= 1 ? 0 : m; if b != 0, was != 0, e[was] >= 1, d(e[m], e[was]) < 3 { b = was }   // two as loud as each other: stay with the one it was
    let o = (0..<5).filter { $0 != b }; if b != 0, o.allSatisfy({ e[$0] < 1 || d(e[b], e[$0]) > 35 }) { return ("only the \(N[b]) \(b == 1 ? "is" : "are") playing", b) }
    return ("dB against the \(N[b]):  " + o.map { "\(N[$0]) " + (e[$0] < 1 ? "off" : String(format: "%+.0f", d(e[$0], e[b]))) }.joined(separator: " · "), b) } }

final class RoomPic: NSView { let sense: RoomSense; var both = true { didSet { needsLayout = true } }
  private let base = CALayer(), over = CALayer(), glow = [CAGradientLayer(), CAGradientLayer()]; private var sq = [[CALayer]](), halo = [[CALayer]](), dot = [[CALayer]](); private let words = CATextLayer()
  private(set) var subHeat: CGFloat = 0; private var C = [CGPoint](), S: CGFloat = 1, rad: CGFloat = 1, n = 0; var note = "" { didSet { if note != oldValue { n = 0; say() } } }
  static func col(_ b: Int) -> CGColor { NSColor(calibratedHue: 0.02 + 0.6 * CGFloat(b) / 19, saturation: 0.85, brightness: 1, alpha: 1).cgColor }
  /** the subwoofer's ring, by its OWN level (Stuart 12-29: red with nothing playing, yellow when the singer came in). Against the loudest thing it was
   *  red whenever the speakers went quiet, and all through loud music. 40 = rain, faint rumble: dark; 55 a quiet film: green; 70 up, loud beats: red */
  static func heat(_ d: Float) -> CGFloat { CGFloat(min(1, max(0, (d - 40) / 38))) }
  static let gold = NSColor(calibratedRed: 0.95, green: 0.75, blue: 0.3, alpha: 1).cgColor
  init(_ s: RoomSense) { sense = s; super.init(frame: .zero); wantsLayer = true; let l = layer!
    l.addSublayer(base); for g in glow { g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1); g.isHidden = true; l.addSublayer(g) }; l.addSublayer(over)
    for v in 0..<2 { var a = [CALayer](), h = [CALayer](), d = [CALayer]()
      for q in s.place.s { let y = CALayer(); y.backgroundColor = Self.gold; y.opacity = 0; h.append(y); l.addSublayer(y); let z = CALayer(); if v == 0 && q.top { z.borderColor = Self.gold; z.borderWidth = 2 } else { z.backgroundColor = Self.gold }; z.opacity = 0.3; a.append(z); l.addSublayer(z) }
      for i in 0..<60 { let z = CALayer(); if i < 20 { z.backgroundColor = Self.col(i) } else { z.borderColor = Self.col(i % 20); z.borderWidth = 1.5 }; z.opacity = 0; d.append(z) }
      sq.append(a); halo.append(h); dot.append(d) }
    for v in dot { for z in v { l.addSublayer(z) } }; words.alignmentMode = .center; words.foregroundColor = NSColor(white: 0.72, alpha: 1).cgColor; words.truncationMode = .end; l.addSublayer(words) }
  required init?(coder: NSCoder) { nil }
  override var mouseDownCanMoveWindow: Bool { true }
  private func at(_ v: Int, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint { v == 0 ? CGPoint(x: C[0].x + x * S, y: C[0].y + z * S) : CGPoint(x: C[1].x + z * S, y: C[1].y + y * S) }
  private func put(_ z: CALayer, _ c: CGPoint, _ r: CGFloat, round: Bool = true) { z.frame = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r); if round { z.cornerRadius = r } }
  override func layout() { super.layout(); let W = bounds.width, H = bounds.height, px = window?.backingScaleFactor ?? 2; guard W > 80, H > 80 else { return }
    rad = min((H - 78) / 2, both ? (W - 42) / 4 : (W - 28) / 2); let cy = 50 + (H - 78) / 2; C = both ? [CGPoint(x: W / 4 + 3, y: cy), CGPoint(x: W * 3 / 4 - 3, y: cy)] : [CGPoint(x: W / 2, y: cy), CGPoint(x: -999, y: cy)]
    var R: CGFloat = 1; for q in sense.place.s { R = max(R, (q.x * q.x + q.z * q.z).squareRoot(), abs(q.y) * 1.3) }; S = rad / (R * 1.15)
    CATransaction.begin(); CATransaction.setDisableActions(true)
    let pic = { (z: CALayer, f: @escaping () -> Void) in z.frame = self.bounds; z.contentsScale = px; z.contents = NSImage(size: self.bounds.size, flipped: false) { _ in f(); return true }.layerContents(forContentsScale: px) }, big: CGFloat = min(13, max(10, rad / 13))
    let txt = { (t: String, c: CGPoint, s: CGFloat, b: Bool) in let a = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: s, weight: b ? .semibold : .regular), .foregroundColor: NSColor(white: 0.72, alpha: 1)]), z = a.size(); a.draw(at: CGPoint(x: c.x - z.width / 2, y: c.y - z.height / 2)) }
    pic(base) { for v in 0..<(self.both ? 2 : 1) { let c = self.C[v]; NSColor(white: 0.6, alpha: 0.35).setStroke(); NSBezierPath(ovalIn: CGRect(x: c.x - self.rad, y: c.y - self.rad, width: 2 * self.rad, height: 2 * self.rad)).stroke()
        if v == 1 { let p = NSBezierPath(); p.move(to: CGPoint(x: c.x - self.rad, y: c.y)); p.line(to: CGPoint(x: c.x + self.rad, y: c.y)); p.setLineDash([3, 4], count: 2, phase: 0); p.stroke() }
        txt(v == 0 ? "FROM ABOVE · front ↑" : "FROM THE SIDE · front →", CGPoint(x: c.x, y: c.y + self.rad + 11), 11, true) }
      let kw = min(W - 60, 2 * self.rad), x0 = self.C[0].x - kw / 2; for b in 0..<20 { NSColor(cgColor: Self.col(b))!.setFill(); CGRect(x: x0 + CGFloat(b) * kw / 20, y: 26, width: kw / 20 + 0.5, height: 4).fill() }
      for (t, a) in [("80", 0.0), ("250", 0.215), ("1k", 0.477), ("4k", 0.738), ("16k", 1.0)] { txt(t, CGPoint(x: x0 + kw * a, y: 38), 10, false) } }
    pic(over) { NSColor(white: 0.75, alpha: 1).setFill(); let h = self.rad * 0.075
      for v in 0..<(self.both ? 2 : 1) { let c = self.C[v], n = NSBezierPath()
        if v == 0 { NSBezierPath(ovalIn: CGRect(x: c.x - h, y: c.y - h * 1.1, width: 2 * h, height: 2.2 * h)).fill(); n.move(to: CGPoint(x: c.x - h * 0.35, y: c.y + h)); n.line(to: CGPoint(x: c.x, y: c.y + h * 1.5)); n.line(to: CGPoint(x: c.x + h * 0.35, y: c.y + h)) }
        else { NSBezierPath(ovalIn: CGRect(x: c.x - h * 1.1, y: c.y - h, width: 2.2 * h, height: 2 * h)).fill(); n.move(to: CGPoint(x: c.x + h, y: c.y + h * 0.35)); n.line(to: CGPoint(x: c.x + h * 1.5, y: c.y)); n.line(to: CGPoint(x: c.x + h, y: c.y - h * 0.35)) }; n.fill()
        for q in self.sense.place.s where v == 0 || !q.name.hasPrefix("L") { let p = self.at(v, q.x, q.y, q.z), t = v == 0 || q.name == "C" ? q.name : (self.rad < 95 ? ["R": "L R", "Rs": "side", "Rb": "back", "Rtf": "Tf", "Rtr": "Tr"] : ["R": "L R", "Rs": "sides", "Rb": "backs", "Rtf": "top front", "Rtr": "top rear"])[q.name] ?? q.name; txt(t, CGPoint(x: p.x, y: p.y - 14), big, false) } } }
    for v in 0..<2 { for (i, q) in sense.place.s.enumerated() { let c = at(v, q.x, q.y, q.z); put(sq[v][i], c, 5, round: false); sq[v][i].isHidden = v == 1 && !both; halo[v][i].isHidden = v == 1 && !both } }
    words.frame = CGRect(x: 8, y: 5, width: W - 16, height: 16); words.fontSize = 11; words.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular); words.contentsScale = px; CATransaction.commit(); show(true) }
  private func say() { CATransaction.begin(); CATransaction.setDisableActions(true); let t = note.isEmpty ? (both ? sense.words : "") : note; if words.string as? String != t { words.string = t }; CATransaction.commit() }
  func show(_ all: Bool = false) { guard !C.isEmpty else { return }; CATransaction.begin(); CATransaction.setDisableActions(true); let top = sense.top, F = { (d: Float) in CGFloat(min(1, max(0, (d - (top - 30)) / 30))) }, sf = Self.heat(sense.sub); subHeat = sf
    for v in 0..<(both ? 2 : 1) { let g = glow[v]; g.isHidden = sf <= 0.02
      if sf > 0.02 { let t = sf < 0.5 ? NSColor(calibratedRed: 0.2 + 1.4 * sf, green: 0.85, blue: 0.25, alpha: 1) : sf < 0.8 ? NSColor(calibratedRed: 0.95, green: 0.85 - 1.2 * (sf - 0.5), blue: 0.15, alpha: 1) : NSColor(calibratedRed: 1, green: 0.49 - 1.6 * (sf - 0.8), blue: 0.12, alpha: 1)
        put(g, C[v], rad * (0.16 + 0.22 * sf)); g.colors = [t.withAlphaComponent(0.35 + 0.4 * sf).cgColor, t.withAlphaComponent(0).cgColor]; g.endPoint = CGPoint(x: 1, y: 1) }
      for i in 0..<11 { let f = F(sense.spk[i]), q = sense.place.s[i]; sq[v][i].opacity = Float(0.3 + 0.7 * f); let h = halo[v][i]; h.opacity = f > 0.05 ? Float(0.25 * f) : 0; if f > 0.05 { put(h, at(v, q.x, q.y, q.z), 5 + 7 * f) } }
      for i in 0..<60 { let d = sense.dots[i], f = F(d.db), z = dot[v][i]; if f < 0.02 { if z.opacity != 0 { z.opacity = 0 }; continue }; z.opacity = Float(0.35 + 0.65 * f); put(z, at(v, d.x, d.y, d.z), (3 + 4 * f) * max(0.75, min(1.3, rad / 140))) } }
    if !both { glow[1].isHidden = true; for z in dot[1] where z.opacity != 0 { z.opacity = 0 } }
    CATransaction.commit(); n += 1; if all || n % 12 == 1 { say() } } }
