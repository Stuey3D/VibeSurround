// Steer — any tune through OUR upmix (VibeUpmix51 flat + positioning fix, as Spatial Sound), its 7 speakers + sub placed
// anywhere around your head in 3D, heard through OUR head (SADIE II KU100, mirror-symmetric) + a shoebox room's first
// reflections, or through APPLE's (AVAudioEnvironmentNode HRTF HQ), or the ORIGINAL stereo. Scratch tool for Stuart, 12-24.
// ★★ Steer 12 (12-24 evening): starts in the app's room (+3/+2), a CENTRE SPEAKER toggle, and the app's ROOM VIEW, live.
// ★★ Steer 13: SMALL CENTRE — the centre's bass under its crossover to the fronts (Stuart: centre had "the full bass weight").
// Steer 14's steering controls were taken out in Steer 16 (Stuart: "very easy for me to wreck things") — the upmix is the app's.
// ★★ Steer 15: Dolby / DTS:X / Auro-3D layouts; tops that fire ACROSS the room, tilted (Stuart's ceiling speakers).
// Coordinates: x = right, y = up, z = FRONT (metres; your head at 0).
import SwiftUI
import AVFoundation
import Accelerate
import UniformTypeIdentifiers

struct P3: Equatable { var x: Float, y: Float, z: Float
  static func azEl(_ az: Float, _ el: Float, _ r: Float = 1) -> P3 {
    let a = az * .pi / 180, e = el * .pi / 180; return P3(x: r * sin(a) * cos(e), y: r * sin(e), z: r * cos(a) * cos(e)) }
}
/* ★★★ 12-26 SPEAKER LAYOUTS (Stuart: "since we arent outputting real channels give me a full 7.1.4", "and give me presets for atmos
 *  dtsx and auro"). The upmix still makes its seven feeds (L R C Ls Rs + the two tops); a layout with more speakers SHARES them:
 *  each speaker takes `share` of its feed's power (a side and a rear split the surround, a top front and a top rear the height),
 *  and every copy but the first gets its own Schroeder all-passes (`decor`) so the copies do not comb or image between them. Stereo
 *  has no front/back information to find; the extra speakers make the ambience enveloping, not new sounds. L R C Ls Rs are always
 *  0–4 (Ls/Rs = the side surrounds), the order the rest of Steer assumes. Chosen in the view (relaunches) or STEER_SPK. */
struct SpkDef { let name: String; let feed: Int; let share: Float; let decor: Int; let isH: Bool; let az: Float; let el: Float; let d: Float }
let LAYOUTS: [(name: String, what: String, spk: [SpkDef])] = {
  func b(_ d: Float = 1, sAz: Float = 110, sEl: Float = 0) -> [SpkDef] { [SpkDef(name: "L", feed: 0, share: 1, decor: 0, isH: false, az: -30, el: 0, d: d),
    SpkDef(name: "R", feed: 1, share: 1, decor: 0, isH: false, az: 30, el: 0, d: d), SpkDef(name: "C", feed: 2, share: 1, decor: 0, isH: false, az: 0, el: 0, d: d)] }
  func sp(_ n: String, _ f: Int, _ sh: Float, _ dc: Int, _ h: Bool, _ az: Float, _ el: Float, _ d: Float) -> SpkDef { SpkDef(name: n, feed: f, share: sh, decor: dc, isH: h, az: az, el: el, d: d) }
  let l512 = b() + [sp("Ls", 3, 1, 0, false, -110, 0, 1), sp("Rs", 4, 1, 0, false, 110, 0, 1), sp("Lh", 5, 1, 0, true, -45, 55, 1), sp("Rh", 6, 1, 0, true, 45, 55, 1)]
  let bed7 = b(3) + [sp("Ls", 3, 0.5, 0, false, -90, 0, 2), sp("Rs", 4, 0.5, 0, false, 90, 0, 2), sp("Lb", 3, 0.5, 1, false, -135, 0, 1.9), sp("Rb", 4, 0.5, 2, false, 135, 0, 1.9)]
  let atmos = bed7 + [sp("Ltf", 5, 0.5, 0, true, -45, 45, 1.9), sp("Rtf", 6, 0.5, 0, true, 45, 45, 1.9), sp("Ltr", 5, 0.5, 3, true, -135, 45, 1.9), sp("Rtr", 6, 0.5, 4, true, 135, 45, 1.9)]
  let dtsx = bed7 + [sp("Lfh", 5, 0.5, 0, true, -30, 35, 2.3), sp("Rfh", 6, 0.5, 0, true, 30, 35, 2.3), sp("Lrh", 5, 0.5, 3, true, -150, 35, 1.9), sp("Rrh", 6, 0.5, 4, true, 150, 35, 1.9)]
  // Auro-3D 13.1: the 7.1 bed + a height layer at 30° over L R C Ls Rs + the overhead "Voice of God"; feed −1 = both tops (mono)
  let auro = bed7 + [sp("HL", 5, 0.4, 0, true, -30, 30, 2.6), sp("HR", 6, 0.4, 0, true, 30, 30, 2.6), sp("HC", -1, 0.2, 5, true, 0, 30, 2.6),
                     sp("HLs", 5, 0.4, 3, true, -110, 30, 2.3), sp("HRs", 6, 0.4, 4, true, 110, 30, 2.3), sp("T", -1, 0.2, 6, true, 0, 90, 1.35)]
  return [("5.1.2", "your tuned layout: 5 + 2 heights", l512), ("Atmos 7.1.4", "Dolby: sides ±90, rears ±135, tops ±45 / ±135 at 45°", atmos),
          ("DTS:X 7.1.4", "DTS: the 7.1 bed, heights over L/R and the rears at 35°", dtsx),
          ("Auro 13.1", "Auro-3D: the 7.1 bed, a 30° height layer over L C R Ls Rs, and the Voice of God", auro)] }()
let LAYOUT_NAME: String = ProcessInfo.processInfo.environment["STEER_SPK"] ?? UserDefaults.standard.string(forKey: "steer.speakerLayout") ?? "5.1.2"
let LAY = LAYOUTS.first { $0.name == LAYOUT_NAME } ?? LAYOUTS[0]
let NS = LAY.spk.count          // speakers in this layout
let NI = 7                      // sound paths per speaker: the direct sound + six walls
let SPK = LAY.spk.map { $0.name }
let ISH = LAY.spk.map { $0.isH }
let UPCH = [0, 1, 2, 4, 5, 6, 7]                     // the upmix's channel for each of its seven feeds (3 = LFE, unused in flat mode)
let PAIRS: [Int: Int] = {   // mirror pairs by name: the first L ↔ R
  var m: [Int: Int] = [:]
  for (i, n) in SPK.enumerated() { var c = Array(n); if let k = c.firstIndex(where: { $0 == "L" || $0 == "R" }) { c[k] = c[k] == "L" ? "R" : "L"
    if let j = SPK.firstIndex(of: String(c)), j != i { m[i] = j } } }
  return m }()
let HEAD_PICK = ProcessInfo.processInfo.environment["STEER_HRIR"] ?? UserDefaults.standard.string(forKey: "steer.head") ?? "KU100"
// ★ a layout's AND a head's own virtual YPAO (measured through the head: the KU100's curves would correct the KU100 on KEMAR)
func ypaoKey(_ head: String) -> String { "steer.ypaoRoomCurves" + (NS == 7 ? "" : "." + LAY.name) + (head == "KU100" ? "" : "." + head) }
let DEFAULT: [P3] = LAY.spk.map { P3.azEl($0.az, $0.el, $0.d) }
/* ★★★ 12-27 SHORT SCRAMBLE (Stuart, Missy Elliott live in 7174: "there is an echo"): the all-pass chains' delays summed to ~15 ms, twice
 *  for the shared heights — a dry wide hit trailed 10–60 ms at only −8…−12 dB, as much energy as the hit. Short: ~2 ms a chain. */
var shortScramble = true   // ★★ 12-29 the default (MGS2's rain was hollow on long; choirs, drums and voices cleaner too)
/** the upmix's seven feeds → this layout's speakers (5.1.2: unchanged) */
func heightSets() -> [[Int]] { shortScramble ? [[5, 19, 31, 37], [7, 11, 29, 43], [13, 17, 23, 47], [5, 23, 37, 41], [7, 19, 29, 47], [11, 13, 31, 41], [5, 17, 23, 43], [7, 13, 37, 47]] : [[53, 127, 199, 331], [61, 139, 211, 317], [79, 167, 239, 283], [83, 173, 251, 277], [89, 179, 257, 271], [97, 181, 263, 269], [101, 191, 229, 307], [103, 193, 223, 311]] }
func shareSets() -> [[Int]] { shortScramble ? [[], [7, 13, 23, 41], [5, 17, 29, 37], [11, 19, 31, 43], [7, 17, 31, 47], [5, 13, 29, 43], [11, 23, 37, 41]] : [[], [43, 113, 181, 347], [47, 109, 193, 337], [59, 131, 197, 353], [67, 137, 227, 359], [71, 151, 233, 367], [73, 157, 241, 373]] }
func expandFeeds(_ f: [[Float]]) -> [[Float]] {
  guard NS != 7, f.count == 7 else { return f }
  let n = f[0].count
  let sets = shareSets()
  var out = [[Float]](repeating: [], count: NS)
  out.withUnsafeMutableBufferPointer { ob in let op = ob
    DispatchQueue.concurrentPerform(iterations: NS) { s in
      let d = LAY.spk[s]
      var x: [Float]
      if d.feed >= 0 { x = f[d.feed] } else { x = [Float](repeating: 0, count: n); for j in 0..<n { x[j] = 0.70710678 * (f[5][j] + f[6][j]) } }
      let g = sqrtf(d.share); if g != 1 { for j in 0..<n { x[j] *= g } }
      if d.decor > 0 && d.decor < sets.count {
        for D in sets[d.decor] { var y = [Float](repeating: 0, count: n); let a: Float = 0.5
          for j in 0..<n { let xd = j >= D ? x[j - D] : 0, yd = j >= D ? y[j - D] : 0; y[j] = -a * x[j] + xd + a * yd }
          x = y } }
      op[s] = x } }
  return out
}
enum Mode: Int { case ours, apple, stereo }

final class Params {             // UI → audio thread (plain values: a test tool)
  var pos = DEFAULT
  var gain = [Float](repeating: 1, count: NS)
  var delay = [Int](repeating: 0, count: NS)          // extra samples (ours only)
  var subGain: Float = 1
  var mode = Mode.ours
  var roomOn = true, W: Float = 5, D: Float = 6, H: Float = 2.6, earY: Float = 1.2, refl: Float = 0.5
  var seatBack: Float = 3, seatLeft: Float = 2.5      // your head's distance from the back wall / the left wall
  var aimAuto = [Bool](repeating: true, count: NS), aimDown = [Float](repeating: 45, count: NS)
  var aimAcross = [Bool](repeating: false, count: NS)   // ★ 12-24 side-mounted: fires straight across the room (Stuart's ceiling tops)
  var pattern = 0                                     // 0 BMR wide · 1 omni · 2 cone
  var beam = false                                    // ★ 12-25 the treble beams: off-axis paths lose top end, as real drivers
  var tailOn = true, tailDB: Float = 0, rt60: Float = 0.35   // the late reverb: level re the room's physical level, decay time
  var absDB: [Float] = [0, 0, 0, 0, 0]               // reflection loss: side walls, front wall, back wall, floor, ceiling
  var autoRT = false
  var calibrated = true                               // like an AV receiver's setup: every speaker equally loud at the seat
  func meanD() -> Float { pos.reduce(Float(0)) { $0 + max(0.3, sqrt($1.x * $1.x + $1.y * $1.y + $1.z * $1.z)) } / 7 }   // keeps the overall level
  func tailKeyNow() -> String { "\(W) \(D) \(H) \(rt60) \(autoRT) \(absDB) \(refl)" }
  func surf(_ k: Int) -> Float { [0, 0, 0, 1, 2, 3, 4][k] == 0 && k == 0 ? 0 : absDB[[0, 0, 0, 1, 2, 3, 4][k]] }   // image k → surface
  /** Sabine RT60 from the surfaces (α = 1 − r²) + 4 m² of furniture and people */
  func sabine() -> Float {
    let r0 = refl, a = { (db: Float) -> Float in let r = r0 * powf(10, db / 20); return max(0.03, 1 - r * r) }
    let A = 2 * D * H * a(absDB[0]) + W * H * a(absDB[1]) + W * H * a(absDB[2]) + W * D * a(absDB[3]) + W * D * a(absDB[4]) + 4
    return min(1.5, max(0.1, 0.161 * W * D * H / A)) }
  var gOurs: Float = 1
  var version = 0
}

final class HRIRSet {
  let n: Int, taps: Int
  var dirs: [Float] = [], ir: [Float] = []
  init(url: URL) {
    let d = try! Data(contentsOf: url)
    let h = d.withUnsafeBytes { Array($0.bindMemory(to: Int32.self).prefix(2)) }; n = Int(h[0]); taps = Int(h[1])
    let f: [Float] = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    let pos = Array(f[2..<(2 + n * 2)]); ir = Array(f[(2 + n * 2)...])
    for i in 0..<n { let az = pos[i * 2] * .pi / 180, el = pos[i * 2 + 1] * .pi / 180; dirs += [sin(az) * cos(el), sin(el), cos(az) * cos(el)] }
  }
  func nearest(_ p: P3) -> Int {
    let r = max(1e-6, sqrt(p.x * p.x + p.y * p.y + p.z * p.z)); let ux = p.x / r, uy = p.y / r, uz = p.z / r
    var best = 0; var bd: Float = -2
    for i in 0..<n { let d = dirs[i * 3] * ux + dirs[i * 3 + 1] * uy + dirs[i * 3 + 2] * uz; if d > bd { bd = d; best = i } }
    return best
  }
}

struct Tap: Equatable { var delay: Int, gain: Float, ir: Int, slot: Int = -1, gen: Int = 0 }   // slot ≥ 0: its own beamed IR (irBuf[gen])

final class Engine: ObservableObject {
  static let shared = Engine()
  let eng = AVAudioEngine(), env = AVAudioEnvironmentNode()
  var players: [AVAudioPlayerNode] = []; let subPlayer = AVAudioPlayerNode(), stereoPlayer = AVAudioPlayerNode()
  /* ★★ 12-25 night AVAudioMixing volumes STOP AT 1.0 (found matching Apple's room: Moonlapse needed +6 dB, got 0; the sub's +3 dB
   *  played at 0; calibrated speaker levels over 1 cut back) — the Apple path's gain now goes through these (globalGain to +24 dB),
   *  every player's volume kept ≤ 1. */
  let appleGainNode = AVAudioUnitEQ(numberOfBands: 0), subGainNode = AVAudioUnitEQ(numberOfBands: 0)
  /** the Apple path's levels: (player volumes ≤ 1, the environment's gain in dB, the sub's gain in dB) */
  func appleLevels(gain: Float) -> ([Float], Float, Float) {
    let v = (0..<NS).map { s -> Float in let q = p.pos[s]; return p.gain[s] * (p.calibrated ? max(0.3, sqrt(q.x * q.x + q.y * q.y + q.z * q.z)) / p.meanD() : 1) }
    let top = max(1, v.max() ?? 1)
    let db: (Float) -> Float = { 20 * log10(max($0, 1e-6)) }
    return (v.map { $0 / top }, min(24, db(gApple * gain * top)), min(24, db(p.subGain * gApple * gain))) }
  var src: AVAudioSourceNode!
  let p = Params()
  var hrir: HRIRSet; var T: Int
  let sr: Double = 48000
  // the tune: 7 speaker feeds (upmixed), the sub feed, the original stereo — all aligned (upmix latency removed)
  var feed: [[Float]] = [], sub: [Float] = [], st: [[Float]] = [[], []]
  var raw: [[Float]] = [], subParts: [[Float]] = []            // the upmix's own feeds · each one's part below the crossover
  var managedVersion = 0
  // ── VIRTUAL YPAO: each speaker's feed EQ'd so its TONE at the ears (both ears' power) matches a speaker straight ahead;
  //    the same filter on both ears keeps every interaural cue. Broad (1-octave) so the pinna notches that say "above" stay;
  //    full correction 300 Hz–5 kHz, half above, none below 150 Hz / above 16 kHz, ±8 dB at most. Linear phase, 255 taps (all speakers).
  var eqOn = false, eqFeed: [[Float]] = [], eqKey = [Int](repeating: -1, count: NS), eqBusy = false, eqPending = false
  var eqCurve = [[Float]](repeating: [], count: NS)          // dB at 1/3-octave points, for the panel
  static let EQN = 255
  func hrirPower(_ i: Int) -> [Double] {
    (0...256).map { k in var P = 0.0
      for e in 0..<2 { var re = 0.0, im = 0.0
        for t in 0..<T { let v = Double(hrir.ir[(i * 2 + e) * T + t]), w = -2 * Double.pi * Double(k * t) / 512; re += v * cos(w); im += v * sin(w) }
        P += re * re + im * im }
      return P } }
  func eqFIR(_ i: Int) -> ([Float], [Float]) {
    let ref = hrirPower(hrir.nearest(P3(x: 0, y: 0, z: 1))), pw = hrirPower(i)
    func sm(_ x: [Double], _ k: Int) -> Double { let lo = max(1, Int(Double(k) / 1.414)), hi = min(256, max(lo, Int(Double(k) * 1.414))); return x[lo...hi].reduce(0, +) / Double(hi - lo + 1) }
    var mag = [Double](repeating: 1, count: 257)
    for k in 1...256 { let f = Double(k) * 48000 / 512
      var w = 0.0
      if f >= 300 && f <= 5000 { w = 1 } else if f > 150 && f < 300 { w = (f - 150) / 150 } else if f > 5000 && f <= 12000 { w = 0.5 } else if f > 12000 && f < 16000 { w = 0.5 * (16000 - f) / 4000 }
      let db = max(-8, min(8, 10 * log10(sm(ref, k) / max(1e-12, sm(pw, k)))))
      mag[k] = pow(10, w * db / 20) }
    mag[0] = 1
    var h = [Float](repeating: 0, count: Self.EQN)
    for n in 0..<Self.EQN { let m = Double(n - Self.EQN / 2); var v = mag[0] + mag[256] * cos(Double.pi * m)
      for k in 1..<256 { v += 2 * mag[k] * cos(2 * Double.pi * Double(k) * m / 512) }
      h[n] = Float(v / 512 * (0.5 - 0.5 * cos(2 * Double.pi * Double(n + 1) / Double(Self.EQN + 1)))) }
    let pts: [Double] = [100, 200, 400, 800, 1600, 3150, 6300, 12500]
    let curve = pts.map { f -> Float in let k = min(256, max(1, Int(f / 93.75 + 0.5))); return Float(20 * log10(mag[k])) }
    return (h, curve)
  }
  func refreshEQ() {
    guard eqOn, N > 0, feed.count == NS else { return }
    if eqBusy { eqPending = true; return }
    let keys = (0..<NS).map { hrir.nearest(p.pos[$0]) }
    if keys == eqKey && eqFeed.count == NS && eqFeed[0].count == N { return }
    eqBusy = true
    let src = feed, old = eqKey, n = N
    DispatchQueue.global(qos: .userInitiated).async {
      var out = self.eqFeed.count == NS && self.eqFeed[0].count == n ? self.eqFeed : [[Float]](repeating: [], count: NS)
      var curves = self.eqCurve
      if curves.count != NS { curves = [[Float]](repeating: [], count: NS) }
      out.withUnsafeMutableBufferPointer { ob in curves.withUnsafeMutableBufferPointer { cb in
        let op = ob, cp = cb   // ★ 12-24 each thread its own slot (7 threads writing one array raced)
        DispatchQueue.concurrentPerform(iterations: NS) { s in
          if keys[s] == old[s] && op[s].count == n { return }
          let (h, c) = self.eqFIR(keys[s])
          let x = [Float](repeating: 0, count: Self.EQN - 1) + src[s]
          var y = [Float](repeating: 0, count: n)
          vDSP_conv(x, 1, h, 1, &y, 1, vDSP_Length(n), vDSP_Length(Self.EQN))
          op[s] = y; cp[s] = c } } }
      DispatchQueue.main.async {
        self.swapLocked { self.eqFeed = out }; self.eqKey = keys; self.eqCurve = curves; self.eqBusy = false; self.eqVersion += 1
        if self.eqPending { self.eqPending = false; self.refreshEQ() } } }
  }
  @Published var eqVersion = 0
  // ── TONE CALIBRATION (YPAO's "flat" target): the whole render's measured response vs the original, generic room, 8 songs,
  //    loudness-matched (12-24 02:05) — the same on every song, so it is the system's, not the music's. Inverted 200 Hz–16 kHz,
  //    bass left as the user set it. Linear phase, 511 taps, both ears the same (no cue touched).
  var toneOn = true
  static let tonePts: [Double] = [100,125,160,200,250,315,400,500,630,800,1000,1250,1600,2000,2500,3150,4000,5000,6300,8000,10000,12500,16000]
  static let toneMeasKU100: [Double] = [1.8,0.6,1.0,-0.8,0.1,-1.0,-1.5,-2.1,-2.6,-3.4,-1.9,-2.0,-3.1,-3.1,-1.5,-0.2,0.2,0.2,0.8,-0.9,-5.1,-1.7,-0.5]
  /* ★★ 12-26 KEMAR'S OWN (Stuart: "build the tone calibration for KEMAR as that is the head I will use"): v9d (Atmos 7.1.4, small
   *  room, front air OFF) rendered with the KU100's calibration on 7 tracks (4 DAB, FM, 2 albums) and measured vs each original
   *  stereo (1/3 octave, both ears' power, mids 0.5–2 kHz = 0, spread ±0.3–0.8 dB): what was left over is added to the KU100's
   *  measurement FROM 1 kHz UP (800 Hz half) — below that the KU100's held flat on v7, and v9d's 160–700 Hz ripple is the room's
   *  front-wall comb (fronts 0.5 m off a −1 dB wall), not the head: never EQ'd. Any lift held to +3 dB more (6.3 k, 16 k). */
  static let toneMeasKEMAR: [Double] = [1.8,0.6,1.0,-0.8,0.1,-1.0,-1.5,-2.1,-2.6,-3.4,-1.2,-3.2,-3.3,-2.8,-2.0,-1.0,-0.8,-0.5,-2.2,-3.1,-6.4,0.2,-3.5]
  static var toneMeas: [Double] = toneMeasKU100   // the one in use: the head's own (KEMAR) or the KU100's
  /* ★★ 12-24 KEEP THE HEIGHT CUES (Stuart: tone calibration made the heights "act like side surrounds") — the correction
   *  (+5 dB at 10 kHz, +3 dB 0.8–2 kHz) sits on the ear's directional bands (~8 kHz = above; ~1 k + 10–12 k = behind/sides).
   *  This variant keeps it below 4 kHz and fades it out by 6.3 kHz: the mid dip fixed, the top as the render made it. */
  /* ★★ 12-24 + AIR (Stuart: "a slight loss of cymbal" with the top left out) — a broad lift that starts above 9 kHz and holds
   *  from 12.5 kHz: the cymbals' air back without touching 8 kHz (the "above" band). Swapped under the render lock. */
  var toneKeepTop = false, toneAirDb: Double = 0
  var toneFIRNow: [Float] = Engine.toneFIR
  func setTone(keepTop: Bool, airDb: Double) {
    guard keepTop != toneKeepTop || airDb != toneAirDb else { return }
    let f = keepTop ? Self.makeTone(true, airDb) : Self.toneFIR
    swapLocked { self.toneKeepTop = keepTop; self.toneAirDb = airDb; self.toneFIRNow = f }
  }
  static var toneFIR: [Float] = makeTone(false, 0)
  /** ★ 12-26 the tone calibration for this head (KEMAR's own; every other head the KU100's) — or the KU100's for an A/B */
  var toneCalHead = "KU100", toneOwnPref = true
  func setToneCal(own: Bool) {
    let want = own && headName == "KEMAR" ? "KEMAR" : "KU100"
    toneOwnPref = own
    guard want != toneCalHead else { return }
    Self.toneMeas = want == "KEMAR" ? Self.toneMeasKEMAR : Self.toneMeasKU100
    let base = Self.makeTone(false, 0), now = toneKeepTop ? Self.makeTone(true, toneAirDb) : base
    swapLocked { Self.toneFIR = base; self.toneFIRNow = now; self.toneCalHead = want }
    if !ypaoCurves.isEmpty { setYPAOCurves(ypaoCurves) }
  }
  static func makeTone(_ keepTop: Bool, _ airDb: Double) -> [Float] {
    let NT = 511, NF = 2048
    func air(_ f: Double) -> Double { if f <= 9000 { return 0 }; if f >= 12500 { return airDb }
      let t = (log(f) - log(9000)) / (log(12500) - log(9000)); return airDb * (0.5 - 0.5 * cos(Double.pi * t)) }
    func corr0(_ f: Double) -> Double { let c = corrA(f); if !keepTop || f <= 4000 { return c }
      let k = f >= 6300 ? 0 : (log(6300) - log(f)) / (log(6300) - log(4000)); return c * k + air(f) }
    func corrA(_ f: Double) -> Double {
      if f <= 160 { return 0 }
      let lf = log(f); var db = -toneMeas.last!
      if f < tonePts.last! { for i in 0..<(tonePts.count - 1) where f >= tonePts[i] && f < tonePts[i + 1] {
        let t = (lf - log(tonePts[i])) / (log(tonePts[i + 1]) - log(tonePts[i])); db = -(toneMeas[i] * (1 - t) + toneMeas[i + 1] * t) } }
      let w = f < 250 ? (f - 160) / 90 : 1
      return max(-6, min(6, db)) * w }
    let mag = (0...NF / 2).map { k in pow(10, corr0(Double(k) * 48000 / Double(NF)) / 20) }
    return (0..<NT).map { n in let m = Double(n - NT / 2); var v = mag[0] + mag[NF / 2] * cos(Double.pi * m)
      for k in 1..<(NF / 2) { v += 2 * mag[k] * cos(2 * Double.pi * Double(k) * m / Double(NF)) }
      return Float(v / Double(NF) * (0.5 - 0.5 * cos(2 * Double.pi * Double(n + 1) / Double(NT + 1)))) } }
  var toneHist = [[Float]](repeating: [Float](repeating: 0, count: 510), count: 2), toneBuf: [Float] = [], toneOut: [Float] = []
  /* ★ 12-25 A FAIR A/B (Stuart: "ours sounds very V curve vs playing the original folded to stereo" — his recording had ours
   *  12.5 dB quieter, which alone reads as less mid-weight): OURS LOUDNESS MATCHED to the stereo it is compared with, once per
   *  file — K-weighted (BS.1770) power of our output and of the stereo over the first 20 s of OURS playing (eased in), then frozen, so a
   *  level you change afterwards is still heard. A soft knee above −1 dBFS catches what the match pushes over. */
  var matchOn = true, matchGain: Float = 2.24, matchTarget: Float = 2.24, matchAcc: (o: Double, s: Double, n: Int) = (0, 0, 0), matchDone = false
  var kw = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 8)   // 4 signals × 2 stages, TDF-II z1 z2 per stage
  static let kwB: [[Double]] = [[1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -2, 1]]
  static let kwA: [[Double]] = [[-1.69065929318241, 0.73248077421585], [-1.99004745483398, 0.99007225036621]]
  func kweigh(_ sig: Int, _ x: Float) -> Double {
    var v = Double(x)
    for st in 0..<2 { let z = sig * 2 + st, b = Self.kwB[st], a = Self.kwA[st]
      let o = b[0] * v + kw[z][0]; kw[z][0] = b[1] * v - a[0] * o + kw[z][1]; kw[z][1] = b[2] * v - a[1] * o; v = o }
    return v * v
  }
  /* ★★ 12-25 night THE MATCH ACROSS THE WHOLE SONG + PEAK-LIMITED (Stuart, Enter Sandman 5.1: "far too hot compared to the stereo
   *  fold the bass is proper clipping on the hard drums"): the first 20 s were the quiet clean intro (ours −1.4…−2 dB there, no
   *  LFE/surrounds yet) → turned up → +2.5…+3 dB hotter than the fold once the band came in, peaks at 0 dBFS, the soft knee
   *  flattening the kick. Now 7 samples of 6 s spread over the file (1.5 s of each to let the room fill, not counted), and the
   *  gain no higher than puts ours' loudest measured peak at full scale. */
  var matchLimit = 20.0, matchPeak: Float = 0, matchCounting = true
  func measureMatchSpread(_ blk: AVAudioPCMBuffer, _ F: Int) {
    let short = N < Int(sr * 45), count = short ? 1 : 7
    let win = short ? min(N, Int(sr * 20)) : Int(sr * 6), warm = short ? 0 : Int(sr * 1.5)
    resetMatch(); matchPeak = 0; matchLimit = 1e9
    for w in 0..<count {
      let start = count == 1 ? 0 : Int(Double(N - win) * (0.06 + 0.88 * Double(w) / Double(count - 1)))
      swapLocked { self.readPos = start; self.last = self.taps.map { $0.map { Optional($0) } }
        self.fdn = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8); self.fdnLP = [Float](repeating: 0, count: 8)
        self.toneHist = [[Float]](repeating: [Float](repeating: 0, count: 510), count: 2) }
      matchCounting = false; var m = 0
      while m < warm { renderOurs(F, blk.mutableAudioBufferList); m += F }
      matchCounting = true; m = 0
      while m < win - warm { renderOurs(F, blk.mutableAudioBufferList); m += F }
    }
    matchLimit = 20
    var g = matchAcc.o > 1e-12 && matchAcc.s > 1e-12 ? Float(min(8, max(0.125, (matchAcc.s / matchAcc.o).squareRoot()))) : 1
    if matchPeak > 0 { g = min(g, 1 / matchPeak) }
    matchTarget = g; matchGain = g; matchDone = true
    let db = 20 * log10(g); DispatchQueue.main.async { self.matchDB = db }
  }
  func resetMatch() { matchAcc = (0, 0, 0); matchDone = false; kw = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 8) }
  func applyMatch(_ F: Int, _ oL: UnsafeMutablePointer<Float>, _ oR: UnsafeMutablePointer<Float>) {
    guard matchOn else { return }
    if !matchDone && matchCounting && st.count == 2 && st[0].count == N {
      for i in 0..<F { let j = (readPos + i) % N; matchPeak = max(matchPeak, abs(oL[i]), abs(oR[i]))
        matchAcc.o += kweigh(0, oL[i]) + kweigh(1, oR[i]); matchAcc.s += kweigh(2, st[0][j]) + kweigh(3, st[1][j]) }
      matchAcc.n += F
      if matchAcc.n >= Int(sr * 2), matchAcc.o > 1e-12, matchAcc.s > 1e-12 {   // refined as it goes, from 2 s; frozen at 20 s
        matchTarget = Float(min(8, max(0.125, (matchAcc.s / matchAcc.o).squareRoot()))) }
      if matchAcc.n >= Int(sr * matchLimit) || matchAcc.n >= N {
        matchDone = true
        let db = 20 * log10(matchTarget); DispatchQueue.main.async { self.matchDB = db } }
    }
    let g0 = matchGain, g1 = offline && matchDone ? matchTarget : g0 + (matchTarget - g0) * 0.05, k: Float = 0.891, room: Float = 1 - k
    matchGain = g1
    for i in 0..<F {
      let g = g0 + (g1 - g0) * Float(i) / Float(F)
      var a = oL[i] * g, b = oR[i] * g
      if abs(a) > k { a = (a > 0 ? 1 : -1) * (k + room * tanhf((abs(a) - k) / room)) }
      if abs(b) > k { b = (b > 0 ? 1 : -1) * (k + room * tanhf((abs(b) - k) / room)) }
      oL[i] = a; oR[i] = b }
  }
  @Published var matchDB: Float = 7
  var needPreMatch = false
  /* ★★ 12-25 YPAO EQ (Stuart: "its what i thought the ypao eq button did, each speaker has a parametric EQ applied" — "it gets
   *  the room feel but the speakers EQ'd better to compensate"): each speaker's pink noise measured at the ears (third-octaves,
   *  the room + positions + dispersion as set) against the noise put in — straight into headphones = flat — and corrected:
   *  −8…+4 dB, level-neutral over 250 Hz–4 kHz, nothing below 1.5 × the crossover or above 16 kHz, the heights only below 5 kHz
   *  (their "above" cue kept). A 511-tap zero-phase FIR per speaker on the feeds (the 255-sample delay of the tone calibration
   *  it replaces). */
  var ypaoEQ = false, ypaoCurves: [[Float]] = [], ypaoFIR: [[Float]] = []
  static let eqCentres: [Double] = (-13...14).map { 1000 * pow(2, Double($0) / 3) }
  static func bandPowers(_ x: [Float], from: Int) -> [Double] {
    let n = 4096; var P = [Double](repeating: 0, count: n / 2 + 1)
    guard let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .FORWARD) else { return [] }
    defer { vDSP_DFT_DestroySetup(setup) }
    var ir = [Float](repeating: 0, count: n), ii = ir, orr = ir, oi = ir
    let win: [Float] = (0..<n).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(n)) }
    var i = from
    while i + n <= x.count { for j in 0..<n { ir[j] = x[i + j] * win[j]; ii[j] = 0 }
      vDSP_DFT_Execute(setup, ir, ii, &orr, &oi)
      for k in 0...(n / 2) { P[k] += Double(orr[k] * orr[k] + oi[k] * oi[k]) }; i += n / 2 }
    return eqCentres.map { fc in var a = 0.0; let lo = fc / pow(2, 1.0 / 6), hi = fc * pow(2, 1.0 / 6)
      for k in 0...(n / 2) { let f = Double(k) * 48000 / Double(n); if f >= lo && f < hi { a += P[k] } }; return a }
  }
  /** a third-octave curve (dB at eqCentres) → 511-tap zero-phase FIR, centre 255 (frequency sampling, Hann window) */
  static func designFIR(_ c: [Float]) -> [Float] {
    let N = 512, M = 255
    func g(_ f: Double) -> Double {
      let x = log2(max(f, 1) / 1000) * 3 + 13, i = Int(floor(x))
      if i < 0 { return Double(c[0]) }; if i >= c.count - 1 { return Double(c[c.count - 1]) }
      let t = x - Double(i); return Double(c[i]) * (1 - t) + Double(c[i + 1]) * t }
    let H: [Double] = (0...(N / 2)).map { pow(10, g(Double($0) * 48000 / Double(N)) / 20) }
    var h = [Float](repeating: 0, count: 2 * M + 1)
    for m in -M...M { var v = H[0] + H[N / 2] * cos(Double.pi * Double(m))
      for k in 1..<(N / 2) { v += 2 * H[k] * cos(2 * .pi * Double(k * m) / Double(N)) }
      let w = 0.5 + 0.5 * cos(.pi * Double(m) / Double(M + 1))
      h[m + M] = Float(v / Double(N) * w) }
    return h
  }
  var ypaoFIRTone: [[Float]] = []
  /** the magnitude of a centred 511-tap zero-phase FIR on the 512-point grid */
  static func firMag(_ h: [Float]) -> [Double] { let M = h.count / 2
    return (0...256).map { k in var v = 0.0; for m in -M...M { v += Double(h[m + M]) * cos(2 * .pi * Double(k * m) / 512) }; return abs(v) } }
  func setYPAOCurves(_ c: [[Float]]) {
    ypaoCurves = c; guard c.count == NS else { ypaoFIR = []; ypaoFIRTone = []; return }
    ypaoFIR = c.map { Self.designFIR($0) }
    let tm = Self.firMag(Self.toneFIR)
    ypaoFIRTone = c.map { cv in let ym = Self.firMag(Self.designFIR(cv)); return Self.designFIRMag((0...256).map { tm[$0] * ym[$0] }) } }
  static func designFIRMag(_ H: [Double]) -> [Float] {
    let N = 512, M = 255; var h = [Float](repeating: 0, count: 2 * M + 1)
    for m in -M...M { var v = H[0] + H[N / 2] * cos(Double.pi * Double(m))
      for k in 1..<(N / 2) { v += 2 * H[k] * cos(2 * .pi * Double(k * m) / Double(N)) }
      h[m + M] = Float(v / Double(N) * (0.5 + 0.5 * cos(.pi * Double(m) / Double(M + 1)))) }
    return h }
  /** the match's 20 s measured offline from the top of the file (≈ 1.5 s of work), the gain set, the play state put back */
  func preMatch(done: @escaping () -> Void) {
    let keepMode = p.mode, keepPos = readPos
    paused = true; offline = true
    DispatchQueue.global(qos: .userInitiated).async {
      let F = 512, fmt = AVAudioFormat(standardFormatWithSampleRate: self.sr, channels: 2)!
      let blk = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(F))!; blk.frameLength = AVAudioFrameCount(F)
      func fresh() { self.readPos = 0; self.makeTaps(); self.last = self.taps.map { $0.map { Optional($0) } }
        self.fdn = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8); self.fdnLP = [Float](repeating: 0, count: 8)
        self.toneHist = [[Float]](repeating: [Float](repeating: 0, count: 510), count: 2) }
      self.swapLocked { self.p.mode = .ours; self.resetMatch(); fresh() }
      self.paused = false
      self.measureMatchSpread(blk, F)
      self.paused = true
      self.measureAppleMatch()
      self.swapLocked { self.matchGain = self.matchTarget; self.p.mode = keepMode; fresh(); self.readPos = keepPos < self.N ? keepPos : 0 }
      self.offline = false
      DispatchQueue.main.async { done() }
    }
  }
  /* ★★ 12-25 VIRTUAL YPAO (Stuart: "if you can do Pink Noise you can run the YPAO calibration as if it were in the virtual
   *  users seating spot"): pink noise through ONE speaker at a time — high-passed at the crossover as the receiver plays it
   *  to a Small speaker, no sub — rendered through the whole room (HRIRs, reflections, tail, distances) and measured at
   *  the two ears (K-weighted, both ears' power, the first 1.5 s skipped while the room fills). Returns the level for each
   *  speaker that makes it as loud at the seat as the front pair, as YPAO's level step does. The levels as they were are
   *  left out of the measurement (all 0 dB) — the result replaces them. Distances, the room, the calibration switch: as set. */
  @Published var ypaoBusy = false   // ★ 12-27 one at a time: a second press while it measured crashed it (Stuart), nothing on screen said it was working
  func virtualYPAO(done: @escaping ([Float], Float?, [[Float]]) -> Void) {
    guard !ypaoBusy else { return }; ypaoBusy = true
    let keep = (feed, N, readPos, st, subParts, last, p.gain, matchOn, toneOn, p.version, p.mode)
    let keepSub = p.subGain
    paused = true
    DispatchQueue.global(qos: .userInitiated).async {
      Thread.sleep(forTimeInterval: 0.1)
      let n = Int(self.sr * 8), F = 512, skip = Int(self.sr * 1.5)
      var b = [Double](repeating: 0, count: 7), seed: UInt32 = 12345
      var pink = [Float](repeating: 0, count: n)
      for j in 0..<n { seed = seed &* 1664525 &+ 1013904223; let w = Double(Int32(bitPattern: seed)) / 2147483648.0
        b[0] = 0.99886 * b[0] + w * 0.0555179; b[1] = 0.99332 * b[1] + w * 0.0750759; b[2] = 0.96900 * b[2] + w * 0.1538520
        b[3] = 0.86650 * b[3] + w * 0.3104856; b[4] = 0.55000 * b[4] + w * 0.5329522; b[5] = -0.7616 * b[5] - w * 0.0168980
        pink[j] = Float((b[0] + b[1] + b[2] + b[3] + b[4] + b[5] + b[6] + w * 0.5362) * 0.05); b[6] = w * 0.115926 }
      if self.managed { pink = Self.lr4(pink, self.xoverHz, high: true) }
      let fmt = AVAudioFormat(standardFormatWithSampleRate: self.sr, channels: 2)!
      let blk = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(F))!; blk.frameLength = AVAudioFrameCount(F)
      let zero = [Float](repeating: 0, count: n)
      var lev = [Double](repeating: 0, count: NS), curves: [[Float]] = [], resp: [[Double]] = []
      self.offline = true; self.matchOn = false; self.toneOn = false
      for k in 0..<NS {
        self.swapLocked {
          var f = [[Float]](repeating: zero, count: NS); f[k] = pink
          self.feed = f; self.subParts = [[Float]](repeating: zero, count: NS); self.st = [zero, zero]; self.N = n; self.readPos = 0
          self.p.gain = [Float](repeating: 1, count: NS); self.p.mode = .ours; self.p.version += 1; self.makeTaps()
          self.last = self.taps.map { $0.map { Optional($0) } }
          self.fdn = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8); self.fdnLP = [Float](repeating: 0, count: 8)
          self.kw = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 8) }
        self.paused = false
        var w = 0, acc = 0.0
        var oL = [Float](repeating: 0, count: n), oR = oL
        while w + F <= n { self.renderOurs(F, blk.mutableAudioBufferList)
          let L = blk.floatChannelData![0], R = blk.floatChannelData![1]
          for i in 0..<F { let a = self.kweigh(0, L[i]) + self.kweigh(1, R[i]); if w + i >= skip { acc += a }; oL[w + i] = L[i]; oR[w + i] = R[i] }
          w += F }
        self.paused = true
        lev[k] = 10 * log10(acc / Double(n - skip) + 1e-30)
        /* ★ 12-25 (Stuart: "the cymbals have gone really washy" — "its the heights"): the EQ corrects THE ROOM ONLY, as a real
         *  YPAO's microphone hears it — this speaker in the room against the same speaker with no reflections, no tail and no
         *  beaming. The head (HRIR) is left alone: the tone calibration handles that, and the EQ now goes on top of it. */
        let keepRoom = (self.p.roomOn, self.p.beam)
        self.swapLocked {
          self.p.roomOn = false; self.p.beam = false; self.readPos = 0; self.p.version += 1; self.makeTaps()
          self.last = self.taps.map { $0.map { Optional($0) } }
          self.fdn = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8); self.fdnLP = [Float](repeating: 0, count: 8) }
        self.paused = false
        w = 0; var dL = [Float](repeating: 0, count: n), dR = dL
        while w + F <= n { self.renderOurs(F, blk.mutableAudioBufferList)
          for i in 0..<F { dL[w + i] = blk.floatChannelData![0][i]; dR[w + i] = blk.floatChannelData![1][i] }; w += F }
        self.paused = true
        self.swapLocked { self.p.roomOn = keepRoom.0; self.p.beam = keepRoom.1; self.p.version += 1; self.makeTaps() }
        let pl = Self.bandPowers(oL, from: skip), pr = Self.bandPowers(oR, from: skip)
        let ql = Self.bandPowers(dL, from: skip), qr = Self.bandPowers(dR, from: skip)
        var r = (0..<Self.eqCentres.count).map { b in 10 * log10((pl[b] + pr[b] + 1e-30) / (ql[b] + qr[b] + 1e-30)) }
        let mids = Self.eqCentres.indices.filter { Self.eqCentres[$0] >= 250 && Self.eqCentres[$0] <= 4000 }
        let mean = mids.map { r[$0] }.reduce(0, +) / Double(mids.count); r = r.map { $0 - mean }
        resp.append(r) }
      for k in 0..<NS {
        let r = resp[k]
        let floorHz = max(100, 1.5 * (self.managed ? self.xoverHz : 60)), topHz = 16000.0
        var cv: [Float] = Self.eqCentres.indices.map { b in
          let fc = Self.eqCentres[b]; if ISH[k] || fc < floorHz || fc > topHz { return 0 }   // the heights keep their own tone
          return Float(min(4, max(-8, -r[b]))) }
        let sm = cv; for b in 1..<(cv.count - 1) { cv[b] = 0.25 * sm[b - 1] + 0.5 * sm[b] + 0.25 * sm[b + 1] }   // a touch of smoothing
        curves.append(cv) }
      /* ★ 12-25 THE SUB TOO (Stuart: "add the sub to the auto level"): the left front FULL RANGE (no bass management) against
       *  the same noise's part below the crossover through the sub at 0 dB — both measured at the ears below the crossover;
       *  the sub level that makes them equal = bass management playing flat. The user's boost goes on top. */
      var subDB: Float? = nil
      if self.managed {
        var raw = [Float](repeating: 0, count: n); var bb = [Double](repeating: 0, count: 7); var sd: UInt32 = 999
        for j in 0..<n { sd = sd &* 1664525 &+ 1013904223; let w = Double(Int32(bitPattern: sd)) / 2147483648.0
          bb[0] = 0.99886 * bb[0] + w * 0.0555179; bb[1] = 0.99332 * bb[1] + w * 0.0750759; bb[2] = 0.96900 * bb[2] + w * 0.1538520
          bb[3] = 0.86650 * bb[3] + w * 0.3104856; bb[4] = 0.55000 * bb[4] + w * 0.5329522; bb[5] = -0.7616 * bb[5] - w * 0.0168980
          raw[j] = Float((bb[0] + bb[1] + bb[2] + bb[3] + bb[4] + bb[5] + bb[6] + w * 0.5362) * 0.05); bb[6] = w * 0.115926 }
        let low = Self.lr4(raw, self.xoverHz, high: false)
        func run(_ f0: [Float], _ sub0: [Float], _ sg: Float) -> Double {
          self.swapLocked {
            var f = [[Float]](repeating: zero, count: NS); f[0] = f0
            var sp = [[Float]](repeating: zero, count: NS); sp[0] = sub0
            self.feed = f; self.subParts = sp; self.N = n; self.readPos = 0; self.p.subGain = sg
            self.p.gain = [Float](repeating: 1, count: NS); self.p.version += 1; self.makeTaps(); self.last = self.taps.map { $0.map { Optional($0) } }
            self.fdn = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8); self.fdnLP = [Float](repeating: 0, count: 8) }
          self.paused = false
          var outL = [Float](repeating: 0, count: n), outR = outL, w = 0
          while w + F <= n { self.renderOurs(F, blk.mutableAudioBufferList)
            for i in 0..<F { outL[w + i] = blk.floatChannelData![0][i]; outR[w + i] = blk.floatChannelData![1][i] }; w += F }
          self.paused = true
          let lL = Self.lr4(outL, self.xoverHz, high: false), lR = Self.lr4(outR, self.xoverHz, high: false)
          var a = 0.0; for j in skip..<n { a += Double(lL[j] * lL[j] + lR[j] * lR[j]) }; return a }
        let full = run(raw, zero, 0), viaSub = run(zero, low, 1)
        if full > 1e-20 && viaSub > 1e-20 { subDB = Float(10 * log10(full / viaSub) * 2).rounded() / 2 } }
      self.swapLocked {
        self.feed = keep.0; self.N = keep.1; self.readPos = keep.2; self.st = keep.3; self.subParts = keep.4; self.last = keep.5
        self.p.gain = keep.6; self.p.mode = keep.10; self.p.subGain = keepSub; self.p.version = keep.9 + 1 }
      self.matchOn = keep.7; self.toneOn = keep.8; self.offline = false; self.paused = false
      let ref = (lev[0] + lev[1]) / 2
      let out = lev.map { Float((ref - $0) * 2).rounded() / 2 }   // half-dB steps, as a receiver's trims
      DispatchQueue.main.async { self.ypaoBusy = false; done(out, subDB, curves) }
    }
  }
  var lfeOn = true, curURL: URL? = nil
  func toneApply(_ F: Int, _ oL: UnsafeMutablePointer<Float>, _ oR: UnsafeMutablePointer<Float>) {
    let fir = toneFIRNow, L = fir.count - 1
    if toneBuf.count < F + L { toneBuf = [Float](repeating: 0, count: F + L); toneOut = [Float](repeating: 0, count: F) }
    for (c, o) in [oL, oR].enumerated() {
      for i in 0..<L { toneBuf[i] = toneHist[c][i] }
      for i in 0..<F { toneBuf[L + i] = o[i] }
      for i in 0..<L { toneHist[c][i] = toneBuf[F + i] }
      vDSP_conv(toneBuf, 1, fir, 1, &toneOut, 1, vDSP_Length(F), vDSP_Length(L + 1))
      for i in 0..<F { o[i] = toneOut[i] } }
  }
  var frontLag = 0   // makeTaps: the fronts' arrival after the earliest speaker
  var subDelay = 0, hrirDC: Float = 1, managed = true, xoverHz: Double = 160
  /** BASS MANAGEMENT as a real AV receiver: every speaker loses everything below fc (LR4 high-pass), the sub gets each speaker's
   *  part below fc (LR4 low-pass) — LR4 high + low sum flat. Off = full-range speakers, no sub. */
  /** an RBJ peaking EQ (48 kHz) */
  static func peak(_ x: [Float], _ f0: Double, _ db: Double, _ q: Double) -> [Float] {
    let A = pow(10, db / 40), w = 2 * Double.pi * f0 / 48000, al = sin(w) / (2 * q), a0 = 1 + al / A
    let b0 = (1 + al * A) / a0, b1 = -2 * cos(w) / a0, b2 = (1 - al * A) / a0, a1 = b1, a2 = (1 - al / A) / a0
    var y = [Float](repeating: 0, count: x.count); var z1 = 0.0, z2 = 0.0
    for j in 0..<x.count { let v = Double(x[j]); let o = b0 * v + z1; z1 = b1 * v - a1 * o + z2; z2 = b2 * v - a2 * o; y[j] = Float(o) }
    return y }
  static func lr4(_ x: [Float], _ fc: Double, high: Bool) -> [Float] {
    let w = tan(Double.pi * fc / 48000), k2 = w * w, q = sqrt(2.0), a0 = 1 + q * w + k2
    let b0 = high ? 1 / a0 : k2 / a0, b1 = high ? -2 / a0 : 2 * k2 / a0, b2 = b0, a1 = 2 * (k2 - 1) / a0, a2 = (1 - q * w + k2) / a0
    var y = [Float](repeating: 0, count: x.count); var z = [Double](repeating: 0, count: 8)
    for j in 0..<x.count { var v = Double(x[j])
      for stg in 0..<2 { let o = stg * 4; let u = b0 * v + b1 * z[o] + b2 * z[o + 1] - a1 * z[o + 2] - a2 * z[o + 3]; z[o + 1] = z[o]; z[o] = v; z[o + 3] = z[o + 2]; z[o + 2] = u; v = u }
      y[j] = Float(v) }
    return y
  }
  /* ★★ 12-24 (Stuart's crash, Steer 13): the 7 splits wrote ONE shared array from 7 threads (copy-on-write races → trap), and
   *  two rebuilds could run at once (sliders). Now: each result in its own slot (a buffer pointer), the rebuilds one at a time
   *  on a serial queue, only the newest one lands, and the centre's own split runs there too (it froze the window). */
  private let manageQ = DispatchQueue(label: "steer.manage", qos: .userInitiated)
  /* ★★ 12-24 (Stuart's 2nd crash, in tail() on the audio thread): the main thread swapped `feed` while the render read it — the old
   *  arrays freed under it. Swaps now take this lock; the render only TRIES it (never waits on the audio thread): busy = one
   *  block of silence, never a crash. The old arrays are released after the unlock. */
  private let rlock: UnsafeMutablePointer<os_unfair_lock> = { let l = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1); l.initialize(to: os_unfair_lock()); return l }()
  func swapLocked(_ body: () -> Void) {
    var keep: [Any] = [feed, subParts, eqFeed, raw]   // freed outside the lock
    os_unfair_lock_lock(rlock); body(); os_unfair_lock_unlock(rlock)
    keep.removeAll()
  }
  private var manageGen = 0
  /** ★ 12-25 night every speaker's feed processing (tone / YPAO EQ, decorrelated heights, Dolby height cue, front air, the centre
   *  folded in or Small) — one function, used by manage() and by bake() (impulses through it = the app's per-speaker filters) */
  /* ★★★ 12-27 TOP SPARKLE (Stuart, fronts at 45°: "the top sparkle of cymbal still missing"): out there the ear loses 2–4 dB more at
   *  12.5–14 kHz than at 30°. A steep shelf (corner 11.5 kHz, Q 1.1) on L, R and the centre's sound — above front air, and above the
   *  12-25 shelf from 9 kHz that brought the upper mids up with it. 0 = exactly as before. */
  static var sparkDB: Float = 0
  /* ★★ 12-27 THE SIDES AND REARS (Stuart, Enter Sandman 5.1: "were off to never never land in the rears … is a bit muted now"): the
   *  160 Hz fill gave them +3–5 dB of low body and front air / sparkle passed them by. Both off = exactly as before. */
  static var rearNoFill = false, rearAir = false
  static func hiShelf(_ x: [Float], _ f0: Double, _ db: Double, _ q: Double) -> [Float] {
    let A = pow(10, db / 40), w = 2 * Double.pi * f0 / 48000, c = cos(w), k = 2 * sqrt(A) * sin(w) / (2 * q)
    let a0 = (A + 1) - (A - 1) * c + k
    let b0 = A * ((A + 1) + (A - 1) * c + k) / a0, b1 = -2 * A * ((A - 1) + (A + 1) * c) / a0, b2 = A * ((A + 1) + (A - 1) * c - k) / a0
    let a1 = 2 * ((A - 1) - (A + 1) * c) / a0, a2 = ((A + 1) - (A - 1) * c - k) / a0
    var y = [Float](repeating: 0, count: x.count); var z1 = 0.0, z2 = 0.0
    for j in 0..<x.count { let v = Double(x[j]); let o = b0 * v + z1; z1 = b1 * v - a1 * o + z2; z2 = b2 * v - a2 * o; y[j] = Float(o) }
    return y }
  static func processFeeds(_ src: [[Float]], tExH: Bool, yF: [[Float]], hDec: Bool, hCue: Float, fAir: Float, cOff: Bool, cSmall: Bool, cHz: Double, dip: Float = 0, dipWide: Bool = false) -> [[Float]] {
    var r = src
      /* ★★★ 12-24 TONE CALIBRATION ON EVERY SPEAKER BUT THE HEIGHTS (Stuart: tone cal "does the big effect, with it off it
       *  sucks", but it made the heights "act like side surrounds"). The calibration is one linear-phase FIR, the same on both
       *  ears and fixed — so on the feeds it is the same as on the output for those speakers (their reflections and tail too).
       *  The heights get the same 255-sample delay, no EQ: everything stays aligned, and the ear's height cue survives. */
      if (tExH || !yF.isEmpty) && r.count == NS {
        let h = Self.toneFIR, L = h.count - 1, D = L / 2, yOn = !yF.isEmpty
        let src7 = r; var out7 = [[Float]](repeating: [], count: NS)
        out7.withUnsafeMutableBufferPointer { ob in let op = ob
          DispatchQueue.concurrentPerform(iterations: NS) { s in
            let x = src7[s], n = x.count; guard n > 0 else { return }
            var y = [Float](repeating: 0, count: n)
            if yOn && !ISH[s] { let hh = yF[s]; var a = [Float](repeating: 0, count: n + L); for j in 0..<n { a[L + j] = x[j] }
                     vDSP_conv(a, 1, hh, 1, &y, 1, vDSP_Length(n), vDSP_Length(L + 1)) }
            else if ISH[s] { if n > D { for j in D..<n { y[j] = x[j - D] } } }
            else { var a = [Float](repeating: 0, count: n + L); for j in 0..<n { a[L + j] = x[j] }
                   vDSP_conv(a, 1, h, 1, &y, 1, vDSP_Length(n), vDSP_Length(L + 1)) }
            op[s] = y } }
        for s in 0..<NS where !out7[s].isEmpty { r[s] = out7[s] } }
      /* ★★★ 12-24 DOLBY'S HEIGHT CUE on the heights only (Stuart sent the Dolby Elevation Speaker crossover, US patent fig. 14B):
       *  flat to ~1 kHz, a shallow −0.5 dB dip 1.5–4 kHz, +2 dB at ~7 kHz (the ear's "above" band), a −4.5 dB notch at ~12 kHz.
       *  `heightCue` scales the whole curve (1 = Dolby's, 2 = twice); the other speakers and the tone calibration untouched. */
      /* ★ 12-25 DECORRELATED HEIGHTS (Stuart, To Rid the Disease: cymbals "hollow" — "yes its the heights"; a 10 ms delay
       *  "sharpened up a touch" but "now echoey"): the upmix's tops ARE the fronts' signal (masked), so they line up with
       *  the fronts at every frequency and comb (±3–4 dB at −6…−10 dB). Four Schroeder all-passes per side (g 0.5, prime delays
       *  1.1–6.9 ms, different L/R): the same tone and level, the phase scrambled — no comb, and no single delay to hear as an echo. */
      if hDec && r.count == NS {
        let dl = heightSets()
        let hs = (0..<NS).filter { ISH[$0] }   // ★ 12-26 every height, its own primes (5.1.2: 5 and 6 as before)
        let srcH = hs.map { r[$0] }; var oH = [[Float]](repeating: [], count: hs.count)
        oH.withUnsafeMutableBufferPointer { ob in let op = ob
          DispatchQueue.concurrentPerform(iterations: hs.count) { c in
            var x = srcH[c]; let n = x.count
            for D in dl[c % dl.count] { var y = [Float](repeating: 0, count: n); let g: Float = 0.5
              for j in 0..<n { let xd = j >= D ? x[j - D] : 0, yd = j >= D ? y[j - D] : 0; y[j] = -g * x[j] + xd + g * yd }
              x = y }
            op[c] = x } }
        for (c, sIdx) in hs.enumerated() { r[sIdx] = oH[c] } }
      if hCue > 0 && r.count == NS {
        let bands: [(f: Double, db: Double, q: Double)] = [(2500, -0.5, 0.7), (7000, 2.0, 2.0), (12000, -4.5, 4.0)]
        for s in 0..<NS where ISH[s] { for b in bands { r[s] = Self.peak(r[s], b.f, b.db * Double(hCue), b.q) } } }
      /* ★ 12-25 FRONT AIR (Stuart, Opeth Deliverance: "the cymbals in the fronts need a little sharpness"): measured −2…−3.3 dB at
       *  8–10 kHz vs the fold (the HRIRs' pinna notch). A lift centred at 10 kHz, Q 1.2 (≈ 7.5–13 kHz), on L and R ONLY — above
       *  the upper mids (the air-above-9-kHz shelf "brings in some of the upper mid range which looses the sharpness"). */
      if fAir > 0 && r.count == NS {
        let a0 = r[0], a1 = r[1]
        // ★ 12-25 16:10 lower + broader (Stuart, Masters Apprentices "very V curve on the opening guitars": with the heights
        //   diffuse + firing down, the dip moved to 6–8 kHz, −2…−4 dB vs the fold): 8 kHz, Q 0.8 ≈ 5.5–12 kHz
        let o = [a0, a1].map { Self.peak($0, 8000, Double(fAir), 0.8) }
        r[0] = o[0]; r[1] = o[1] }
      if rearAir && r.count == NS { for s in 3..<NS where !ISH[s] {
        if fAir > 0 { r[s] = Self.peak(r[s], 8000, Double(fAir), 0.8) }; if sparkDB > 0 { r[s] = Self.hiShelf(r[s], 11500, Double(sparkDB), 1.1) } } }
      if sparkDB > 0 && r.count == NS { for s in 0..<3 { r[s] = Self.hiShelf(r[s], 11500, Double(sparkDB), 1.1) } }
      /* ★★★ 12-27 THE 160 Hz DIP FILLED (Stuart, Fat Bottomed Girls in the app: "killing the guitar riff … I think it lives in the
       *  dip"): the front wall's dip took 8–9 dB off the riff's 148 and 225 Hz. A lift at 165 Hz, Q 1.6, on every ear-level
       *  speaker, or on all but the centre (`dipWide`: "the bass in the centre gets really clean but the riff … wide gets cut").
       *  Before the centre is folded into the fronts, so the two stay apart. The heights carry nothing down there. */
      if dip > 0 && r.count == NS { for s in 0..<NS where !ISH[s] && !(dipWide && s == 2) && !(rearNoFill && s > 2) { r[s] = Self.peak(r[s], 165, Double(dip), 1.6) } }
      // ★★ 12-24 CENTRE OFF (Stuart: "the centre toggle") = the app on a parametric-stereo station (VibeRoom.centreSpread 1):
      //   no centre speaker, its feed into the fronts at −3 dB each (cos 90° = 0 to C, sin 90° · 0.707 to L and R)
      if cOff && r.count == NS && r[2].count == r[0].count {
        let c = r[2]; for j in 0..<c.count { r[0][j] += 0.70710678 * c[j]; r[1][j] += 0.70710678 * c[j] }
        r[2] = [Float](repeating: 0, count: c.count) }
      /* ★★★ 12-24 SMALL CENTRE (Stuart: "the centre is handling too much … it has the full bass weight to it, nearly all centre
       *  speakers are small vocal only speakers") — as an AV receiver's Centre: SMALL with the fronts LARGE: the centre keeps
       *  what is above its crossover (LR4), and its bass goes to the fronts at −3 dB each (the same power, still centred, carried
       *  by the big speakers). The upmix sends everything centred below 80→150 Hz to C (lowC) — the kick and the bass guitar. */
      else if cSmall && r.count == NS && r[2].count == r[0].count {
        let c = r[2], lo = Self.lr4(c, cHz, high: false), hi = Self.lr4(c, cHz, high: true)
        for j in 0..<c.count { r[0][j] += 0.70710678 * lo[j]; r[1][j] += 0.70710678 * lo[j] }
        r[2] = hi }
    return r
  }
  /** the speakers' feed filters with the mid fill multiplied in (L R C Ls Rs; the heights' entries unused) — manage() and bake2() */
  static func withMidFill(_ yF: [[Float]], tExH: Bool, mFill: Float) -> [[Float]] {
    guard mFill > 0 else { return yF }
    let mm = firMag(designFIR(midFillCurve.map { $0 * mFill }))
    var delta = [Float](repeating: 0, count: 511); delta[255] = 1
    return (0..<NS).map { s in
      let base = !yF.isEmpty ? yF[s] : (tExH ? toneFIR : delta)
      if ISH[s] { return base }
      let bm = firMag(base); return designFIRMag((0...256).map { bm[$0] * mm[$0] }) }
  }
  /** ★★ 12-31 counts every call: a slider's new value reaches the engine only when it is LET GO, after its text has changed, so the live room (Live.rebuild) had already been made again with the OLD value and never took the new one (Stuart: "I dont think the midbass fullness slider is doing anything"; Body, Front air, Sparkle and Height cue too) */
  var asked = 0
  func manage(on: Bool, fc: Double) {
    managed = on; xoverHz = fc; asked += 1
    guard !raw.isEmpty else { return }
    manageGen += 1
    let gen = manageGen, src0 = raw, st0 = st, lay = layout, ownH = ownHeights, cOff = centreOff, cRHz = centreReflHz, mFill = midFill, cSmall = centreSmall, cHz = centreHz, hCue = heightCue, tExH = toneExHeights, yF = ypaoEQ && ypaoFIR.count == NS ? (toneExHeights ? ypaoFIRTone : ypaoFIR) : [], hDec = heightDecor, fAir = frontAirDB, dipF = dipFillDB, dipW = dipFillWide
    manageQ.async {
      /* ★★ 12-25 night MID FILL (Stuart: "its tha low mid range fullness that gets cut when we spread the audio to speakers"):
       *  at his settings the speakers sit 1.5–3 dB under the stereo from 0.8 to 2 kHz (−2.4…−3.9 at 1.6 kHz) — the head's
       *  response to sound from the front; the reflections had been filling it. Steer.midFillCurve = that loss averaged over
       *  Parabola, Black Sabbath and Radio X Classic Rock, inverted, smoothed, 250 Hz–3 kHz only; on L R C Ls Rs (not the
       *  heights), multiplied into their tone/YPAO filter (one FIR, the heights' delay unchanged). midFill scales it. */
      let yF = Self.withMidFill(yF, tExH: tExH, mFill: mFill)
      /* ★★★ 12-26 LAYOUT (Stuart: "can you add 2.1 5.1 (no heights) to steer"). The upmix is unchanged; its feeds are folded as a
       *  receiver with fewer speakers would: 5.1 = each height into the surround below it (its side). 2.1 = NO UPMIX (Stuart: "2.1
       *  should just be the stereo played on virtual speakers in a virtual room"): the original stereo (a surround file: its own
       *  stereo fold) on the front pair, the rest silent. The feeds are aligned with st (upmix() takes its latency off). */
      var src = src0
      let real714 = ownH   // ★ 12-27 the file's own heights (load())
      // the folds for a file whose sides, rears (and tops) are its own: 5.1 = each top into the ear-level speaker below it; 2.1 = the stereo
      if lay != 0 && NS != 7 && src.count == NS && NS == 11 {
        let n = src[0].count, z = [Float](repeating: 0, count: n)
        if lay == 1 { for (t, b) in [(7, 3), (8, 4), (9, 5), (10, 6)] { for j in 0..<n { src[b][j] += src[t][j] }; src[t] = z } }
        else if st0.count == 2 && st0[0].count == n && st0[1].count == n { src = [st0[0], st0[1]] + [[Float]](repeating: z, count: NS - 2) } }
      if lay != 0 && src.count == 7 && src[0].count > 0 && src.allSatisfy({ $0.count == src[0].count }) {
        let n = src[0].count
        if lay == 1 { for j in 0..<n { src[3][j] += src[5][j]; src[4][j] += src[6][j]; src[5][j] = 0; src[6][j] = 0 } }
        else if st0.count == 2 && st0[0].count == n && st0[1].count == n {
          src = [st0[0], st0[1]] + [[Float]](repeating: [Float](repeating: 0, count: n), count: 5) }
      }
      src = expandFeeds(src)   // ★ 12-26 7.1.4 / 13.1: the seven feeds shared out over this layout's speakers
      /* ★★ 12-25 night CENTRE REFLECTIONS (Stuart, Vienna at max reflections: the voice "a bit reverby"; −30 "the voice becomes
       *  more solid"; Pink Floyd's wide guitars fuller at max): the centre is folded into L/R here (as processFeeds did), and the
       *  folded centre is KEPT, so renderOurs can take its share of the L/R reflections back down to its own level. */
      var r = Self.processFeeds(src, tExH: tExH, yF: yF, hDec: hDec && !real714, hCue: hCue, fAir: fAir, cOff: false, cSmall: cOff ? false : cSmall, cHz: cHz, dip: dipF, dipWide: dipW)
      var cf: [Float] = []
      if cOff && r.count == NS && r[2].count == r[0].count {
        let c = r[2]; for j in 0..<c.count { r[0][j] += 0.70710678 * c[j]; r[1][j] += 0.70710678 * c[j] }
        cf = c; r[2] = [Float](repeating: 0, count: c.count) }
      var f = [[Float]](repeating: [], count: NS), parts = [[Float]](repeating: [], count: NS)
      if on {
        let rr = r
        f.withUnsafeMutableBufferPointer { fb in parts.withUnsafeMutableBufferPointer { pb in
          let fp = fb, pp = pb
          DispatchQueue.concurrentPerform(iterations: NS) { s in fp[s] = Self.lr4(rr[s], fc, high: true); pp[s] = Self.lr4(rr[s], fc, high: false) } } }
      } else { f = r; for s in 0..<NS { parts[s] = [Float](repeating: 0, count: r[s].count) } }
      if on && !cf.isEmpty { cf = Self.lr4(cf, fc, high: true) }   // (its bass went to the sub with L/R's, untouched)
      /* ★★ 12-25 night (Stuart, Vienna at −30: "too thin and nasally"): the centre's reflections carried its body (125–400 Hz)
       *  and smoothed the phantom centre's ~1.5–2 kHz comb. Only ABOVE centreReflHz is taken down — the echo you hear as reverb;
       *  below it the voice keeps the room's reflections. 0 Hz = all of it, as the first version. */
      if !cf.isEmpty && cRHz > 0 { cf = Self.lr4(cf, cRHz, high: true) }
      DispatchQueue.main.async {
        guard gen == self.manageGen else { return }   // a newer rebuild is on its way
        self.paused = true; for q in self.players + [self.subPlayer, self.stereoPlayer] { q.stop() }
        self.swapLocked { self.feed = f; self.cFold = cf; self.subParts = parts; self.eqFeed = []; self.last = [[Tap?]](repeating: [Tap?](repeating: nil, count: NI), count: NS) }
        self.eqKey = [Int](repeating: -1, count: NS); self.refreshEQ()
        // ★ 12-25 a new file's loudness match measured BEFORE it plays (Stuart, Opeth Deliverance: "fire up nice and loud then
        //   drop its level massively" — it started on the last song's gain and eased down)
        if self.needPreMatch && self.matchOn { self.needPreMatch = false; self.preMatch { self.schedule(from: self.readPos); self.paused = false; self.managedVersion += 1 } }
        else { self.schedule(from: self.readPos); self.paused = false; self.managedVersion += 1 } }
    }
  }
  var N = 0, readPos = 0, offline = false
  var paused = true { didSet { if !paused && !offline && Live.shared.on { paused = true } } }   // ★ 12-27 never a loaded file on top of the live input
  var centreOff = false
  var ownHeights = false   // ★ 12-27 a real 7.1.4 file is loaded: its tops are not decorrelated
  var cFold: [Float] = []        // the folded centre (high-passed as the feeds), for its own reflections
  var midFill: Float = 0
  static let heads: [(name: String, file: String, what: String)] = [("KU100", "hrir.bin", "Neumann KU100 dummy head (no torso)"),
    ("KEMAR", "hrir-kemar.bin", "KEMAR dummy head and torso"), ("H3", "hrir-h3.bin", "a measured listener"),
    ("H4", "hrir-h4.bin", "a measured listener"), ("H5", "hrir-h5.bin", "a measured listener")]
  var headName = "KU100"
  static func openHead(_ pick: String) -> (String, HRIRSet) {
    let res = Bundle.main.resourceURL!
    let url = res.appendingPathComponent(heads.first { $0.name == pick }?.file ?? "hrir.bin")
    if FileManager.default.fileExists(atPath: url.path) { return (pick, HRIRSet(url: url)) }
    return ("KU100", HRIRSet(url: res.appendingPathComponent("hrir.bin"))) }
  /** what Steer works out from the head once: the 3 kHz split for treble beaming, its DC, the sub's delay (the ear's peak) */
  func deriveHead() {
    makeLo()   // never on the audio thread
    var dc: Float = 0; for i in 0..<hrir.n { for e in 0..<2 { var sm: Float = 0; for t in 0..<T { sm += hrir.ir[(i * 2 + e) * T + t] }; dc += abs(sm) } }
    hrirDC = dc / Float(hrir.n * 2)
    let f0 = hrir.nearest(P3(x: 0, y: 0, z: 1)); var pk = 0; var pv: Float = 0
    for t in 0..<T { let v = abs(hrir.ir[(f0 * 2) * T + t]) + abs(hrir.ir[(f0 * 2 + 1) * T + t]); if v > pv { pv = v; pk = t } }
    subDelay = pk; diffuseE = -1 }
  /* ★★ 12-26 THE HEAD CHANGES LIVE (Stuart: "change the head and the whole app closes and opens again so cant do a direct A/B").
   *  The engine pauses (no render runs), the head and everything made from it is swapped, the taps rebuilt, the engine resumes
   *  at the same place — a moment's gap, not a relaunch. */
  func setHead(_ pick: String) {
    guard pick != headName else { return }
    let (nm, set) = Self.openHead(pick)
    eng.pause()
    swapLocked { hrir = set; T = set.taps; headName = nm
      irBuf = [[], []]; last = [[Tap?]](repeating: [Tap?](repeating: nil, count: NI), count: NS); tapsVersion = -1 }
    deriveHead()
    eqKey = [Int](repeating: -1, count: NS); eqFeed = []
    makeTaps(); setupTail()
    try? eng.start()
    setToneCal(own: toneOwnPref)
    if eqOn { refreshEQ() }
  }
  var layout = 0   // ★ 12-26 0 = 5.1.2 (all seven), 1 = 5.1 (heights into the surrounds), 2 = 2.1 (all into the fronts)
  static let midFillCurve: [Float] = [-0.0, -0.0, -0.0, -0.0, 0.0, 0.0, 0.0, -0.26, -0.46, -0.08, 0.32, 0.75, 1.59, 1.62, 1.95, 2.38, 1.4, -0.22, -0.71, -0.0, -0.0, 0.0, 0.0, -0.0, -0.0, 0.0, 0.0, 0.0]   // dB at eqCentres (50 Hz … 25 kHz, third octaves)
  var centreReflHz: Double = 800   // (the view's default)
  var centreReflDB: Float? = nil // nil = the room's reflections; else the folded centre's reflections, dB (same scale)
  var centreSmall = false, centreHz: Double = 160
  var heightCue: Float = 0
  var frontAirDB: Float = 0
  var dipFillDB: Float = 0, dipFillWide = false   // ★ 12-27 the 160 Hz dip filled
  var heightDecor = false
  var toneExHeights = false
  var taps: [[Tap]] = [], last: [[Tap?]] = [], tapsVersion = -1
  var seg: [Float] = [], c1: [Float] = [], c2: [Float] = []
  @Published var status = "Loading…"
  @Published var title = ""
  /** ★ 12-25 (Stuart: "when a 5.1 file has a genuine centre channel the centre speaker needs to activate again"): set on
   *  every load — true for a surround file whose C channel carries sound (rms over −60 dBFS); the view switches the
   *  centre on for it, and back to the listener's own choice for the next file without one. */
  @Published var loads = 0
  var fileHasCentre = false
  var fileIsSurround = false   // ★ a real multichannel file (its own L R C Ls Rs) — the view swaps to the 5.1 levels
  var appleBlend: Float = 0, gApple: Float = 1

  init() {
    let res = Bundle.main.resourceURL!
    /* ★★★ 12-26 THE HEAD (Stuart: "can we try some of those other HRTF settings too"): SADIE II (University of York, Apache 2.0)
     *  — KU100 (the default, hrir.bin), KEMAR (D2, with a torso) and three measured people (H3–H5, 5° grid), each mirror-
     *  symmetrised and scaled to the KU100's average energy. Chosen in the view (relaunches) or STEER_HRIR for a batch. */
    let (nm, set) = Self.openHead(HEAD_PICK)
    headName = nm; hrir = set; T = hrir.taps
    deriveHead(); setToneCal(own: ProcessInfo.processInfo.environment["STEER_TONE"] != "KU100")
    swapLocked { last = [[Tap?]](repeating: [Tap?](repeating: nil, count: NI), count: NS) }
    let stereo = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!, mono = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
    src = AVAudioSourceNode(format: stereo) { [unowned self] _, _, frames, abl -> OSStatus in
      if self.offline { let o = UnsafeMutableAudioBufferListPointer(abl); for b in o { memset(b.mData!, 0, Int(b.mDataByteSize)) }; return noErr }
      self.renderOurs(Int(frames), abl); return noErr }
    eng.attach(src); eng.connect(src, to: eng.mainMixerNode, format: stereo)
    eng.attach(env)
    env.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
    env.distanceAttenuationParameters.distanceAttenuationModel = .inverse
    env.distanceAttenuationParameters.referenceDistance = 1; env.distanceAttenuationParameters.rolloffFactor = 1
    env.reverbParameters.enable = true; env.reverbParameters.loadFactoryReverbPreset(.mediumRoom); env.reverbParameters.level = 0
    for _ in 0..<NS { let q = AVAudioPlayerNode(); eng.attach(q); eng.connect(q, to: env, format: mono); q.renderingAlgorithm = .HRTFHQ; q.sourceMode = .pointSource; players.append(q) }
    eng.attach(appleGainNode); eng.attach(subGainNode)
    eng.connect(env, to: appleGainNode, format: nil); eng.connect(appleGainNode, to: eng.mainMixerNode, format: nil)
    eng.attach(subPlayer); eng.connect(subPlayer, to: subGainNode, format: mono); eng.connect(subGainNode, to: eng.mainMixerNode, format: mono)
    eng.attach(stereoPlayer); eng.connect(stereoPlayer, to: eng.mainMixerNode, format: stereo)
    if ProcessInfo.processInfo.environment["STEER_SETTINGS"] == nil { try! eng.start() }   // batch renders never open the audio device (pops in the headphones)
    let demo = res.appendingPathComponent("drummer.wav")
    // ★ tests: STEER_MUTE=1 plays silently, STEER_OPEN=<file> opens one at launch
    if ProcessInfo.processInfo.environment["STEER_MUTE"] != nil { eng.mainMixerNode.outputVolume = 0 }
    if let o = ProcessInfo.processInfo.environment["STEER_OPEN"] { load(URL(fileURLWithPath: o)) }
    else if FileManager.default.fileExists(atPath: demo.path) { load(demo) } else { status = "Drop a music file here (stereo is upmixed, 5.1 plays as it is)" }
  }

  // ── loading: any audio file → 48 kHz stereo → our upmix (offline, once) → feeds
  func load(_ url: URL) {
    // ★ 12-25 the same song reloaded (a switch that rebuilds the upmix) carries on where it was (Stuart: "every change restarts
    //   the song and I have to find where I was again")
    let resume = url == curURL ? readPos : 0
    curURL = url
    paused = true; for q in players + [subPlayer, stereoPlayer] { q.stop() }
    DispatchQueue.main.async { self.status = "Upmixing…"; self.title = url.deletingPathExtension().lastPathComponent }
    DispatchQueue.global(qos: .userInitiated).async {
      /* ★ 12-25 A REAL 5.1 FILE (Stuart: "I would love to see the dots move about with a true 5.1 source"): its own channels
       *  straight to the speakers — L R C Ls Rs as they are, the heights from our upmix (below), the LFE (+10 dB, as a receiver plays it)
       *  into the fronts half each, so the bass management takes it to the sub. Stereo files are upmixed as before. */
      var l: [Float] = [], r: [Float] = [], f: [[Float]] = [], multi = false, hasC = false
      DispatchQueue.main.async { self.status = "Reading…" }
      let src = Self.viaFFmpeg(url) ?? url
      defer { if src != url { try? FileManager.default.removeItem(at: src) } }
      var real714 = false
      let b71 = Self.read71(src)   // a 7.1 file
      if NS == 11, let m = Self.read714(src) {
        /* its own twelve channels straight to the eleven speakers + the sub: no upmix, no shares, and no height decorrelation
         *  (manage(): that is for heights COPIED from the fronts; real ones must stay in phase or an object between two smears).
         *  Same trim and LFE as a 5.1 file. "Original stereo" = the usual fold, each top with the surround / front below it. */
        multi = true; real714 = true
        let n = m[0].count, lfe: Float = 3.1622777 * 0.5, t: Float = 0.447, k: Float = 0.70710678
        var o = [0, 1, 2, 6, 7, 4, 5, 8, 9, 10, 11].map { m[$0] }
        if self.lfeOn { for j in 0..<n { o[0][j] += lfe * m[3][j]; o[1][j] += lfe * m[3][j] } }
        var cp: Float = 0; vDSP_measqv(m[2], 1, &cp, vDSP_Length(n)); hasC = cp > 1e-6
        f = o.map { $0.map { $0 * t } }
        l = [Float](repeating: 0, count: n); r = l
        for j in 0..<n { let c = k * m[2][j]
          l[j] = m[0][j] + c + k * (m[4][j] + m[6][j] + m[8][j] + m[10][j]); r[j] = m[1][j] + c + k * (m[5][j] + m[7][j] + m[9][j] + m[11][j]) }
        var pk: Float = 0, pr: Float = 0; vDSP_maxmgv(l, 1, &pk, vDSP_Length(n)); vDSP_maxmgv(r, 1, &pr, vDSP_Length(n))
        let top = max(pk, pr); if top > 0.891 { var g = 0.891 / top; vDSP_vsmul(l, 1, &g, &l, 1, vDSP_Length(n)); vDSP_vsmul(r, 1, &g, &r, 1, vDSP_Length(n)) }
      } else if let m = b71 != nil ? Self.fold71(b71!) : Self.read51(src) {
        multi = true
        let n = m[0].count, lfe: Float = 3.1622777 * 0.5
        var fl = m[0], fr = m[1]
        if self.lfeOn { for j in 0..<n { fl[j] += lfe * m[3][j]; fr[j] += lfe * m[3][j] } }   // ★ 12-25 switchable: the fold to stereo has no LFE
        /* ★ −6 dB: a discrete mix has every channel at full level, where the upmix SPLITS one stereo pair's energy — measured
         *  12-25 on NIN Closer with the generic room: +2 dB louder than its own stereo downmix through the upmix, peaks +5.9 dB
         *  over full scale (Stuart: "really distorted and overcooked"). Halved, it peaks just under 0 dBFS. */
        let t: Float = 0.447   // −7 dB: with the heights in, −6 dB clipped 44 samples on NIN Closer
        /* ★ 12-25 THE HEIGHTS FROM OUR UPMIX (Stuart: "our upmixer doesnt upmix 5.1 which for the base layer isnt needed but
         *  the heights are gone"): the five discrete channels stay the mix's own; Lh / Rh are what the upmix makes from the
         *  file's own front pair — its ambience above ~1 kHz, exactly as it makes them from a stereo file. */
        var cp: Float = 0; vDSP_measqv(m[2], 1, &cp, vDSP_Length(n)); hasC = cp > 1e-6
        let up = Self.upmix(m[0], m[1])
        f = [fl, fr, m[2], m[4], m[5], up[5], up[6]].map { $0.map { $0 * t } }
        if let b = b71, NS >= 11 { f = expandFeeds(f); for (s, c) in [(3, 6), (4, 7), (5, 4), (6, 5)] { f[s] = b[c].map { $0 * t } } }   // the heights shared as ever; the sides and rears are the file's own
        l = [Float](repeating: 0, count: n); r = l
        for j in 0..<n { let c = 0.70710678 * m[2][j]; l[j] = m[0][j] + c + 0.70710678 * m[4][j]; r[j] = m[1][j] + c + 0.70710678 * m[5][j] }
        // ★ 12-25 the fold scaled to peak at −1 dBFS when it would go over (it clipped by up to +3 dB on loud mixes — a clipped
        //   "Original stereo" sounds fuller and is not a fair reference)
        var pk: Float = 0, pr: Float = 0; vDSP_maxmgv(l, 1, &pk, vDSP_Length(n)); vDSP_maxmgv(r, 1, &pr, vDSP_Length(n))
        //   ★ but never more than −3 dB (Opeth Deliverance: ONE +5.4 dBFS peak took the whole song down 6.4 dB, ours matched to
        //   it); what is still over goes through the same soft knee as ours
        let top = max(pk, pr); if top > 0.891 { var g = max(0.708, 0.891 / top); vDSP_vsmul(l, 1, &g, &l, 1, vDSP_Length(n)); vDSP_vsmul(r, 1, &g, &r, 1, vDSP_Length(n))
          let k: Float = 0.891, room: Float = 1 - k
          for j in 0..<n { if abs(l[j]) > k { l[j] = (l[j] > 0 ? 1 : -1) * (k + room * tanhf((abs(l[j]) - k) / room)) }
                           if abs(r[j]) > k { r[j] = (r[j] > 0 ? 1 : -1) * (k + room * tanhf((abs(r[j]) - k) / room)) } } }
      } else {
        guard let (sl, sr) = Self.read48k(src) else { DispatchQueue.main.async { self.status = "Could not read that file" }; return }
        l = sl; r = sr; f = Self.upmix(l, r)
      }
      let n = l.count
      DispatchQueue.main.async {
        let zeros = [[Float]](repeating: [Float](repeating: 0, count: n), count: NS)
        self.swapLocked { self.raw = f; self.feed = f; self.subParts = zeros; self.eqFeed = []; self.st = [l, r]; self.N = n; self.readPos = resume < n ? resume : 0; self.resetMatch(); self.needPreMatch = true }
        self.swapLocked { self.last = [[Tap?]](repeating: [Tap?](repeating: nil, count: NI), count: NS); self.tapsVersion = -1 }
        self.status = String(format: real714 ? "Playing REAL 7.1.4 — its own four heights, nothing upmixed — %.0f s, looping" : b71 != nil && NS >= 11 ? "Playing 7.1 (its own sides and rears; the heights from our upmix of its fronts) — %.0f s, looping" : multi ? "Playing surround (its own channels; the heights from our upmix of its fronts) — %.0f s, looping" : "Playing — %.0f s, looping", Double(n) / self.sr)
          + (Double(n) / self.sr >= Self.maxSeconds - 1 ? " (the first 15 minutes)" : "")
        self.ownHeights = real714; self.fileHasCentre = hasC; self.fileIsSurround = multi; self.loads += 1   // ★ the view sets the centre speaker from it (then manage again)
        self.manage(on: self.managed, fc: self.xoverHz)
      }
    }
  }
  /** our upmix over the whole tune → the 7 speakers' feeds (the steering's static settings as they are now) */
  static func upmix(_ l: [Float], _ r: [Float]) -> [[Float]] {
    let n = l.count, LAT = 2048
    let up = VibeUpmix51(height: false, top2: true, flat: true)
    let li = l + [Float](repeating: 0, count: LAT), ri = r + [Float](repeating: 0, count: LAT)
    var out = [Float](repeating: 0, count: li.count * 8)
    var i = 0
    while i < li.count { let k = min(480, li.count - i)
      li.withUnsafeBufferPointer { lp in ri.withUnsafeBufferPointer { rp in out.withUnsafeMutableBufferPointer { o in
        up.process(l: lp.baseAddress! + i, r: rp.baseAddress! + i, frames: k, dst: o.baseAddress! + i * 8) } } }
      i += k }
    var f = [[Float]](repeating: [Float](repeating: 0, count: n), count: 7)
    for s in 0..<7 { let c = UPCH[s]; for j in 0..<n { f[s][j] = out[(j + LAT) * 8 + c] } }
    return f
  }
  /** a file with 4 or more channels (quad, 5.0, 5.1, 7.1) → 48 kHz in L R C LFE Ls Rs order (AVAudioConverter maps by the file's channel layout,
   *  so AAC's C L R order or a 7.1 file come out right); nil for mono / stereo files */
  static func read51(_ url: URL) -> [[Float]]? {
    guard let file = try? AVAudioFile(forReading: url), file.processingFormat.channelCount >= 4 else { return nil }   // ★ quad (4.0 / 4.1) and 5.0 too: missing speakers silent
    let inF = file.processingFormat
    guard let inBuf = AVAudioPCMBuffer(pcmFormat: inF, frameCapacity: capFrames(file)), (try? file.read(into: inBuf)) != nil else { return nil }
    guard let lay = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_MPEG_5_1_A) else { return nil }
    let outF = AVAudioFormat(standardFormatWithSampleRate: 48000, channelLayout: lay)
    guard let conv = AVAudioConverter(from: inF, to: outF) else { return nil }
    let cap = AVAudioFrameCount(Double(inBuf.frameLength) * 48000 / inF.sampleRate + 4096)
    guard let outBuf = AVAudioPCMBuffer(pcmFormat: outF, frameCapacity: cap) else { return nil }
    var done = false
    _ = conv.convert(to: outBuf, error: nil) { _, stt in if done { stt.pointee = .endOfStream; return nil }; done = true; stt.pointee = .haveData; return inBuf }
    let n = Int(outBuf.frameLength)
    guard n > 0 else { return nil }
    return (0..<6).map { Array(UnsafeBufferPointer(start: outBuf.floatChannelData![$0], count: n)) }
  }
  /** ★★★ 12-27 A REAL 7.1.4 FILE (Stuart: "lets see what real atmos sounds like in our virtual room"): 12 channels, L R C LFE Lb Rb Ls Rs
   *  Ltf Rtf Ltr Rtr (the WAVE 7.1.4 order; an Atmos track decoded by OpenJOC) → 48 kHz, as they are. nil: any other file. */
  static func read714(_ url: URL) -> [[Float]]? {
    guard let file = try? AVAudioFile(forReading: url), file.processingFormat.channelCount == 12, file.processingFormat.sampleRate == 48000,
          let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capFrames(file)), (try? file.read(into: b)) != nil,
          let d = b.floatChannelData, b.frameLength > 0 else { return nil }
    return (0..<12).map { Array(UnsafeBufferPointer(start: d[$0], count: Int(b.frameLength))) }
  }
  /** 7.1 → L R C LFE Ls Rs, the sides and rears added (the stereo fold and the level reference) */
  static func fold71(_ b: [[Float]]) -> [[Float]] { [b[0], b[1], b[2], b[3], zip(b[4], b[6]).map { $0 + $1 }, zip(b[5], b[7]).map { $0 + $1 }] }
  /** ★★ 12-27 A REAL 7.1 FILE (Stuart: "you can do"): read51's converter THREW THE REARS AWAY (measured: silence; Stuart,
   *  Nature's Fury: "a huge hole directly behind"). 8 channels in the WAVE 7.1 order (L R C LFE Lb Rb Ls Rs — ffmpeg's WAVs too) → 48 kHz,
   *  as they are; a layout without rears gets them added to the sides (fold71). Any other 8-channel layout (7.1 wide): nil → read51. */
  static func read71(_ url: URL) -> [[Float]]? {
    guard let file = try? AVAudioFile(forReading: url), file.processingFormat.channelCount == 8,
          file.processingFormat.channelLayout?.layoutTag == kAudioChannelLayoutTag_WAVE_7_1,
          let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capFrames(file)), (try? file.read(into: b)) != nil,
          b.frameLength > 0 else { return nil }
    var o = b
    if file.processingFormat.sampleRate != 48000 {
      let sr0 = file.processingFormat.sampleRate, inF = file.processingFormat, outF = AVAudioFormat(standardFormatWithSampleRate: 48000, channelLayout: inF.channelLayout!)
      guard let conv = AVAudioConverter(from: inF, to: outF), let q = AVAudioPCMBuffer(pcmFormat: outF, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 48000 / sr0 + 4096)) else { return nil }
      var done = false
      _ = conv.convert(to: q, error: nil) { _, stt in if done { stt.pointee = .endOfStream; return nil }; done = true; stt.pointee = .haveData; return b }
      guard q.frameLength > 0 else { return nil }; o = q }
    guard let c = o.floatChannelData else { return nil }
    return (0..<8).map { Array(UnsafeBufferPointer(start: c[$0], count: Int(o.frameLength))) }
  }
  /* ★ 12-25 THE FIRST 15 MINUTES of a long file (a whole album or a concert in one file): every feed is held in memory,
   *  seven of them several times over, so an hour would be tens of GB. */
  static let maxSeconds = 15.0 * 60
  static func capFrames(_ f: AVAudioFile) -> AVAudioFrameCount {
    AVAudioFrameCount(min(Double(f.length), maxSeconds * f.processingFormat.sampleRate)) }
  /** ★ 12-25 VIDEO FILES (Stuart's 5.1 mixes are mostly mp4 / m4v / mkv with AC-3, "the only way I could get them to play on
   *  an Apple TV"): ffmpeg (Homebrew's) takes the audio track with the MOST channels — a concert's stereo track can come
   *  first — the first 15 minutes, to a 48 kHz float WAV with its channel mask, which AVAudioFile then reads and maps by
   *  layout. Plain audio files, or no ffmpeg: nil, and the file is read as it is (mp4 / m4v still work, first track). */
  static func viaFFmpeg(_ url: URL) -> URL? {
    let video: Set<String> = ["mp4", "m4v", "mkv", "mov", "avi", "webm", "ts", "m2ts", "mts", "vob", "mka"]
    guard video.contains(url.pathExtension.lowercased()) else { return nil }
    let fm = FileManager.default
    guard let ff = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first(where: { fm.isExecutableFile(atPath: $0) }) else { return nil }
    let probe = ff.replacingOccurrences(of: "ffmpeg", with: "ffprobe")
    var pick = 0
    if fm.isExecutableFile(atPath: probe) {
      let p = Process(); p.executableURL = URL(fileURLWithPath: probe)
      p.arguments = ["-v", "error", "-select_streams", "a", "-show_entries", "stream=channels", "-of", "csv=p=0", url.path]
      let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
      if (try? p.run()) != nil {
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        let ch = (String(data: d, encoding: .utf8) ?? "").split(whereSeparator: \.isNewline).map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
        if let m = ch.max(), let i = ch.firstIndex(of: m) { pick = i }
      }
    }
    let out = fm.temporaryDirectory.appendingPathComponent("steer-\(UUID().uuidString).wav")
    let p = Process(); p.executableURL = URL(fileURLWithPath: ff)
    p.arguments = ["-v", "error", "-nostdin", "-y", "-i", url.path, "-map", "0:a:\(pick)", "-t", String(Int(maxSeconds)),
                   "-vn", "-ar", "48000", "-c:a", "pcm_f32le", out.path]
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    p.waitUntilExit()
    guard p.terminationStatus == 0, fm.fileExists(atPath: out.path) else { try? fm.removeItem(at: out); return nil }
    return out
  }
  static func read48k(_ url: URL) -> ([Float], [Float])? {
    guard let file = try? AVAudioFile(forReading: url) else { return nil }
    let inF = file.processingFormat
    guard let inBuf = AVAudioPCMBuffer(pcmFormat: inF, frameCapacity: capFrames(file)), (try? file.read(into: inBuf)) != nil else { return nil }
    let outF = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    guard let conv = AVAudioConverter(from: inF, to: outF) else { return nil }
    let cap = AVAudioFrameCount(Double(inBuf.frameLength) * 48000 / inF.sampleRate + 4096)
    let outBuf = AVAudioPCMBuffer(pcmFormat: outF, frameCapacity: cap)!
    var done = false
    _ = conv.convert(to: outBuf, error: nil) { _, stt in if done { stt.pointee = .endOfStream; return nil }; done = true; stt.pointee = .haveData; return inBuf }
    let n = Int(outBuf.frameLength)
    return (Array(UnsafeBufferPointer(start: outBuf.floatChannelData![0], count: n)), Array(UnsafeBufferPointer(start: outBuf.floatChannelData![1], count: n)))
  }
  /** jump to a point in the tune: every path restarts from there in step */
  func seek(_ frac: Double) {
    guard N > 0 else { return }
    paused = true; for q in players + [subPlayer, stereoPlayer] { q.stop() }
    let at = min(N - 1, max(0, Int(frac * Double(N))))
    swapLocked { last = [[Tap?]](repeating: [Tap?](repeating: nil, count: NI), count: NS) }
    schedule(from: at); readPos = at; paused = false
  }
  func schedule(from: Int = 0) {
    if Live.shared.on { return }
    let mono = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!, stereo = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!
    func mb(_ x: [Float], _ o: Int = 0) -> AVAudioPCMBuffer { let n = N - o; let b = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(n))!; b.frameLength = AVAudioFrameCount(n)
      x.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress! + o, count: n) }; return b }
    func sched(_ q: AVAudioPlayerNode, _ x: [Float]) { if from > 0 { q.scheduleBuffer(mb(x, from), at: nil) }; q.scheduleBuffer(mb(x), at: nil, options: .loops) }
    for s in 0..<NS { sched(players[s], feed[s]) }
    var sb = [Float](repeating: 0, count: N)
    for s in 0..<NS where subParts[s].count == N { let q = p.pos[s]; let g = p.gain[s] / (p.calibrated ? p.meanD() : max(0.3, sqrt(q.x * q.x + q.y * q.y + q.z * q.z))); for j in 0..<N { sb[j] += subParts[s][j] * g } }
    sub = sb
    sched(subPlayer, sub)
    let sbuf = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: AVAudioFrameCount(N))!; sbuf.frameLength = AVAudioFrameCount(N)
    for c in 0..<2 { st[c].withUnsafeBufferPointer { sbuf.floatChannelData![c].update(from: $0.baseAddress!, count: N) } }
    if from > 0 { let n = N - from; let sb2 = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: AVAudioFrameCount(n))!; sb2.frameLength = AVAudioFrameCount(n)
      for c in 0..<2 { st[c].withUnsafeBufferPointer { sb2.floatChannelData![c].update(from: $0.baseAddress! + from, count: n) } }
      stereoPlayer.scheduleBuffer(sb2, at: nil) }
    stereoPlayer.scheduleBuffer(sbuf, at: nil, options: .loops)
    let t = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.2))
    for q in players + [subPlayer, stereoPlayer] { q.play(at: t) }
    apply()
  }
  var applePresetIdx = 1
  func applePreset(_ i: Int) { applePresetIdx = i; env.reverbParameters.loadFactoryReverbPreset([.smallRoom, .mediumRoom, .largeRoom, .mediumHall, .plate][i]) }
  /** ★ 12-25 night (Stuart: "check black sabbath via steer … our room and then apples room and then compare to the stereo"): the
   *  APPLE path rendered offline — its own engine in manual rendering mode, the same feeds, positions, volumes, reverb and sub
   *  as apply() gives the live Apple button. `count` frames from `start`; `gain` on the environment and the sub. */
  func appleRender(start: Int, count: Int, gain: Float) throws -> ([Float], [Float]) {
    let mono = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!, stereo = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!
    let e2 = AVAudioEngine(), env2 = AVAudioEnvironmentNode(), subP = AVAudioPlayerNode()
    try e2.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 4096)
    e2.attach(env2)
    env2.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
    env2.distanceAttenuationParameters.distanceAttenuationModel = .inverse
    env2.distanceAttenuationParameters.referenceDistance = 1; env2.distanceAttenuationParameters.rolloffFactor = 1
    env2.reverbParameters.enable = true
    env2.reverbParameters.loadFactoryReverbPreset([.smallRoom, .mediumRoom, .largeRoom, .mediumHall, .plate][applePresetIdx])
    env2.reverbParameters.level = env.reverbParameters.level
    var ps: [AVAudioPlayerNode] = []
    let (vol, envDB, subDBa) = appleLevels(gain: gain)
    for s in 0..<NS { let q = AVAudioPlayerNode(); e2.attach(q); e2.connect(q, to: env2, format: mono); q.renderingAlgorithm = .HRTFHQ; q.sourceMode = .pointSource
      let pp = p.pos[s]; q.position = AVAudio3DPoint(x: pp.x, y: pp.y, z: -pp.z)
      q.volume = vol[s]; q.reverbBlend = appleBlend
      ps.append(q) }
    let g2 = AVAudioUnitEQ(numberOfBands: 0), sg2 = AVAudioUnitEQ(numberOfBands: 0); e2.attach(g2); e2.attach(sg2)
    e2.connect(env2, to: g2, format: nil); e2.connect(g2, to: e2.mainMixerNode, format: nil)
    e2.attach(subP); e2.connect(subP, to: sg2, format: mono); e2.connect(sg2, to: e2.mainMixerNode, format: mono)
    env2.outputVolume = 1; subP.volume = 1; g2.globalGain = envDB; sg2.globalGain = subDBa
    let N = self.N, n = max(0, min(count, N - start))
    func mb(_ x: [Float]) -> AVAudioPCMBuffer { let b = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(max(n, 1)))!; b.frameLength = AVAudioFrameCount(n)
      if x.count == N { x.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress! + start, count: n) } } else { memset(b.floatChannelData![0], 0, n * 4) }; return b }
    var sb = [Float](repeating: 0, count: N)
    for s in 0..<NS where subParts[s].count == N { let q = p.pos[s]; let g = p.gain[s] / (p.calibrated ? p.meanD() : max(0.3, sqrt(q.x * q.x + q.y * q.y + q.z * q.z))); for j in start..<(start + n) { sb[j] += subParts[s][j] * g } }
    try e2.start()
    for s in 0..<NS { ps[s].scheduleBuffer(mb(feed[s]), at: nil) }
    subP.scheduleBuffer(mb(sb), at: nil)
    for q in ps + [subP] { q.play() }
    var L = [Float](repeating: 0, count: n), R = L
    let blk = AVAudioPCMBuffer(pcmFormat: e2.manualRenderingFormat, frameCapacity: 4096)!
    var w = 0
    while w < n { let st = try e2.renderOffline(AVAudioFrameCount(min(4096, n - w)), to: blk); guard st == .success else { break }
      let k = Int(blk.frameLength)
      L.withUnsafeMutableBufferPointer { ($0.baseAddress! + w).update(from: blk.floatChannelData![0], count: k) }
      R.withUnsafeMutableBufferPointer { ($0.baseAddress! + w).update(from: blk.floatChannelData![1], count: k) }
      w += k }
    e2.stop()
    return (L, R)
  }
  /* ★★ 12-25 night THE LOUDNESS MATCH FOR APPLE'S ROOM TOO (Stuart: "Apple seems better for stereo upmixes" — "but would need the
   *  volume normaliser"; it played +2.9 dB over the stereo on Black Sabbath, quieter on Serenity Painted Death 5.0): the same 7 × 6 s
   *  across the song as ours, Apple's path against the stereo, K-weighted, capped so its loudest measured peak sits at full scale. */
  var appleMatch: Float = 1
  @Published var appleMatchDB: Float = 0
  func measureAppleMatch() {
    guard matchOn, N > 0, st.count == 2, st[0].count == N else { appleMatch = 1; return }
    let short = N < Int(sr * 45), count = short ? 1 : 7
    let win = short ? min(N, Int(sr * 20)) : Int(sr * 6), warm = short ? 0 : Int(sr * 1.5)
    var eA = 0.0, eS = 0.0, pk: Float = 0
    for w in 0..<count {
      let start = count == 1 ? 0 : Int(Double(N - win) * (0.06 + 0.88 * Double(w) / Double(count - 1)))
      guard let (L, R) = try? appleRender(start: start, count: win, gain: 1) else { continue }
      var z = [[Double]](repeating: [0, 0], count: 8)
      func kwt(_ sig: Int, _ x: Float) -> Double { var v = Double(x)
        for stg in 0..<2 { let q = sig * 2 + stg, b = Self.kwB[stg], a = Self.kwA[stg]
          let o = b[0] * v + z[q][0]; z[q][0] = b[1] * v - a[0] * o + z[q][1]; z[q][1] = b[2] * v - a[1] * o; v = o }
        return v * v }
      for i in 0..<L.count { let j = start + i
        let a = kwt(0, L[i]) + kwt(1, R[i]), b = kwt(2, st[0][j]) + kwt(3, st[1][j])
        if i >= warm { eA += a; eS += b; pk = max(pk, abs(L[i]), abs(R[i])) } }
      if ProcessInfo.processInfo.environment["STEER_DEBUG"] != nil { var mi = 0; var mv: Float = 0; for i in 0..<L.count where max(abs(L[i]), abs(R[i])) > mv { mv = max(abs(L[i]), abs(R[i])); mi = i }; print("win", w, "start", start, "n", L.count, "peak", mv, "at", mi) } }
    var g: Float = eA > 1e-12 && eS > 1e-12 ? Float(min(8, max(0.125, (eS / eA).squareRoot()))) : 1
    if pk > 0 { g = min(g, 1 / pk) }
    appleMatch = g
    if ProcessInfo.processInfo.environment["STEER_DEBUG"] != nil { print(String(format: "apple eA %.3g eS %.3g pk %.3f loud %+.1f cap %+.1f", eA, eS, pk, 10 * log10(eS / max(eA, 1e-30)), -20 * log10(max(pk, 1e-9)))) }
    let db = 20 * log10(g); DispatchQueue.main.async { self.appleMatchDB = db; self.apply() }
  }
  func renderApple(to url: URL, done: @escaping (String) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      var msg = "Saved " + url.lastPathComponent
      do {
        self.measureAppleMatch()
        print(String(format: "apple match %+.1f dB", 20 * log10(self.appleMatch))); fflush(stdout)
        let (L, R) = try self.appleRender(start: 0, count: self.N, gain: self.matchOn ? self.appleMatch : 1)
        let stereo = AVAudioFormat(standardFormatWithSampleRate: self.sr, channels: 2)!
        let all = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: AVAudioFrameCount(max(L.count, 1)))!; all.frameLength = AVAudioFrameCount(L.count)
        L.withUnsafeBufferPointer { all.floatChannelData![0].update(from: $0.baseAddress!, count: L.count) }
        R.withUnsafeBufferPointer { all.floatChannelData![1].update(from: $0.baseAddress!, count: R.count) }
        let f = try AVAudioFile(forWriting: url, settings: stereo.settings); try f.write(from: all)
      } catch { msg = "Apple render failed: \(error)" }
      DispatchQueue.main.async { done(msg) }
    }
  }
  /** Apple / original paths: positions + volumes (ours reads Params on the audio thread). */
  func apply() {
    let m = p.mode
    let (vol, envDB, subDBa) = appleLevels(gain: matchOn ? appleMatch : 1)
    for s in 0..<NS { let q = p.pos[s]; players[s].position = AVAudio3DPoint(x: q.x, y: q.y, z: -q.z); players[s].volume = vol[s]; players[s].reverbBlend = appleBlend }
    env.outputVolume = m == .apple ? 1 : 0; appleGainNode.globalGain = envDB
    subPlayer.volume = m == .apple ? 1 : 0; subGainNode.globalGain = subDBa
    stereoPlayer.volume = m == .stereo ? 1 : 0
  }

  // ── OURS: every speaker = direct + 6 first-order reflections (image sources), each through the nearest SADIE HRIR
  var irBuf: [[Float]] = [[], []], irGen = 0, hrirLo: [Float] = []
  /** the HRIR bank low-passed at 3 kHz, zero phase (a centred Blackman-windowed sinc), so lo + (ir − lo) = ir exactly */
  func makeLo() {
    let H = 24, fc = 3000.0 / 48000; var k = [Float](repeating: 0, count: 2 * H + 1)
    for j in -H...H { let x = Double(j); let sinc = j == 0 ? 2 * fc : sin(2 * .pi * fc * x) / (.pi * x)
      let w = 0.42 + 0.5 * cos(.pi * x / Double(H + 1)) + 0.08 * cos(2 * .pi * x / Double(H + 1)); k[j + H] = Float(sinc * w) }
    let sum = k.reduce(0, +); k = k.map { $0 / sum }
    let T = self.T, src = hrir.ir; var lo = [Float](repeating: 0, count: src.count)
    for b in 0..<(src.count / T) { let o = b * T
      for t in 0..<T { var v: Float = 0; for j in -H...H { let q = t + j; if q >= 0 && q < T { v += k[j + H] * src[o + q] } }; lo[o + t] = v } }
    hrirLo = lo
  }
  func makeTaps() {
    if hrirLo.isEmpty { makeLo() }
    let newGen = irGen ^ 1; irGen = newGen
    if irBuf[newGen].count != NS * NI * 2 * T { irBuf[newGen] = [Float](repeating: 0, count: NS * NI * 2 * T) }
    let P = p; let W = P.W, D = P.D, fl = -P.earY, ce = P.H - P.earY
    /* ★★★ 12-27 REAL ARRIVAL TIMES (Stuart: "is the subwoofer time aligned?" → "oh then that needs fixing"): the direct sound carried
     *  only the speaker's own delay, never its distance, so every speaker already landed together and YPAO's delays (right for a
     *  real room) made the sides, rears and tops ~3 ms LATE. Now: distance + delay, less the earliest of them (no added latency). */
    let arr: [Float] = (0..<NS).map { k in let q = P.pos[k]; return Float(P.delay[k]) + sqrt(q.x * q.x + q.y * q.y + q.z * q.z) / 343 * Float(sr) }
    let first = arr.min() ?? 0
    frontLag = Int(((arr[0] + arr[1]) / 2 - first).rounded())   // the sub plays with the fronts
    taps = (0..<NS).map { s in
      let q = P.pos[s]
      let xr = W - P.seatLeft, xl = -P.seatLeft, zf = D - P.seatBack, zb = -P.seatBack
      let img = [q, P3(x: 2 * xr - q.x, y: q.y, z: q.z), P3(x: 2 * xl - q.x, y: q.y, z: q.z), P3(x: q.x, y: q.y, z: 2 * zf - q.z), P3(x: q.x, y: q.y, z: 2 * zb - q.z),
                 P3(x: q.x, y: 2 * fl - q.y, z: q.z), P3(x: q.x, y: 2 * ce - q.y, z: q.z)]
      let d0 = sqrt(q.x * q.x + q.y * q.y + q.z * q.z)
      // where the speaker points: at you, or across the room towards you and tilted down
      var A: P3
      if P.aimAuto[s] { A = P3(x: -q.x / max(d0, 1e-6), y: -q.y / max(d0, 1e-6), z: -q.z / max(d0, 1e-6)) }
      else if P.aimAcross[s] {   // ★★ 12-24 (Stuart: "my tops point 45deg down from the ceiling at the sides") — across the room, tilted
        let t = P.aimDown[s] * .pi / 180, sx: Float = q.x < 0 ? 1 : -1
        A = P3(x: sx * cos(t), y: -sin(t), z: 0) }
      else { let hh = max(1e-6, sqrt(q.x * q.x + q.z * q.z)), t = P.aimDown[s] * .pi / 180
             A = P3(x: -q.x / hh * cos(t), y: -sin(t), z: -q.z / hh * cos(t)) }
      return img.enumerated().map { k, m in
        let d = sqrt(m.x * m.x + m.y * m.y + m.z * m.z)
        // the direction the sound LEAVES the speaker on this path: (listener − image) with the wall's axis flipped
        var v = P3(x: -m.x, y: -m.y, z: -m.z)
        if k == 1 || k == 2 { v.x = -v.x } else if k == 3 || k == 4 { v.z = -v.z } else if k == 5 || k == 6 { v.y = -v.y }
        let c = (A.x * v.x + A.y * v.y + A.z * v.z) / max(d, 1e-6)
        let dir: Float = P.pattern == 1 ? 1 : (P.pattern == 0 ? 0.6 + 0.4 * c : max(0.03, powf(0.5 + 0.5 * c, 2)))
        /* ★★ 12-25 TREBLE BEAMING (Stuart: "mapping the speaker response to being actually above and pointing down"): above
         *  ~3 kHz a driver narrows — dirHi for the path's angle off the speaker's axis; the path's IR = lo + (dirHi/dir)·hi
         *  (the HRIR split at 3 kHz, zero phase, lo + hi = the HRIR). On axis (c = 1) nothing changes. */
        let dirHi: Float = P.pattern == 1 ? 1 : (P.pattern == 0 ? max(0.02, powf(0.5 + 0.5 * c, 2)) : max(0.005, powf(0.5 + 0.5 * c, 4)))
        let beamRel = P.beam ? min(1, dirHi / max(dir, 1e-6)) : 1
        let g = (k == 0 ? 1 : (P.roomOn ? P.refl * powf(10, P.surf(k) / 20) : 0)) / max(0.3, d) * P.gain[s] * P.gOurs * dir * (P.calibrated ? max(0.3, d0) / P.meanD() : 1)
        let dl = Int((arr[s] - first).rounded()) + (k == 0 ? 0 : max(0, Int(((d - d0) / 343 * Float(sr)).rounded())))
        let hi = hrir.nearest(m)
        if beamRel < 0.999 {
          let slot = s * NI + k, T = self.T
          irBuf[newGen].withUnsafeMutableBufferPointer { ob in hrir.ir.withUnsafeBufferPointer { ib in hrirLo.withUnsafeBufferPointer { lb in
            for ear in 0..<2 { let o = (slot * 2 + ear) * T, i = (hi * 2 + ear) * T
              for t in 0..<T { ob[o + t] = lb[i + t] + beamRel * (ib[i + t] - lb[i + t]) } } } } }
          return Tap(delay: dl, gain: g, ir: hi, slot: slot, gen: newGen) }
        return Tap(delay: dl, gain: g, ir: hi)
      }
    }
    tapsVersion = P.version
  }
  /** each reflection's arrival after the direct sound, ms (geometry only — for the panel) */
  func reflectionList(_ s: Int) -> [Float] {
    let P = p; let q = P.pos[s]; let W = P.W, D = P.D, fl = -P.earY, ce = P.H - P.earY
    let xr = W - P.seatLeft, xl = -P.seatLeft, zf = D - P.seatBack, zb = -P.seatBack
    let img = [P3(x: 2 * xr - q.x, y: q.y, z: q.z), P3(x: 2 * xl - q.x, y: q.y, z: q.z), P3(x: q.x, y: q.y, z: 2 * zf - q.z), P3(x: q.x, y: q.y, z: 2 * zb - q.z),
               P3(x: q.x, y: 2 * fl - q.y, z: q.z), P3(x: q.x, y: 2 * ce - q.y, z: q.z)]
    let d0 = sqrt(q.x * q.x + q.y * q.y + q.z * q.z)
    return img.map { m in (sqrt(m.x * m.x + m.y * m.y + m.z * m.z) - d0) / 343 * 1000 }
  }
  // ── the ROOM TAIL: an 8-line feedback delay network fed by every speaker's POWER (not its distance), so its level is the same
  //    wherever the speakers are — the direct-to-reverberant ratio is the distance cue. Sabine: critical distance rc = 0.057·√(V/RT60).
  var fdn = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8), fdnLen = [Int](repeating: 1000, count: 8), fdnG = [Float](repeating: 0.5, count: 8)
  var fdnPos = 0, fdnLP = [Float](repeating: 0, count: 8), tailScale: Float = 0, tailKey = ""
  var pre = [Float](repeating: 0, count: 4096), prePos = 0, preLen = 720, hp1: (Float, Float) = (0, 0), hp2: (Float, Float) = (0, 0)
  let sL: [Float] = [1, -1, 1, -1, 1, -1, 1, -1], sR: [Float] = [1, 1, -1, -1, 1, 1, -1, -1]
  var diffuseE: Float = -1
  func setupTail() {
    let P = p; let V = max(4, P.W * P.D * P.H), k = powf(V / 54, 1.0 / 3); let RT = P.autoRT ? P.sabine() : P.rt60
    let base: [Float] = [1031, 1327, 1523, 1787, 1999, 2269, 2531, 2801]
    for j in 0..<8 { fdnLen[j] = min(8191, max(200, Int(base[j] * k))); fdnG[j] = powf(10, -3 * Float(fdnLen[j]) / Float(sr) / max(0.05, RT)) }
    preLen = min(4000, max(48, Int(Float(sr) * (2 * powf(V, 1.0 / 3) / 343))))   // ≈ after the first reflections
    if diffuseE < 0 { var e: Float = 0; for i in 0..<hrir.n { for t in 0..<T { let v = hrir.ir[(i * 2) * T + t]; e += v * v } }; diffuseE = e / Float(hrir.n) }
    // measure the network's energy for a unit impulse, then scale so its output = the room's reverberant energy (1/rc)² × the head
    var buf = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8), pos = 0, lp = [Float](repeating: 0, count: 8), E: Float = 0
    for n in 0..<Int(sr * Double(min(2, RT * 2))) {
      var o = [Float](repeating: 0, count: 8); var sum: Float = 0
      for j in 0..<8 { o[j] = buf[j][(pos - fdnLen[j] + 8192) % 8192]; sum += o[j] }
      for j in 0..<8 { let fb = (o[j] - 0.25 * sum) * fdnG[j]; lp[j] += 0.55 * (fb - lp[j]); buf[j][pos] = lp[j] + (n == 0 ? 1 : 0) }
      let yl = (0..<8).reduce(Float(0)) { $0 + o[$1] * sL[$1] }; E += yl * yl
      pos = (pos + 1) % 8192 }
    let rc = 0.057 * sqrtf(V / max(0.05, RT))
    tailScale = sqrtf(diffuseE / max(E, 1e-9)) / rc
    tailKey = P.tailKeyNow()
  }
  func tail(_ F: Int, _ oL: UnsafeMutablePointer<Float>, _ oR: UnsafeMutablePointer<Float>) {
    let P = p; if !(P.tailOn && P.roomOn) { return }
    if tailKey != P.tailKeyNow() { setupTail() }
    let g = tailScale * powf(10, P.tailDB / 20) * P.gOurs
    let a: Float = 0.9806   // one-pole high-pass ~150 Hz, twice: no tail in the bass
    for i in 0..<F {
      var x: Float = 0; for s in 0..<NS { x += feed[s][(readPos + i) % N] * P.gain[s] }
      let y1 = a * (hp1.1 + x - hp1.0); hp1 = (x, y1); let y2 = a * (hp2.1 + y1 - hp2.0); hp2 = (y1, y2)
      pre[prePos] = y2; let xin = pre[(prePos - preLen + 4096) % 4096]; prePos = (prePos + 1) % 4096
      var o = [Float](repeating: 0, count: 8); var sum: Float = 0
      for j in 0..<8 { o[j] = fdn[j][(fdnPos - fdnLen[j] + 8192) % 8192]; sum += o[j] }
      var l: Float = 0, r: Float = 0
      for j in 0..<8 { let fb = (o[j] - 0.25 * sum) * fdnG[j]; fdnLP[j] += 0.55 * (fb - fdnLP[j]); fdn[j][fdnPos] = fdnLP[j] + xin; l += o[j] * sL[j]; r += o[j] * sR[j] }
      fdnPos = (fdnPos + 1) % 8192
      oL[i] += l * g; oR[i] += r * g
    }
  }
  /** ★ the app's VibeRoom: every speaker's 7 taps summed into one 2048-tap FIR per ear + the constants of the sub, tail and tone */
  func bake(to path: String) {
    makeTaps(); setupTail()
    let NF = 2048; var fir = [Float](repeating: 0, count: NS * 2 * NF); var maxd = 0
    for s in 0..<NS { for t in taps[s] where t.gain != 0 { maxd = max(maxd, t.delay)
      for e in 0..<2 { for k in 0..<T where t.delay + k < NF { fir[(s * 2 + e) * NF + t.delay + k] += t.gain * hrir.ir[(t.ir * 2 + e) * T + k] } } } }
    let P = p
    let w: [Float] = (0..<NS).map { k in let q = P.pos[k]; return P.subGain * P.gOurs * P.gain[k] * hrirDC / (P.calibrated ? P.meanD() : max(0.3, sqrt(q.x * q.x + q.y * q.y + q.z * q.z))) }
    let tg = (P.tailOn && P.roomOn) ? tailScale * powf(10, P.tailDB / 20) * P.gOurs : 0
    let j: [String: Any] = ["xover": xoverHz, "managed": managed, "subW": w, "subDelay": subDelay + frontLag + (eqOn ? Self.EQN / 2 : 0), "tailGain": tg,
      "tailIn": P.gain, "fdnLen": fdnLen, "fdnG": fdnG, "preLen": preLen, "tone": toneOn, "toneFIR": toneFIRNow, "maxTapDelay": maxd, "eq": eqOn,
      "fir": Data(fir.withUnsafeBufferPointer { Data(buffer: $0) }).base64EncodedString()]
    let d = try! JSONSerialization.data(withJSONObject: j, options: [.sortedKeys])
    try! d.write(to: URL(fileURLWithPath: path)); print("baked", path, "max tap delay", maxd); fflush(stdout)
  }
  /* ★★★ 12-25 night THE PORT BAKE (Stuart: "yes port them" — THE settings to the app and the web): every input speaker's whole
   *  path as one filter per ear — its feed processing (processFeeds: tone/YPAO EQ on all but the heights with the heights' same
   *  255-sample delay, decorrelated heights, the Dolby cue, front air, the centre folded into L/R AFTER their air) through the
   *  room taps of every speaker it reaches, each tap with ITS OWN IR (treble beaming: irBuf), not the plain HRIR. The 255 of the
   *  tone filter is inside; the sub and the tail go through the tone filter in the app (as before), so they stay in step. */
  var liveCentreOff: Bool? = ProcessInfo.processInfo.environment["STEER_LIVETEST"] != nil ? nil : !UserDefaults.standard.bool(forKey: "live.stereoCentre")   // ★ 12-27 his own centre setting, for STEREO in the live input (a surround source has its centre on)
  var liveBake: (fir: [Float], subW: [Float], subDelay: Int, ex: [Float])?   // ★ 12-27 the live input's (Live.swift): bake2(to: "")
  func bake2(to path: String, NF: Int) {
    makeTaps(); setupTail()
    precondition(!toneOn && !eqOn, "bake2: the output tone and Speaker EQ must be off (tone on all but the heights)")
    let NR = 8192, PL = 4096
    var room = [Float](repeating: 0, count: NS * 2 * NR); var maxd = 0
    for s in 0..<NS { for t in taps[s] where t.gain != 0 { maxd = max(maxd, t.delay)
      for e in 0..<2 { for k in 0..<T where t.delay + k < NR {
        let v: Float = t.slot >= 0 ? irBuf[t.gen][(t.slot * 2 + e) * T + k] : hrir.ir[(t.ir * 2 + e) * T + k]
        room[(s * 2 + e) * NR + t.delay + k] += t.gain * v } } } }
    let yF = Self.withMidFill(ypaoEQ && ypaoFIR.count == NS ? (toneExHeights ? ypaoFIRTone : ypaoFIR) : [], tExH: toneExHeights, mFill: midFill)
    var fir = [Float](repeating: 0, count: NS * 2 * NR)
    for s in 0..<NS {
      var imp = [[Float]](repeating: [Float](repeating: 0, count: PL), count: NS); imp[s][0] = 1
      // the heights' decorrelation is IIR (its tail outlasts 2048 taps): the app runs it live on the height feeds, not baked
      let r = Self.processFeeds(imp, tExH: toneExHeights, yF: yF, hDec: false, hCue: heightCue, fAir: frontAirDB, cOff: centreOff, cSmall: centreSmall, cHz: centreHz, dip: dipFillDB, dipWide: dipFillWide)
      for k in 0..<NS where r[k].contains(where: { $0 != 0 }) {
        let h = r[k]
        for e in 0..<2 {
          var a = [Float](repeating: 0, count: NR + PL - 1)
          for i in 0..<NR { a[PL - 1 + i] = room[(k * 2 + e) * NR + i] }
          var y = [Float](repeating: 0, count: NR)
          h.withUnsafeBufferPointer { hp in vDSP_conv(a, 1, hp.baseAddress! + PL - 1, -1, &y, 1, vDSP_Length(NR), vDSP_Length(PL)) }
          for i in 0..<NR { fir[(s * 2 + e) * NR + i] += y[i] } } } }
    var tailMax = 0.0
    for f in 0..<(NS * 2) { var all = 0.0, past = 0.0
      for i in 0..<NR { let v = Double(fir[f * NR + i]); all += v * v; if i >= NF { past += v * v } }
      let db = 10 * log10(past / max(all, 1e-30) + 1e-30); tailMax = max(tailMax, db)
      if !path.isEmpty { print(String(format: "  %@ ear %d: energy past %d taps %.1f dB", SPK[f / 2], f % 2, NF, db)) } }
    var out = [Float](repeating: 0, count: NS * 2 * NF)
    for f in 0..<(NS * 2) { for i in 0..<NF { out[f * NF + i] = fir[f * NR + i] } }
    let P = p
    let w: [Float] = (0..<NS).map { k in let q = P.pos[k]; return P.subGain * P.gOurs * P.gain[k] * hrirDC / (P.calibrated ? P.meanD() : max(0.3, sqrt(q.x * q.x + q.y * q.y + q.z * q.z))) }
    if path.isEmpty { liveBake = (out, w, subDelay + frontLag, (yF.count == NS ? yF[0] : Self.withMidFill([], tExH: true, mFill: midFill).first) ?? Self.toneFIR); return }
    let tg = (P.tailOn && P.roomOn) ? tailScale * powf(10, P.tailDB / 20) * P.gOurs : 0
    let j: [String: Any] = ["xover": xoverHz, "managed": managed, "subW": w, "subDelay": subDelay + frontLag, "tailGain": tg,
      "tailIn": P.gain, "fdnLen": fdnLen, "fdnG": fdnG, "preLen": preLen, "toneFIR": Self.toneFIR, "maxTapDelay": maxd, "NF": NF, "tailPastDB": tailMax, "centreOff": centreOff, "heightDecor": heightDecor,
      "exFIR": (yF.count == NS ? yF[0] : Self.withMidFill([], tExH: true, mFill: midFill).first) ?? Self.toneFIR,   // the sub + tail: the fronts' own filter (their YPAO reaches the sub in Steer)
      "fir": Data(out.withUnsafeBufferPointer { Data(buffer: $0) }).base64EncodedString(),
      // ★ 12-26 the layout, for the app's live part: each speaker's upmix feed (−1 = both tops, mono), its share of that feed's
      //   power, its share all-passes (expandFeeds' set; 0 = none) and, for a height, its decorrelation set (processFeeds' dl)
      "layout": LAY.name, "spk": LAY.spk.enumerated().map { (i, d) -> [String: Any] in
        ["name": d.name, "feed": d.feed, "share": d.share, "decor": d.decor, "isH": d.isH, "hIdx": d.isH ? (0..<i).filter { ISH[$0] }.count : -1] }]
    let d = try! JSONSerialization.data(withJSONObject: j, options: [.sortedKeys])
    try! d.write(to: URL(fileURLWithPath: path)); print("baked2", path, "max tap delay", maxd); fflush(stdout)
  }
  func outside() -> [String] {
    let P = p; return (0..<NS).compactMap { s in let q = P.pos[s]
      return (q.x < -P.seatLeft || q.x > P.W - P.seatLeft || q.z < -P.seatBack || q.z > P.D - P.seatBack || q.y < -P.earY || q.y > P.H - P.earY) ? SPK[s] : nil } }
  func renderOurs(_ F: Int, _ abl: UnsafeMutablePointer<AudioBufferList>) {
    let out = UnsafeMutableAudioBufferListPointer(abl)
    let oL = out[0].mData!.assumingMemoryBound(to: Float.self), oR = out[1].mData!.assumingMemoryBound(to: Float.self)
    for i in 0..<F { oL[i] = 0; oR[i] = 0 }
    guard os_unfair_lock_trylock(rlock) else { return }   // a swap in progress: this block silent
    defer { os_unfair_lock_unlock(rlock) }
    if paused || N == 0 || feed.count != NS || feed[0].count != N { return }
    defer { readPos = (readPos + F) % N }
    if p.mode != .ours { return }
    if tapsVersion != p.version || taps.isEmpty { makeTaps() }
    let L = T - 1
    if seg.count < F + L { seg = [Float](repeating: 0, count: F + L); c1 = [Float](repeating: 0, count: F); c2 = c1 }
    for s in 0..<NS {
      for k in 0..<NI {
        let new = taps[s][k], old = last[s][k] ?? new
        if new.gain == 0 && old.gain == 0 { last[s][k] = new; continue }
        for ear in 0..<2 {
          conv(s, new, ear, F, &c1)
          if old != new { conv(s, old, ear, F, &c2); for i in 0..<F { let w = Float(i) / Float(F); c1[i] = c1[i] * w + c2[i] * (1 - w) } }
          let o = ear == 0 ? oL : oR
          for i in 0..<F { o[i] += c1[i] }
        }
        last[s][k] = new
      }
    }
    if centreOff, let cdb = centreReflDB, p.roomOn, p.refl > 0, cFold.count == N, !eqOn {
      let corr = 0.70710678 * (powf(10, cdb / 20) / p.refl - 1)
      if abs(corr) > 1e-6 { for s in 0..<2 { for k in 1..<7 { var t = taps[s][k]; t.gain *= corr; if t.gain == 0 { continue }
        for ear in 0..<2 { conv(s, t, ear, F, &c1, src: cFold); let o = ear == 0 ? oL : oR; for i in 0..<F { o[i] += c1[i] } } } } } }
    tail(F, oL, oR)
    if managed && p.subGain > 0 && subParts.count == NS {
      let w: [Float] = (0..<NS).map { k in let q = p.pos[k]; return p.subGain * p.gOurs * p.gain[k] * hrirDC / (p.calibrated ? p.meanD() : max(0.3, sqrt(q.x * q.x + q.y * q.y + q.z * q.z))) }
      for i in 0..<F { let j = ((readPos + i - subDelay - frontLag - (eqOn ? Self.EQN / 2 : 0)) % N + N) % N; var v: Float = 0
        for k in 0..<NS { v += subParts[k][j] * w[k] }; oL[i] += v; oR[i] += v } }
    if toneOn { toneApply(F, oL, oR) }
    applyMatch(F, oL, oR)
  }
  /** the whole tune with the current OURS settings → a 48 kHz stereo WAV (same maths as the live path, its own play position) */
  func renderFile(to url: URL, done: @escaping (String) -> Void) {
    let keepPos = readPos, keepMode = p.mode, keepLast = last
    paused = true
    DispatchQueue.global(qos: .userInitiated).async {
      Thread.sleep(forTimeInterval: 0.1)
      self.swapLocked { self.p.mode = .ours; self.readPos = 0; self.makeTaps(); self.last = self.taps.map { $0.map { Optional($0) } } }
      let F = 512, fmt = AVAudioFormat(standardFormatWithSampleRate: self.sr, channels: 2)!
      let all = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(self.N + F))!
      let blk = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(F))!; blk.frameLength = AVAudioFrameCount(F)
      self.toneHist = [[Float]](repeating: [Float](repeating: 0, count: 510), count: 2)
      self.paused = false; self.offline = true
      if self.matchOn {   // ★ the loudness match measured on a first pass of 20 s, so the saved file is one level throughout
        self.measureMatchSpread(blk, F)
        print(String(format: "match %+.1f dB (peak %.2f)", 20 * log10(self.matchTarget), self.matchPeak)); fflush(stdout)
        self.swapLocked { self.readPos = 0; self.last = self.taps.map { $0.map { Optional($0) } }
          self.fdn = [[Float]](repeating: [Float](repeating: 0, count: 8192), count: 8); self.fdnLP = [Float](repeating: 0, count: 8) }
        self.toneHist = [[Float]](repeating: [Float](repeating: 0, count: 510), count: 2) }
      var w = 0
      while w < self.N { self.renderOurs(F, blk.mutableAudioBufferList)
        let k = min(F, self.N - w)
        for c in 0..<2 { (all.floatChannelData![c] + w).update(from: blk.floatChannelData![c], count: k) }
        w += k }
      self.offline = false
      all.frameLength = AVAudioFrameCount(self.N)
      var msg = "Saved " + url.lastPathComponent
      do { let f = try AVAudioFile(forWriting: url, settings: fmt.settings); try f.write(from: all) } catch { msg = "Save failed: \(error)" }
      self.swapLocked { self.p.mode = keepMode; self.readPos = keepPos; self.last = keepLast }; self.paused = false
      DispatchQueue.main.async { done(msg) }
    }
  }

  // ── ★★ 12-24 THE ROOM VIEW (Stuart: "the visual readout of the audio") — as the app's VibeSpatialRoomView: 20 bands 80 Hz–16 kHz,
  //    each a dot at the ENERGY-WEIGHTED PLACE of the speakers carrying it (on one speaker alone = on that speaker), the
  //    speakers lit by their level, the sub a traffic light. Read off the feeds at the play position on the main thread —
  //    nothing on the audio thread. Levels as they arrive at the seat (calibrated: equal; by distance: 1/d).
  static let VB = 20, VN = 2048
  struct VizBand { var at: P3; var db: Float }
  // the whole room (the filled dots), then rings: surrounds (every ear-level speaker behind the fronts), heights — from the layout
  //   (★ 12-26 Stuart: "the heights arent doing much in 7.1.4 mode" — these were 5.1.2's indices: the tops left out, the rears drawn as heights)
  static let vizLayers: [[Int]] = [Array(0..<NS), (3..<NS).filter { !ISH[$0] }, (0..<NS).filter { ISH[$0] }]
  struct Viz { var bands: [VizBand] = []; var spkDb = [Float](repeating: -120, count: NS); var subDb: Float = -120 }
  private var vizSetup: FFTSetup? = nil
  private var vizWin = [Float](), vizPrev: [VizBand] = [], vizSpk = [Float](repeating: -120, count: NS), vizSub: Float = -120
  private func vizPower(_ x: [Float]) -> [Float] {
    let n = Self.VN, h = n / 2
    var re = [Float](repeating: 0, count: h), im = re, pw = re
    re.withUnsafeMutableBufferPointer { rp in im.withUnsafeMutableBufferPointer { ip in
      var sc = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
      x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &sc, 1, vDSP_Length(h)) }
      vDSP_fft_zrip(vizSetup!, &sc, 1, 11, FFTDirection(kFFTDirection_Forward))
      vDSP_zvmags(&sc, 1, &pw, 1, vDSP_Length(h)) } }
    pw[0] = 0; return pw
  }
  func viz() -> Viz {
    var out = Viz()
    let live = Live.shared.on && NS == 11   // ★ 12-27 the live input's channels, as they arrive (Stuart: "I'd like to be able to see the audio")
    guard live || (N > Self.VN && feed.count == NS && !paused && p.mode != .stereo) else { vizPrev = []; return out }
    let n = Self.VN, h = n / 2
    if vizSetup == nil { vizSetup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2)); vizWin = [Float](repeating: 0, count: n); vDSP_hann_window(&vizWin, vDSP_Length(n), Int32(vDSP_HANN_NORM)) }
    let start = live ? 0 : ((readPos - n) % N + N) % N
    var lowE: Float = 0
    var edges = [Int](); for b in 0...Self.VB { edges.append(min(h - 1, max(1, Int(80 * powf(200, Float(b) / Float(Self.VB)) * Float(n) / Float(sr))))) }
    var E = [[Float]](repeating: [Float](repeating: 0, count: Self.VB), count: NS), spkE = [Float](repeating: 0, count: NS)
    var x = [Float](repeating: 0, count: n)
    for s in 0..<NS {
      let f = live ? [] : feed[s]; guard live || f.count == N else { continue }
      let q = p.pos[s], d = max(0.3, sqrt(q.x * q.x + q.y * q.y + q.z * q.z))
      let g = p.gain[s] * (p.calibrated ? 1 : p.meanD() / d), g2 = g * g
      if live { x = Live.shared.recent(s < 3 ? s : s + 1, n); for i in 0..<n { x[i] *= vizWin[i] } } else { for i in 0..<n { x[i] = f[(start + i) % N] * vizWin[i] } }
      let pw = vizPower(x)
      for b in 0..<Self.VB { var sm: Float = 0; for k in edges[b]..<max(edges[b] + 1, edges[b + 1]) { sm += pw[k] }; E[s][b] = sm * g2 }
      var all: Float = 0; for k in (live ? 4 : 1)..<h { all += pw[k] }; spkE[s] = all * g2; if live { lowE += (pw[1] + pw[2] + pw[3]) * g2 }
    }
    var subE: Float = 0
    if live { x = Live.shared.recent(3, n); for i in 0..<n { x[i] *= vizWin[i] }; let pw = vizPower(x); subE = (lowE + 5 * (pw[1] + pw[2] + pw[3] + pw[4] + pw[5])) * p.subGain * p.subGain }
    else if managed && p.subGain > 0 && subParts.count == NS {
      for i in 0..<n { let j = (start + i) % N; var v: Float = 0
        for k in 0..<NS where subParts[k].count == N { v += subParts[k][j] * p.gain[k] }
        x[i] = v * p.subGain * vizWin[i] }
      let pw = vizPower(x); for k in 1..<h { subE += pw[k] } }
    let db = { (e: Float) -> Float in 10 * log10f(max(e, 1e-12)) }
    /* ★ 12-25 A DOT PER BAND PER LAYER (Stuart, NIN Closer: "I thought that I'd see balls coming from the rears as Trent has a
     *  harmonised HELP ME that is rear speaker stereo only"): one dot at the energy-weighted place of ALL seven speakers put
     *  a rear-only voice under loud fronts somewhere in the middle — the fronts outweighed it. A dot per layer alone (tried
     *  first) only slid between that layer's own speakers (Stuart: "the balls are left/right between their respective L/R's
     *  not filling the room"). So: the whole-room dot as before (it fills the room), and on top a RING per band for the
     *  surrounds and one for the heights, each placed within its pair and sized by its own level — a voice only in the rears
     *  shows there. Order: layer-major (band b of layer g at g·VB + b); layer 0 = the filled dots. */
    var bands = [VizBand]()
    for (g, grp) in Self.vizLayers.enumerated() { for b in 0..<Self.VB {
      var t: Float = 0, ax: Float = 0, ay: Float = 0, az: Float = 0
      for s in grp { let e = E[s][b]; t += e; ax += e * p.pos[s].x; ay += e * p.pos[s].y; az += e * p.pos[s].z }
      var nb = VizBand(at: t > 0 ? P3(x: ax / t, y: ay / t, z: az / t) : P3(x: 0, y: 0, z: 0), db: db(t))
      if vizPrev.count == Self.VB * Self.vizLayers.count { let o = vizPrev[g * Self.VB + b], k: Float = 0.4   // glide, and a level that falls 45 dB/s (as a meter)
        if t > 0 { nb.at = P3(x: o.at.x + (nb.at.x - o.at.x) * k, y: o.at.y + (nb.at.y - o.at.y) * k, z: o.at.z + (nb.at.z - o.at.z) * k) } else { nb.at = o.at }
        nb.db = max(nb.db, o.db - 1.5) }
      bands.append(nb) } }
    vizPrev = bands
    for s in 0..<NS { vizSpk[s] = max(db(spkE[s]), vizSpk[s] - 1.5) }
    vizSub = max(db(subE), vizSub - 1.5)
    out.bands = bands; out.spkDb = vizSpk; out.subDb = vizSub
    return out
  }
  func conv(_ s: Int, _ t: Tap, _ ear: Int, _ F: Int, _ dst: inout [Float], src: [Float]? = nil) {
    if t.gain == 0 { for i in 0..<F { dst[i] = 0 }; return }
    let L = T - 1, start = ((readPos - t.delay - L) % N + N) % N
    let f = src ?? ((eqOn && eqFeed.count == NS && eqFeed[s].count == N) ? eqFeed[s] : feed[s])
    for i in 0..<(F + L) { seg[i] = f[(start + i) % N] * t.gain }
    if t.slot >= 0 { irBuf[t.gen].withUnsafeBufferPointer { irp in vDSP_conv(seg, 1, irp.baseAddress! + (t.slot * 2 + ear) * T + T - 1, -1, &dst, 1, vDSP_Length(F), vDSP_Length(T)) } }
    else { hrir.ir.withUnsafeBufferPointer { irp in vDSP_conv(seg, 1, irp.baseAddress! + (t.ir * 2 + ear) * T + T - 1, -1, &dst, 1, vDSP_Length(F), vDSP_Length(T)) } }
  }
}


// ── ★★ 12-24 THE ROOM VIEW: from above (left) and from the side (right), the app's colours (low red → high blue)
/** the floating Room View's own picture, in Settings: as big as there is room for, asleep when nothing plays */
struct RoomView: NSViewRepresentable { var about: String; var playing: Bool
  func makeNSView(context: Context) -> Host { Host(RoomPlace(about)) }
  func updateNSView(_ v: Host, context: Context) { v.move(RoomPlace(about)); if playing { v.wake() } }
  static func dismantleNSView(_ v: Host, coordinator: ()) { v.link?.invalidate(); v.link = nil }
  final class Host: NSView { let pic: RoomPic; var link: CADisplayLink?; private var still = 0
    init(_ p: RoomPlace) { pic = RoomPic(RoomSense(p)); super.init(frame: .zero); wantsLayer = true; pic.autoresizingMask = [.width, .height]; addSubview(pic); pic.note = "Nothing playing" }
    required init?(coder: NSCoder) { nil }
    func move(_ p: RoomPlace) { let a = pic.sense.place; guard zip(a.s, p.s).contains(where: { $0.x != $1.x || $0.y != $1.y || $0.z != $1.z || $0.g2 != $1.g2 }) || a.sub2 != p.sub2 else { return }; pic.sense.place = p; pic.needsLayout = true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); link?.invalidate(); link = nil; guard window != nil else { return }
      let l = displayLink(target: self, selector: #selector(beat)); l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30); l.isPaused = true; l.add(to: .main, forMode: .common); link = l }
    func wake() { still = 0; if link?.isPaused == true { link?.isPaused = false } }
    @objc private func beat() { let L = Live.shared
      if !L.playing { still += 1; if still > 60 { pic.sense.clear(); pic.note = "Nothing playing"; pic.show(true); link?.isPaused = true; return } } else { still = 0; pic.note = "" }
      guard window?.occlusionState.contains(.visible) == true else { return }; pic.sense.step(L.core, L.heardLag); pic.show() } } }

// ── UI
struct Pad: View {
  @Binding var pos: [P3]; @Binding var sel: Int; var link: Bool
  var room: (W: Float, D: Float, back: Float, left: Float) = (5, 6, 3, 2.5)
  /** ★ 12-24 zoomed to the room (was a fixed 6 m): the farthest wall or speaker from your head, + a margin */
  var span: CGFloat {
    var m: Float = 1.5
    m = max(m, room.left, room.W - room.left, room.back, room.D - room.back)
    var sp: Float = 0; for q in pos { sp = max(sp, abs(q.x), abs(q.z)) }
    if sp > m { m = sp.rounded(.up) }   // a speaker outside the room: whole metres, so a drag does not rescale under the mouse
    return CGFloat(m) + 0.35 }
  func color(_ i: Int) -> Color { let c: [Color] = [.blue, .red, .green, .cyan, .orange, .purple, .pink, .mint, .teal, .yellow, .indigo, .brown, .gray]; return c[i % c.count] }
  var body: some View {
    GeometryReader { g in
      let s = min(g.size.width, g.size.height), c = CGPoint(x: g.size.width / 2, y: g.size.height / 2), k = s / 2 / span
      ZStack {
        Rectangle().fill(Color.black.opacity(0.001))
        // the ROOM: walls at x = −left … W−left, z = −back … D−back (your head at 0)
        let rx0 = c.x + CGFloat(-room.left) * k, rx1 = c.x + CGFloat(room.W - room.left) * k
        let rz0 = c.y - CGFloat(room.D - room.back) * k, rz1 = c.y + CGFloat(room.back) * k
        Rectangle().fill(Color(NSColor.windowBackgroundColor)).frame(width: rx1 - rx0, height: rz1 - rz0).position(x: (rx0 + rx1) / 2, y: (rz0 + rz1) / 2)
        Rectangle().stroke(Color.secondary, lineWidth: 2).frame(width: rx1 - rx0, height: rz1 - rz0).position(x: (rx0 + rx1) / 2, y: (rz0 + rz1) / 2)
        ForEach([1, 2, 3, 4, 5, 6], id: \.self) { r in Circle().stroke(Color.gray.opacity(0.3)).frame(width: CGFloat(r) * 2 * k, height: CGFloat(r) * 2 * k).position(c) }
        Text("Front").font(.caption).foregroundColor(.secondary).position(x: c.x, y: c.y - s / 2 + 8)
        Text("Back").font(.caption).foregroundColor(.secondary).position(x: c.x, y: c.y + s / 2 - 8)
        Circle().fill(Color.gray.opacity(0.5)).frame(width: 28, height: 28).position(c)
        Path { p in p.move(to: CGPoint(x: c.x - 5, y: c.y - 14)); p.addLine(to: CGPoint(x: c.x, y: c.y - 22)); p.addLine(to: CGPoint(x: c.x + 5, y: c.y - 14)) }.fill(Color.gray)
        ForEach(0..<NS, id: \.self) { i in
          let d = 24 + CGFloat(max(-1, min(2.5, pos[i].y))) * 7
          Circle().fill(color(i).opacity(0.85)).frame(width: d, height: d)
            .overlay(Circle().stroke(Color.white, lineWidth: sel == i ? 3 : 0))
            .overlay(Text(SPK[i]).font(.caption2.bold()).foregroundColor(.white))
            .position(x: c.x + CGFloat(pos[i].x) * k, y: c.y - CGFloat(pos[i].z) * k)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("pad")).onChanged { v in
              sel = i
              let x = Float((v.location.x - c.x) / k), z = Float((c.y - v.location.y) / k)
              pos[i].x = max(-6, min(6, x)); pos[i].z = max(-6, min(6, z))
              if link, let j = PAIRS[i] { pos[j].x = -pos[i].x; pos[j].z = pos[i].z }
            })
        }
      }.coordinateSpace(name: "pad")
    }
  }
}

struct ContentView: View {
  @ObservedObject var e = Engine.shared
  @State var pos = DEFAULT
  @State var gainDB = [Float](repeating: 0, count: NS)
  @State var delayMS = [Float](repeating: 0, count: NS)
  @State var sel = 0
  @State var link = true
  @State var headSel = HEAD_PICK
  @State var toneOwn = true
  @State var mode = 0
  @State var subDB: Float = 0
  @State var subOn = true
  @State var trimO: Float = 0
  @State var trimA: Float = 0
  @State var roomOn = true
  @State var W: Float = 5
  @State var D: Float = 6
  @State var H: Float = 2.6
  @State var reflDB: Float = -6
  @State var cReflOwn = false   // ★★ 12-25 night the folded centre's own reflections
  @State var cReflDB: Float = -30
  @State var cReflHz: Float = 800
  @State var midFillPct: Float = 0
  @State var layoutSel = 0   // ★ 12-26 5.1.2 / 5.1 / 2.1
  @State var aBlend: Float = 0
  @State var aPreset = 1
  @State var note = ""
  @State var playFrac: Double = 0
  @State var scrubbing = false
  let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
  @State var seatBack: Float = 3
  @State var seatLeft: Float = 2.5
  @State var earY: Float = 1.2
  @State var aimAuto = [Bool](repeating: true, count: NS)
  @State var aimDown = [Float](repeating: 45, count: NS)
  @State var aimAcross = [Bool](repeating: false, count: NS)
  @State var pattern = 0
  @State var beam = false
  @State var ypaoEQ = false
  @State var tailOn = true
  @State var tailDB: Float = 0
  @State var rt60: Float = 0.35
  @State var absDB: [Float] = [0, 0, 0, 0, 0]
  @State var autoRT = false
  @State var xover: Float = 160
  @State var calibrated = true   // ★ 12-29 always (Stuart: "odd that its there as the auto calibration would set the levels"): the Room Optimiser measures with it on, off only undid part of that
  @State var speakerEQ = false
  @State var toneCal = true
  @State var toneTop = false
  @State var toneAir: Float = 0
  @State var heightCue: Float = 0
  @State var frontAir: Float = 0
  @State var spark: Float = 0   // ★ 12-27 Engine.sparkDB
  @State var undo: (text: String, curves: [[Double]]?, head: String, sl: Sliders, what: String)? = nil   // before the last Reset or Room Optimiser
  @State var tab = Int(ProcessInfo.processInfo.environment["STEER_TAB"] ?? "") ?? 0
  @State var cur: String? = Rooms.current()   // the room this began as: "" = Default, nil = one never saved
  @State var rooms = Rooms.names(); @State var hasUns = Rooms.hasUnsaved; @State var changed = false; @State var naming = false; @State var renaming = false; @State var replacing = false; @State var deleting = false; @State var typed = ""
  @State var playing = false
  @State var opened = ""   // the room as Settings opened: closed with nothing touched, nothing is sent
  @ObservedObject var v = Live.shared
  @State var shortScr: Bool = true     // ★ 12-27 the heights' scramble, short
  @State var rearNoFill: Bool = false   // ★ 12-27 the sides and rears
  @State var rearAir: Bool = false
  @State var dipFill: Float = 0
  @State var dipWide = false
  @State var spreadPct: Float = 100   // ★ 12-27 VibeUpmix51.spreadMax (surrounds)
  @State var spreadHPct: Float = 100   // ★ 12-27 VibeUpmix51.spreadMaxH (heights)
  @State var dblOn = false   // ★ 12-27 VibeUpmix51.doubled
  @State var toneExH = false
  @State var centreOn = true
  @State var autoCentre = true          // ★ the switch: a 5.1 file's own centre turns the centre speaker on (Stuart: "or have the option")
  @State var centreChoice: Bool? = nil
  @State var restored = false
  @State var matchLoud = UserDefaults.standard.object(forKey: "steer.match") as? Bool ?? true
  @State var lfeOurs = UserDefaults.standard.object(forKey: "steer.lfe") as? Bool ?? true
  @State var hDecor = UserDefaults.standard.object(forKey: "steer.hdecor") as? Bool ?? false
  @State var hSteady = UserDefaults.standard.object(forKey: "steer.hsteady") as? Bool ?? false
  @State var hStrict: Double = UserDefaults.standard.object(forKey: "steer.hstrict") as? Double ?? 1.5
  /* ★ 12-25 TWO SETS OF SPEAKER LEVELS (Stuart: "our stereo upmix boosts the heights and rears but that causes issues with
   *  real 5.1"): the upmix's (+3 surrounds, +5 heights — they make up for what the flat upmix takes from the fronts) and a
   *  real 5.1 mix's own (fronts, centre, surrounds at 0; the heights as the upmix's, they ARE the upmix there). The one in
   *  use is gainDB; the other waits here. Both saved. */
  // ★ 12-25 night ONE SET OF LEVELS, as an AV receiver (Stuart: "not changed the settings from the 5.1 either only the centre
  //  speaker disabling for the stereo mixes" — "Yes do that"): the stereo/5.1 sets, both YPAO's, are gone.
  @State var savedText = ""   // the listener's own centre setting, kept while a file with a real centre plays
  @State var centreSmall = true
  @State var centreHz: Float = 160
  /** ★ 12-26 a room preset's note, and which speakers it leaves outside its walls (the presets move the room, not the speakers) */
  func roomNote(_ t: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { let o = e.outside(); note = t + (o.isEmpty ? "" : ". Some speakers are now outside its walls") } }
  /* ★★★ 12-29 LAYOUTS (Stuart: "based on Dolby Atmos recommended speaker placement … etc"): our own name first, theirs only in the line underneath, and only where it is true. Checked 12-29:
   *  • Dolby, "7.1.4 Overhead Speakers" + Home Theater Installation Guidelines r3.1: L/R 22–30°, sides 90–110°, rears 135–150°, tops 45° up from the side (30–55°), in line with L/R.
   *  • Auro-3D Home Theater Setup v12, table 3, 7.1+4H: L/R 30°, surrounds 110°, backs 150°, heights 30° up, over L R Ls Rs.
   *  • DTS: "DTS:X doesn't require any specific speaker layout" (dts.com/dts-x), so nothing may say it is theirs. Ours: heights at 35° front and rear.
   *  The default is his tuning: Dolby's places but for the fronts at ±45° (his words underneath, 12-29). Places only: the levels are the Room Optimiser's work. */
  static let PLACES: [(name: String, what: String)] = [("Default", "Based on Dolby Atmos recommended 7.1.4 layout, with wider fronts"), ("7.1.4 Overhead", "Based on Dolby Atmos recommended speaker placement"),
    ("7.1.4 Layered", "Based on Auro-3D recommended speaker placement"), ("7.1.4 Front and rear heights", "Heights high on the front and rear walls. DTS:X suits any layout, so it has no official one")]
  static func places(_ k: Int) -> [P3] { func q(_ az: Float, _ el: Float, _ r: Float) -> [P3] { [P3.azEl(-az, el, r), P3.azEl(az, el, r)] }; let c = [P3(x: 0, y: 0, z: 3)]
    switch k { case 1: return q(30, 0, 3) + c + q(90, 0, 2) + q(135, 0, 1.9) + [P3(x: -1.5, y: 1.34, z: 1.34), P3(x: 1.5, y: 1.34, z: 1.34), P3(x: -1.5, y: 1.34, z: -1.34), P3(x: 1.5, y: 1.34, z: -1.34)]
    case 2: return q(30, 0, 3) + c + q(110, 0, 2) + q(150, 0, 1.55) + q(30, 30, 2.6) + q(110, 30, 2.3)
    case 3: return q(30, 0, 3) + c + q(90, 0, 2) + q(135, 0, 1.9) + q(30, 35, 2.3) + q(150, 35, 1.9)
    default: return tunedPos } }
  /** his tuning (Default.plist): what a new Mac starts with, and what Reset goes back to */
  static let tuned: [String: Any] = Bundle.main.url(forResource: "Default", withExtension: "plist").flatMap { NSDictionary(contentsOf: $0) as? [String: Any] } ?? [:]
  static let tunedPos: [P3] = (tuned["steer.settings"] as? String ?? "").split(separator: "\n").filter { $0.contains(" x ") && $0.contains(" level ") }.compactMap { l in
    func f(_ k: String) -> Float? { l.components(separatedBy: " \(k) ").dropFirst().first?.split(separator: " ").first.flatMap { Float($0) } }; guard let x = f("x"), let y = f("y"), let z = f("z") else { return nil }; return P3(x: x, y: y, z: z) }
  var place: Int? { (0..<Self.PLACES.count).first { k in let q = Self.places(k); return q.count == pos.count && zip(q, pos).allSatisfy { abs($0.x - $1.x) < 0.02 && abs($0.y - $1.y) < 0.02 && abs($0.z - $1.z) < 0.02 } } }
  func pick(_ k: Int) { let q = Self.places(k); guard q.count == NS else { return }; pos = q; aimAuto = .init(repeating: true, count: NS); aimAcross = .init(repeating: false, count: NS)
    if k == 0, let st = Self.tuned["steer.settings"] as? String { let l = st.split(separator: "\n").filter { $0.contains(" level ") }; func f(_ t: Substring, _ w: String) -> Float? { t.components(separatedBy: w).last?.trimmingCharacters(in: .whitespaces).split(separator: " ").first.flatMap { Float($0) } }
      let g = l.compactMap { f($0, " level ") }, dl = l.compactMap { f($0, " delay ") }; if g.count == NS, dl.count == NS { gainDB = g; delayMS = dl; note = "Default: its own levels and delays are back too"; return } }
    note = "\(Self.PLACES[k].name): now run the Room Optimiser, under AV Receiver" }
  func snapUndo(_ w: String) { undo = (settingsText(), UserDefaults.standard.array(forKey: ypaoKey(e.headName)) as? [[Double]], e.headName, Live.shared.sliders(), w) }
  func curves(_ c: [[Double]]?) { if let c, c.count == NS { e.setYPAOCurves(c.map { $0.map { Float($0) } }); UserDefaults.standard.set(c, forKey: ypaoKey(e.headName)) } else { e.setYPAOCurves([]); UserDefaults.standard.removeObject(forKey: ypaoKey(e.headName)) } }
  func setHead(_ v: String) { guard v != e.headName else { return }; UserDefaults.standard.set(v, forKey: "steer.head"); e.setHead(v); headSel = e.headName; e.setToneCal(own: toneOwn)
    let c = UserDefaults.standard.array(forKey: ypaoKey(e.headName)) as? [[Double]]; e.setYPAOCurves(c?.count == NS ? c!.map { $0.map { Float($0) } } : []); push(); e.manage(on: e.managed, fc: e.xoverHz)
    note = c == nil ? "Now run the Room Optimiser, under AV Receiver" : "" }
  func whole(_ text: String, _ c: [[Double]]?, _ head: String, _ sl: Sliders?) { if head != e.headName { setHead(head) }; pasteSettings(text); curves(c); push(); e.manage(on: subOn, fc: Double(xover)); if let sl { Live.shared.take(sl) } }
  func undoIt() { guard let u = undo else { return }; whole(u.0, u.1, u.2, u.3); undo = nil; note = "Put back as it was" }
  /** every speaker measured at the seat, silently, through the head: its level, its delay and the room's correction */
  func optimise() { guard !e.ypaoBusy else { return }; snapUndo("Undo Room Optimiser"); note = "Room Optimiser: measuring every speaker at your seat, silently…"
    e.virtualYPAO { lv, sdb, cv in gainDB = lv; let rr = pos.map { sqrt($0.x * $0.x + $0.y * $0.y + $0.z * $0.z) }, far = rr.max() ?? 0
      delayMS = rr.map { Float((((far - $0) / 343 * 1000) * 10).rounded() / 10) }   // a near speaker waits for the farthest: every first sound arrives together
      if let sdb { subDB = sdb }; if cv.count == NS { curves(cv.map { $0.map { Double($0) } }); ypaoEQ = true; push(); e.manage(on: e.managed, fc: e.xoverHz) }
      note = "Room Optimiser: levels, EQ and time delays set" } }
  /** ★ saved whenever they change (4 × a second): the text without its first line (the tune's name). While a file's own
   *  centre holds the centre speaker on, the centre is saved as the LISTENER's choice (it was: nothing saved at all while a
   *  5.1 file with a centre played — Stuart's height settings "keep resetting" at each relaunch, 12-25). */
  /** the room as text, for "did anything change": the centre as he left it, not as a film holds it */
  func roomKey() -> String { var t = settingsText(); if let c = centreChoice { t = t.replacingOccurrences(of: "centre speaker on", with: c ? "centre speaker on" : "centre speaker off (into the fronts)") }; return (t.split(separator: "\n", maxSplits: 1).last.map(String.init) ?? "") + " \(v.stereoCentre) \(v.voices) \(v.vroom) \(v.avoices) \(v.avroom) \(v.solid) \(v.away) \(e.ypaoCurves.hashValue)" }
  /** the room as it stands, whole */
  func roomNow(_ name: String?) -> RoomFile? { guard !e.ypaoBusy, var f = e.roomFile(settingsText()) else { return nil }; f.name = name; f.base = name == nil ? cur : nil; f.head = e.headName; f.curves = e.ypaoCurves.isEmpty ? nil : e.ypaoCurves.map { $0.map { Double($0) } }; f.centre = v.stereoCentre; return f }
  func tellRoom() { if SNAP == nil { DistributedNotificationCenter.default().postNotificationName(VS_ROOM, object: nil, userInfo: nil, deliverImmediately: true) } }
  func listRooms() { rooms = Rooms.names(); hasUns = Rooms.hasUnsaved }
  /** closed, or on to another room, with changes nobody saved: kept as they are */
  func sendRoom() { saveIfChanged(); let k = roomKey(); guard !opened.isEmpty, k != opened, let f = roomNow(nil) else { return }   // opened and closed: the room VibeSurround has is the right one
    do { try f.write(Rooms.unsaved); try f.write(Rooms.now); opened = k; tellRoom() } catch { note = "Could not save: \(error.localizedDescription)" } }
  func saveRoom(_ n: String) { guard let f = roomNow(n) else { return }
    do { if let old = rooms.first(where: { $0.caseInsensitiveCompare(n) == .orderedSame }), old != n { try FileManager.default.moveItem(at: Rooms.url(old), to: Rooms.url(n)) }; try f.write(Rooms.url(n)); try f.write(Rooms.now); if cur == nil || changed { try? FileManager.default.removeItem(at: Rooms.unsaved) }   // it is that room now
      cur = n; opened = roomKey(); changed = false; note = "Saved: \(n)"; tellRoom() } catch { note = "Could not save: \(error.localizedDescription)" }; listRooms() }
  /** nil: the changes nobody saved */
  func openRoom(_ n: String?) { guard !e.ypaoBusy, var f = Rooms.open(n) else { note = "That room could not be opened"; listRooms(); return }; if changed { sendRoom() }; undo = nil
    var sl = v.sliders(); sl.voices = f.voices ?? sl.voices; sl.vroom = f.vroom ?? sl.vroom; sl.avoices = f.avoices ?? sl.avoices; sl.avroom = f.avroom ?? sl.avroom; sl.solid = f.solid ?? sl.solid; sl.away = f.away ?? sl.away   // bass, treble, trim and upmix are not a room's
    f.vol = sl.vol; f.avol = sl.avol; f.dlg = sl.dlg; f.stereoUp = sl.stereoUp; f.bass = sl.bass; f.highs = sl.highs; f.big = true; f.sbass = sl.sbass; f.shighs = sl.shighs
    centreChoice = nil; whole(f.about, f.curves, f.head ?? e.headName, sl); if let c = f.centre { v.stereoCentre = c }; do { try f.write(Rooms.now) } catch { note = "Could not save: \(error.localizedDescription)" }
    cur = n; changed = false; opened = ""; note = ""; listRooms(); DispatchQueue.main.async { opened = roomKey(); tellRoom() } }   // at once: a change made right after must count as one
  func renameRoom(_ n: String) { guard let c = cur, !c.isEmpty, n != c else { return }; do { try FileManager.default.moveItem(at: Rooms.url(c), to: Rooms.url(n)); cur = n; if var f = RoomFile.read(Rooms.now), f.name == c { f.name = n; try f.write(Rooms.now) }; tellRoom() } catch { note = "Could not rename: \(error.localizedDescription)" }; listRooms() }
  func deleteRoom() { guard let c = cur, !c.isEmpty else { return }; do { try FileManager.default.trashItem(at: Rooms.url(c), resultingItemURL: nil); openRoom(""); note = "\(c) is in the Bin" } catch { note = "Could not delete: \(error.localizedDescription)" }; listRooms() }
  /** Save as… and Rename… */
  func askName(_ rename: Bool) { typed = rename ? cur ?? "" : { var k = 1, n = "My room"; while Rooms.has(n) { k += 1; n = "My room \(k)" }; return n }(); renaming = rename; naming = true }
  func named() { guard let n = Rooms.clean(typed) else { note = "Please choose another name"; return }; if Rooms.has(n), !(renaming && n.caseInsensitiveCompare(cur ?? "") == .orderedSame) { if renaming { note = "There is already a room called \(n)" } else { typed = n; replacing = true }; return }; renaming ? renameRoom(n) : saveRoom(n) }
  var roomBar: some View { let mine = !(cur ?? "").isEmpty
    return VStack(alignment: .leading, spacing: 8) { HStack { Picker("Room", selection: Binding(get: { changed || cur == nil ? Rooms.UNS : cur! }, set: { openRoom($0 == Rooms.UNS ? nil : $0) })) { Text(Rooms.DEF).tag(""); ForEach(rooms, id: \.self) { Text($0).tag($0) }; if changed || cur == nil || hasUns { Text(Rooms.UNS).tag(Rooms.UNS) } }
      if mine { Menu { Button("Rename…") { askName(true) }; Button("Delete…") { deleting = true } } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for this room") } }
      if changed || cur == nil { HStack { if mine && changed { Button("Save") { saveRoom(cur!) }.help("Into \(cur!)") }; Button("Save as…") { askName(false) }
      if changed, let c = cur { Button("Undo changes") { let was = c; sendRoom(); changed = false; openRoom(was) }.help("Back to \(c.isEmpty ? Rooms.DEF : c). Your changes stay under \(Rooms.UNS)") } } } }.disabled(e.ypaoBusy)
      .alert(renaming ? "Rename this room" : "Save this room", isPresented: $naming) { TextField("Name", text: $typed); Button(renaming ? "Rename" : "Save") { DispatchQueue.main.async { named() } }; Button("Cancel", role: .cancel) {} }
      .confirmationDialog("Replace \(typed)?", isPresented: $replacing) { Button("Replace", role: .destructive) { saveRoom(typed) }; Button("Cancel", role: .cancel) {} } message: { Text("There is already a room with this name.") }
      .confirmationDialog("Delete \(cur ?? "")?", isPresented: $deleting) { Button("Delete", role: .destructive) { deleteRoom() }; Button("Cancel", role: .cancel) {} } message: { Text("It moves to the Bin, and Default comes on.") } }
  /** test (STEER_TRY=1 with STEER_SNAP): every layout and head through the Room Optimiser, then Undo and Reset, printed; nothing is saved */
  func tryAll() { let first = roomKey(); func wait(_ n: Int = 0, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if e.ypaoBusy && n < 150 { wait(n + 1, f) } else { f() } } }
    func say(_ w: String) { func t(_ a: [Float]) -> String { a.map { String(format: "%.1f", $0) }.joined(separator: " ") }; print("TRY \(w) | place \(place ?? -1) | outside \(e.outside()) | level \(t(gainDB)) | delay \(t(delayMS)) | sub \(subDB) | curves \(e.ypaoCurves.count) | \(note)"); fflush(stdout) }
    var jobs: [(String, () -> Void)] = (1...3).map { k in ("layout \(k)", { pick(k) }) } + ["KU100", "H3", "H4", "H5"].map { h in ("head \(h)", { setHead(h) }) }
    func next() { if jobs.isEmpty { undoIt(); wait { say("undo"); openRoom(""); wait { say("Default room"); print("TRY back to the start:", roomKey() == first, "head", e.headName); pick(1); wait { pick(0); wait { say("default"); print("TRY default layout = the start:", roomKey() == first); tryRooms(first) } } } }; return }
      let j = jobs.removeFirst(); j.1(); wait { optimise(); wait { say(j.0); next() } } }
    next() }
  func tryRooms(_ first: String) { func at(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }; func ok(_ w: String, _ b: Bool) { print(b ? "ROOMS ok  " : "ROOMS BAD ", w, "| cur", cur ?? "nil", "| list", rooms, hasUns); fflush(stdout) }
    var A = "", B = ""; func same(_ x: URL, _ y: RoomFile?) -> Bool { guard let a = RoomFile.read(x), let y else { return false }; return a.sur.fir == y.sur.fir && a.st.fir == y.st.fir && a.sur.lv == y.sur.lv }
    ok("Default as it began", !changed && cur == ""); W = 6; setHead("H3"); v.away = 4; at(1) { ok("a change is seen", changed); optimise(); func done(_ f: @escaping () -> Void) { at(0.5) { e.ypaoBusy ? done(f) : at(0.5, f) } }; done { A = roomKey(); saveRoom("Evening / one".replacingOccurrences(of: "/", with: "-")); ok("saved", cur == "Evening - one" && !changed && rooms.count == 1)
      pick(2); at(1) { B = roomKey(); openRoom(""); at(1.5) { ok("Default again, the change kept", roomKey() == first && hasUns && v.away == 10); ok("Default's file is the built-in sound", same(Rooms.now, Rooms.standard)); ok("and made again it is the same sound", roomNow("").map { same(Rooms.now, $0) } ?? false)
        openRoom("Evening - one"); at(1.5) { ok("the saved room whole", roomKey() == A && e.headName == "H3" && v.away == 4 && !changed); ok("made again it is the same sound", roomNow("x").map { same(Rooms.url("Evening - one"), $0) } ?? false)
          openRoom(nil); at(1.5) { ok("the unsaved one back", roomKey() == B && cur == nil); saveRoom("Second"); ok("saved, nothing unsaved left", !hasUns && rooms.count == 2); renameRoom("Cinema"); ok("renamed", rooms == ["Cinema", "Evening - one"] && Rooms.current() == "Cinema")
            ok("names refused", [" ", "Default", "unsaved changes", ".x"].allSatisfy { Rooms.clean($0) == nil } && Rooms.clean("a/b:c") == "a-b-c"); W = 5; at(1) { sendRoom(); ok("closed with a change: kept, Cinema untouched", Rooms.current() == nil && Rooms.hasUnsaved && RoomFile.read(Rooms.url("Cinema"))?.about.contains("room 5.0") == false); exit(0) } } } } } } } }
  func saveIfChanged() {
    if SNAP != nil || ProcessInfo.processInfo.environment["STEER_LIVEFAKE"] != nil || ProcessInfo.processInfo.environment["STEER_LOUNGE"] != nil || ProcessInfo.processInfo.environment["STEER_ROOMOUT"] != nil { return }   // a test copy never writes his settings
    guard restored else { return }
    var full = settingsText()
    if let c = centreChoice { full = full.replacingOccurrences(of: "centre speaker on", with: c ? "centre speaker on" : "centre speaker off (into the fronts)") }
    let t = full.split(separator: "\n", maxSplits: 1).last.map(String.init) ?? ""
    guard t != savedText else { return }
    savedText = t
    UserDefaults.standard.set("VibeSurround room\n" + t, forKey: "steer.settings")
    UserDefaults.standard.set(autoCentre, forKey: "steer.autoCentre")
  }
  func push() {
    let p = e.p
    e.swapLocked {   // ★★ 12-24 the audio thread reads these: written under its lock (Stuart's 3rd crash)
    p.pos = pos; p.gain = gainDB.map { powf(10, $0 / 20) }; p.delay = delayMS.map { Int($0 * 48) }
    p.subGain = subOn ? powf(10, subDB / 20) : 0; p.mode = Mode(rawValue: mode)!
    p.roomOn = roomOn; p.W = W; p.D = D; p.H = H; p.seatBack = seatBack; p.seatLeft = seatLeft; p.earY = earY; p.aimAuto = aimAuto; p.aimDown = aimDown; p.aimAcross = aimAcross; p.pattern = pattern; p.beam = beam; p.tailOn = tailOn; p.tailDB = tailDB; p.rt60 = rt60; p.absDB = absDB; p.autoRT = autoRT; p.calibrated = calibrated; e.eqOn = speakerEQ; e.toneOn = toneCal && !toneExH; e.ypaoEQ = ypaoEQ; p.refl = powf(10, reflDB / 20); e.centreReflDB = cReflOwn ? cReflDB : nil; p.gOurs = powf(10, trimO / 20)
    p.version += 1 }
    e.gApple = powf(10, trimA / 20); e.appleBlend = aBlend; e.apply(); e.refreshEQ()
  }
  func row(_ t: String, _ v: Binding<Float>, _ r: ClosedRange<Float>, _ f: String) -> some View {
    HStack { Text(t).frame(width: 92, alignment: .leading); Slider(value: v, in: r); Text(String(format: f, v.wrappedValue)).font(.caption.monospacedDigit()).frame(width: 64, alignment: .trailing) }
  }
  func desc(_ q: P3) -> String {
    let r = sqrt(q.x * q.x + q.y * q.y + q.z * q.z), az = atan2(q.x, q.z) * 180 / .pi, el = asin(q.y / max(r, 1e-6)) * 180 / .pi
    return String(format: "az %+4.0f°   el %+3.0f°   %.1f m", az, el, r)
  }
  func settingsText() -> String {
    var t = "VibeSurround room\n"
    for i in 0..<NS { let q = pos[i]; let r = sqrt(q.x * q.x + q.y * q.y + q.z * q.z); let az = atan2(q.x, q.z) * 180 / .pi; let el = asin(q.y / max(r, 1e-6)) * 180 / .pi
      t += String(format: "%@  x %+.2f  y %+.2f  z %+.2f   az %+.0f° el %+.0f° %.2f m   level %+.1f dB   delay %.1f ms\n", SPK[i], q.x, q.y, q.z, az, el, r, gainDB[i], delayMS[i]) }
    t += (0..<NS).map { "\(SPK[$0]) aim " + (aimAuto[$0] ? "at me" : String(format: "%.0f° down", aimDown[$0]) + (aimAcross[$0] ? " across" : "")) }.joined(separator: " · ") + " · dispersion \(["BMR wide", "omni", "cone"][pattern])" + (beam ? ", treble beaming" : "") + "\n"
    t += String(format: "room tail %@ %+.1f dB, RT60 %.2f s\n", tailOn ? "on" : "off", tailDB, rt60)
    // ★ 12-25 these were "saved separately" and never pasted back (Stuart: "I dont know whats applied or not")
    t += "heights ambience \(["app", "stricter", "strict", "diffuse"][[0.5, 1.0, 1.5, 2.5].firstIndex(of: hStrict) ?? 0]) · decorrelated \(hDecor ? "on" : "off") · steady \(hSteady ? "on" : "off") · LFE in ours \(lfeOurs ? "on" : "off") · loudness match \(matchLoud ? "on" : "off") · layout \(["5.1.2", "5.1", "2.1"][layoutSel])\n"
    t += String(format: "crossover %.0f Hz · levels %@ · speaker EQ %@ · tone calibration %@ · height cue %.0f %% · front air %+.1f dB%@\n", xover, calibrated ? "calibrated" : "by distance", speakerEQ ? "on" : "off", toneCal ? (toneExH ? "on (all but the heights)" : (toneTop ? String(format: "on (below 5 kHz, air +%.1f dB)", toneAir) : "on")) : "off", heightCue, frontAir, (ypaoEQ ? " · YPAO EQ on" : "") + (midFillPct > 0 ? String(format: " · mid fill %.0f %%", midFillPct) : ""))
    t += String(format: "spread limit %.0f %% heights %.0f %%\n", spreadPct, spreadHPct)
    t += "doubled guitars in front \(dblOn ? "on" : "off")\n"
    t += String(format: "top sparkle %+.1f dB\n", spark)
    t += "height scramble \(shortScr ? "short" : "long")\n"
    t += "sides and rears \(rearNoFill ? "no dip fill" : "as the fill")\(rearAir ? " · with the treble lift" : "")\n"
    t += String(format: "dip fill %+.1f dB %@\n", dipFill, dipWide ? "wide only" : "everything")   // ★ 12-27
    t += "surfaces " + absDB.map { String(format: "%.1f", $0) }.joined(separator: " ") + (autoRT ? " decay from surfaces" : " decay manual") + "\n"
    t += String(format: "seat %.2f m from back wall, %.2f m from left wall, ear %.2f m\n", seatBack, seatLeft, earY)
    t += "head \(e.headName) · speakers \(LAY.name) · tone cal \(e.toneCalHead)\n"   // ★ 12-26 the HRTF (Head picker); pasted back it only says so — changing head relaunches
    t += "centre speaker \(centreOn ? "on" : "off (into the fronts)")" + (centreSmall ? String(format: " · small, crossover %.0f Hz", centreHz) : " · full range") + (cReflOwn ? String(format: " · centre reflections %.1f dB", cReflDB) + (cReflHz > 0 ? String(format: " above %.0f Hz", cReflHz) : "") : "") + "\n"
    t += String(format: "sub %@ %+.1f dB · reflections %@ %.1f dB · room %.1f × %.1f × %.1f m · level ours %+.1f dB · Apple %+.1f dB blend %.2f preset %d",
                subOn ? "on" : "off", subDB, roomOn ? "on" : "off", reflDB, W, D, H, trimO, trimA, aBlend, aPreset)
    return t
  }
  func tstr(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
  /** ★ 12-27 the most the surrounds and heights may take of a band — the upmix's own, so the song is read again */
  func setSpread() {
    let v = spreadPct / 100, h = spreadHPct / 100; guard VibeUpmix51.spreadMax != v || VibeUpmix51.spreadMaxH != h || VibeUpmix51.doubled != dblOn else { return }
    VibeUpmix51.doubled = dblOn; VibeUpmix51.spreadMax = v; VibeUpmix51.spreadMaxH = h; if let u = e.curURL { e.load(u) }
  }
  func setShort(_ reload: Bool = true) { guard shortScramble != shortScr else { return }; shortScramble = shortScr; if reload, let u = e.curURL { e.load(u) } }
  func setRears() { let E = type(of: e); guard E.rearNoFill != rearNoFill || E.rearAir != rearAir else { return }; E.rearNoFill = rearNoFill; E.rearAir = rearAir; e.manage(on: e.managed, fc: e.xoverHz) }
  func setSpark(_ v: Float) { spark = v; guard type(of: e).sparkDB != v else { return }; type(of: e).sparkDB = v; e.manage(on: e.managed, fc: e.xoverHz) }
  func pasteSettings(_ t: String) {
    defer { shortScr = !t.contains("height scramble long"); setShort() }
    defer { let q = t.split(separator: "\n").first { $0.hasPrefix("sides and rears") } ?? ""; rearNoFill = q.contains("no dip fill"); rearAir = q.contains("with the treble lift"); setRears() }
    defer { setSpark(t.split(separator: "\n").first { $0.hasPrefix("top sparkle") }.flatMap { l in Float(l.split(separator: " ").dropFirst(2).first ?? "") } ?? 0) }
    func nums(_ line: Substring) -> [Float] {
      var out: [Float] = []; var cur = ""
      for ch in line { if ch.isNumber || ch == "." || ch == "-" || ch == "+" { cur.append(ch) } else { if let v = Float(cur) { out.append(v) }; cur = "" } }
      if let v = Float(cur) { out.append(v) }; return out }
    var got = 0, gotDip = false, newSpread: Float = 100, newSpreadH: Float = 100, newDbl = false
    defer { spreadPct = newSpread; spreadHPct = newSpreadH; dblOn = newDbl; setSpread() }
    defer { if !gotDip && (dipFill != 0 || e.dipFillDB != 0) { dipFill = 0; e.dipFillDB = 0; e.manage(on: subOn, fc: Double(xover)) } }   // settings from before the dip fill had none
    for line in t.split(separator: "\n") {
      let w = line.split(separator: " ").first.map(String.init) ?? ""
      if let i = SPK.firstIndex(of: w), line.contains(" x ") {
        let n = nums(line.dropFirst(w.count)); if n.count >= 8 { pos[i] = P3(x: n[0], y: n[1], z: n[2]); gainDB[i] = n[6]; delayMS[i] = n[7]; got += 1 } }
      else if line.contains(" aim ") {
        for (i, part) in line.components(separatedBy: " · ").enumerated() where i < 7 {
          if part.contains("at me") { aimAuto[i] = true; aimAcross[i] = false } else if let v = nums(Substring(part)).first { aimAuto[i] = false; aimDown[i] = v; aimAcross[i] = part.contains("across") } }
        if line.contains("BMR") { pattern = 0 } else if line.contains("omni") { pattern = 1 } else if line.contains("cone") { pattern = 2 }
        beam = line.contains("treble beaming") }
      else if line.hasPrefix("heights ambience") {
        for (nm, v) in [("app", 0.5), ("stricter", 1.0), ("strict", 1.5), ("diffuse", 2.5)] where line.contains("ambience \(nm) ") { if hStrict != v { hStrict = v } }
        let dc = line.contains("decorrelated on"); if hDecor != dc { hDecor = dc }
        let sd = line.contains("steady on"); if hSteady != sd { hSteady = sd }
        let lf = line.contains("LFE in ours on"); if lfeOurs != lf { lfeOurs = lf }
        let mt = line.contains("loudness match on"); if matchLoud != mt { matchLoud = mt }
        let lt = line.components(separatedBy: "layout ").dropFirst().first?.split(separator: " ").first.map(String.init) ?? "5.1.2"
        layoutSel = lt == "2.1" ? 2 : lt == "5.1" ? 1 : 0; if e.layout != layoutSel { e.layout = layoutSel; e.manage(on: e.managed, fc: e.xoverHz) } }
      else if line.hasPrefix("room tail") { let n = nums(line); tailOn = line.contains(" on "); if n.count >= 2 { tailDB = n[0]; rt60 = n[n.count - 1] } }
      else if line.hasPrefix("crossover") { if let v = nums(line).first { xover = v; e.manage(on: subOn, fc: Double(v)) }; calibrated = true; if line.contains("speaker EQ") { speakerEQ = line.contains("speaker EQ on") }; if let r = line.range(of: "height cue") { heightCue = nums(line[r.upperBound...]).first ?? 0 } else { heightCue = 0 }; e.heightCue = heightCue / 100; if let r = line.range(of: "front air") { frontAir = Float(nums(line[r.upperBound...]).first ?? 0) } else { frontAir = 0 }; e.frontAirDB = frontAir; if let r = line.range(of: "mid fill ") { midFillPct = Float(nums(line[r.upperBound...]).first ?? 0) } else { midFillPct = 0 }; e.midFill = midFillPct / 100; ypaoEQ = line.contains("YPAO EQ on"); e.ypaoEQ = ypaoEQ; e.manage(on: e.managed, fc: e.xoverHz); toneExH = line.contains("all but the heights"); e.toneExHeights = line.contains("tone calibration on") && toneExH; toneTop = line.contains("below 5 kHz"); if let r = line.range(of: "kHz, air +") { toneAir = Float(nums(line[r.upperBound...]).first ?? 0) } else { toneAir = 0 }; e.setTone(keepTop: toneTop, airDb: Double(toneAir)); if line.contains("tone calibration") { toneCal = line.contains("tone calibration on") } }
      else if line.hasPrefix("spread limit") { let n = nums(line); newSpread = min(100, max(0, n.first ?? 100)); newSpreadH = n.count > 1 ? min(100, max(0, n[1])) : newSpread }   // (one number: both, as it was)
      else if line.hasPrefix("doubled guitars") { newDbl = line.contains(" on") }
      else if line.hasPrefix("dip fill") { gotDip = true; dipFill = nums(line).first ?? 0; dipWide = line.contains("wide only"); e.dipFillDB = dipFill; e.dipFillWide = dipWide; e.manage(on: subOn, fc: Double(xover)) }
      else if line.hasPrefix("surfaces") { let n = nums(line); if n.count >= 5 { absDB = Array(n.prefix(5)) }; autoRT = line.contains("from surfaces") }
      else if line.hasPrefix("centre speaker") { centreOn = !line.contains("off"); centreSmall = line.contains("small")
        if let rg = line.range(of: "centre reflections ") { cReflOwn = true; if let v = Float(line[rg.upperBound...].split(separator: " ").first ?? "") { cReflDB = v }
          if let ra = line.range(of: " dB above "), let hz = Float(line[ra.upperBound...].split(separator: " ").first ?? "") { cReflHz = hz } else { cReflHz = 0 }
          e.centreReflHz = Double(cReflHz) } else { cReflOwn = false }
        if centreSmall, let v = nums(line).first { centreHz = v; e.centreHz = Double(v) }; e.centreSmall = centreSmall; e.manage(on: subOn, fc: Double(xover)) }
      else if line.hasPrefix("seat") { let n = nums(line); if n.count >= 3 { seatBack = n[0]; seatLeft = n[1]; earY = n[2] } }
      else if line.hasPrefix("sub") { let n = nums(line); subOn = line.hasPrefix("sub on")
        if n.count >= 9 { subDB = n[0]; reflDB = n[1]; W = n[2]; D = n[3]; H = n[4]; trimO = n[5]; trimA = n[6]; aBlend = n[7]; aPreset = Int(n[8]) }
        roomOn = line.contains("reflections on") }
    }
    /* ★ 12-26 settings made for ANOTHER speaker layout (or before layouts: 5.1.2): L R C come across, every other speaker goes
     *  to this layout's own place, level 0 (a 5.1.2's ±110° surrounds are not 7.1.4's ±90° sides) */
    let from = t.components(separatedBy: "speakers ").dropFirst().first?.components(separatedBy: "\n").first?
      .components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces) ?? "5.1.2"   // ★ the name only (" · tone cal …" follows)
    if from != LAY.name {
      for i in 3..<NS { pos[i] = DEFAULT[i]; gainDB[i] = 0; delayMS[i] = 0; aimAuto[i] = true; aimDown[i] = 45; aimAcross[i] = false }
      note = "Settings from \(from): fronts, centre, room and tone taken; the other speakers at \(LAY.name)'s places"; return }
    note = got == NS ? "Settings pasted" : "Pasted \(got) of \(NS) speakers — is that a Copy settings text?"
  }
  func open() {
    let o = NSOpenPanel(); o.allowedContentTypes = [.audio, .movie, .audiovisualContent] + ["mkv", "mka", "webm", "m2ts", "ts"].compactMap { UTType(filenameExtension: $0) }; o.allowsMultipleSelection = false
    if o.runModal() == .OK, let u = o.url { e.load(u) }
  }
  // ── ★★★ 12-29 SETTINGS IN HIS FOUR GROUPS (Stuart: "Speakers · AV Receiver · Room (including head model) · Upmix options"), for anyone, not the workshop it was. Plain names, no makers' names
  //    (YPAO = Room Optimiser), nothing that does nothing while the sound plays. Heard at once; closing the window keeps it.
  static let NAMES = ["L": "Left", "R": "Right", "C": "Centre", "Ls": "Left side", "Rs": "Right side", "Lb": "Left rear", "Rb": "Right rear", "Ltf": "Left top front", "Rtf": "Right top front", "Ltr": "Left top rear", "Rtr": "Right top rear"]
  static let TYPES: [(name: String, what: String)] = [("BMR", "Flat panel speakers with a wide sound dispersal and no tweeter sweet spot"),
    ("All Round", "Speakers that send sound equally in every direction, like a HomePod. Spacious, with more of the room in the sound, but less precise"),
    ("Cone", "Traditional speakers that are more directional and have a noticeable tweeter sweet spot, so they need angling towards your seat more than the other two")]
  static let HEADS = ["KEMAR": "Head and shoulders", "KU100": "Head only", "H3": "Person 1", "H4": "Person 2", "H5": "Person 3"]
  /** ★★ 12-31 `done` at every step while the sound is live, not only when let go (Stuart: "all sliders need to be able to make changes to the live sound otherwise how does a user dial in the sound"); a loaded file is still made again only at the end */
  func slide<V: BinaryFloatingPoint>(_ t: String, _ v: Binding<V>, _ r: ClosedRange<Double>, _ st: Double, _ f: String, _ tip: String = "", done: (() -> Void)? = nil) -> some View {
    VStack(alignment: .leading, spacing: 4) { LabeledContent(t) { HStack { Slider(value: Binding(get: { Double(v.wrappedValue) }, set: { v.wrappedValue = V($0) }), in: r, step: st) { ed in if !ed { done?() } }.onChange(of: v.wrappedValue) { _ in if Live.shared.on { done?() } }.labelsHidden().accessibilityLabel(t); Text(String(format: f, Double(v.wrappedValue))).monospacedDigit().frame(width: 66, alignment: .trailing) }.frame(width: 290) }; if !tip.isEmpty { why(tip) } } }
  /** ★ 12-29 what it does AND what it costs, always in sight (Stuart: "things need clear explanations: Room tail gives the speakers an in room feel but adds a slight reverb effect") */
  func why(_ t: String) -> some View { Text(t).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
  func onOff(_ t: String, _ v: Binding<Bool>, _ sub: String = "") -> some View { Toggle(isOn: v) { VStack(alignment: .leading, spacing: 2) { Text(t); if !sub.isEmpty { why(sub) } } } }
  func remanage() { e.manage(on: e.managed, fc: e.xoverHz) }
  var speakerPicker: some View { Picker("Speaker", selection: $sel) { ForEach(0..<NS, id: \.self) { Text(Self.NAMES[SPK[$0]] ?? SPK[$0]).tag($0) } } }
  @ViewBuilder var speakersTab: some View {
    let up = Binding(get: { pos[sel].y }, set: { v in pos[sel].y = v; if link, let j = PAIRS[sel] { pos[j].y = v } })
    let away = Binding<Float>(get: { let q = pos[sel]; return sqrt(q.x * q.x + q.y * q.y + q.z * q.z) }, set: { v in let q = pos[sel], k = v / max(1e-4, sqrt(q.x * q.x + q.y * q.y + q.z * q.z)); pos[sel] = P3(x: q.x * k, y: q.y * k, z: q.z * k); if link, let j = PAIRS[sel] { pos[j] = P3(x: -pos[sel].x, y: pos[sel].y, z: pos[sel].z) } })
    Section("Layout") { ForEach(0..<Self.PLACES.count, id: \.self) { k in Button { pick(k) } label: { HStack(alignment: .firstTextBaseline) { Image(systemName: place == k ? "largecircle.fill.circle" : "circle").foregroundStyle(place == k ? Color.accentColor : .secondary)
        VStack(alignment: .leading, spacing: 2) { Text(Self.PLACES[k].name); Text(Self.PLACES[k].what).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 0) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(place == k ? .isSelected : []) }
      if place == nil { Text("Speakers moved by hand").foregroundStyle(.secondary) } }
    Section("Speaker type") { ForEach(0..<Self.TYPES.count, id: \.self) { k in Button { pattern = k } label: { HStack(alignment: .firstTextBaseline) { Image(systemName: pattern == k ? "largecircle.fill.circle" : "circle").foregroundStyle(pattern == k ? Color.accentColor : .secondary)
        VStack(alignment: .leading, spacing: 2) { Text(Self.TYPES[k].name); why(Self.TYPES[k].what) }; Spacer(minLength: 0) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(pattern == k ? .isSelected : []) }
      if pattern != 1 { onOff("Treble narrows off to the side", $beam, "Real speakers lose treble to the sides. On sounds more like real speakers in a room, but a little less bright") } }   // an all-round speaker has no side, and nothing to aim (Stuart 12-29: hide what does not apply)
    Section("Position") { speakerPicker; onOff("Move left and right together", $link, "Keeps the two sides matched. Turn it off to place one speaker by itself")
      slide("Distance", away, 0.3...6, 0.05, "%.2f m", "How far this speaker is from you. Closer sounds more direct; farther lets you hear more of the room"); slide("Height", up, -1.5...2.5, 0.05, "%+.2f m", "How far above or below your ears it sits")
      if pattern != 1 { onOff("Point at me", Binding(get: { aimAuto[sel] }, set: { v in aimAuto[sel] = v; if link, let k = PAIRS[sel] { aimAuto[k] = v } }), "Aims the speaker straight at your seat for the clearest sound. Off, you choose its tilt, which sounds softer and more spread out")
      if !aimAuto[sel] { slide("Tilt down", Binding(get: { aimDown[sel] }, set: { v in aimDown[sel] = v; if link, let k = PAIRS[sel] { aimDown[k] = v } }), 0...90, 5, "%.0f°", "0° faces straight ahead, 90° fires at the floor")
        onOff("Fire across the room", Binding(get: { aimAcross[sel] }, set: { v in aimAcross[sel] = v; if link, let k = PAIRS[sel] { aimAcross[k] = v } }), "As if fixed to a side wall and facing the other one. Wider, but less exact") } } } }
  @ViewBuilder var receiverTab: some View {
    Section("Room Optimiser") { HStack { VStack(alignment: .leading, spacing: 2) { Text(e.ypaoBusy ? "Measuring…" : "Calibrate the speakers"); why("Runs an automatic calibration of the speakers from your virtual seat, as an AV receiver does. It adjusts the level, EQ and time delay of each speaker. Run it every time you change the speaker type or positions, the room or the head model") }; Spacer(); Button("Run") { optimise() }.disabled(e.ypaoBusy) }
      if !e.ypaoCurves.isEmpty { onOff("Room correction", $ypaoEQ, "Evens out the tone the room adds, so every speaker sounds alike. Off, you hear more of the room's own character").onChange(of: ypaoEQ) { _ in push(); remanage() } } }
    Section("Levels") { speakerPicker
      slide("Level", Binding(get: { gainDB[sel] }, set: { v in let q = (v * 10).rounded() / 10; gainDB[sel] = q; if link, let k = PAIRS[sel] { gainDB[k] = q } }), -20...10, 0.5, "%+.1f dB", "How loud this one speaker is. The Room Optimiser sets it for you; change it to taste")
      slide("Delay", Binding(get: { delayMS[sel] }, set: { v in delayMS[sel] = v; if link, let k = PAIRS[sel] { delayMS[k] = v } }), 0...50, 0.1, "%.1f ms", "Holds a near speaker back so its sound reaches you with the others. Too much is heard as an echo") }
    Section("Bass") { onOff("Subwoofer", $subOn, "Plays the deep bass for every speaker. Off, the speakers play their own bass, and it is lighter"); if subOn { slide("Subwoofer level", $subDB, -12...12, 0.5, "%+.1f dB", "More gives weight and rumble; too much sounds boomy and covers voices"); slide("Crossover", $xover, 40...200, 10, "%.0f Hz", "Below this the subwoofer takes over from the speakers. Higher gives it more to do; too high and voices can sound thick") { e.manage(on: subOn, fc: Double(xover)) } }
      onOff("Small centre speaker", $centreSmall, "Sends the centre's bass to the left and right, as if it were a small speaker. Voices are cleaner, but have less weight"); if centreSmall { slide("Centre crossover", $centreHz, 60...250, 10, "%.0f Hz", "Below this the centre's bass goes to the left and right") { e.centreHz = Double(centreHz); e.manage(on: subOn, fc: Double(xover)) } }
      onOff("Film effects channel (LFE)", $lfeOurs, "The deep rumbles that films carry on their own channel. Off is calmer, for late at night").onChange(of: lfeOurs) { v in e.lfeOn = v; UserDefaults.standard.set(v, forKey: "steer.lfe") }
      slide("Midbass fullness", $dipFill, 0...9, 0.5, "%+.1f dB", "Restores some of the midbass that is lost to room reflections, centred on 160 Hz. More gives guitars and drums body; too much sounds woolly") { e.dipFillDB = dipFill; remanage() }
      if dipFill > 0 { onOff("Fullness on wide sounds only", $dipWide, "Keeps voices in the middle clean, and warms only what is spread wide").onChange(of: dipWide) { v in if e.dipFillWide != v { e.dipFillWide = v; remanage() } }
        onOff("Leave the sides and rears out of it", $rearNoFill, "They are not near the front wall, so they may not need it. Thinner around you, but clearer").onChange(of: rearNoFill) { _ in setRears() } } }
    Section("Tone") { onOff("Speaker tone correction", $toneCal, "Puts back tone the head model takes away, on every ear-level speaker. Off sounds duller"); slide("Body", $midFillPct, 0...150, 25, "%.0f %%", "Fills out voices and guitars, which speakers in a room can thin out. Too much sounds forward and boxy") { e.midFill = midFillPct / 100; remanage() }
      slide("Front air", $frontAir, 0...6, 0.5, "%+.1f dB", "Adds bite to cymbals and strings on the left and right. Too much sounds sharp") { e.frontAirDB = frontAir; remanage() }; slide("Sparkle", $spark, 0...9, 0.5, "%+.1f dB", "Lifts the very top, for shimmer and air. Too much can bring out hiss") { setSpark(spark) }
      onOff("Air and sparkle on the sides and rears too", $rearAir, "Makes what is around you as bright as the front. It can draw your attention behind you").onChange(of: rearAir) { _ in setRears() }
      slide("Height cue", $heightCue, 0...200, 25, "%.0f %%", "Shapes the tone of the overhead speakers so your ears place them above you. Too much makes them sound coloured") { e.heightCue = heightCue / 100; remanage() } }
    Section("Multichannel") { slide("Dialogue level", $v.dlg, -6...8, 0.5, "%+.1f dB", "How loud the centre speaker is in films and Atmos, where most speech is. More lifts voices over music and background sound; too much and they stand apart from the scene")
      onOff("Natural voices", $v.avoices, "Evens out the centre speaker and gives body to voices the left and right share, so dialogue and lead vocals sound natural instead of coloured by the room"); slide("Room on voices", $v.avroom, 0...100, 10, "%.0f %%", "Puts the centre voice in the room with everything else. More sounds farther away and echoey; 0 is clear and close")
      onOff("Solid positions", $v.solid, "Sounds shared by several speakers down one side come from one clear spot, instead of blurring or landing in your head. It adds a slight delay"); if v.solid { slide("Distance", $v.away, 0...18, 1, "%.0f", "How far away those sounds seem. More is farther, but less direct") } }
    Section("Delay") { onOff("Game mode", Binding(get: { v.game }, set: { v.askGame($0) }), "The sound arrives sooner, for games. It is more likely to skip, so leave it off for music and films. Bluetooth headphones add their own delay, which this cannot remove") } }
  @ViewBuilder var roomTab: some View {
    Section("Your head") { Picker("Head model", selection: Binding(get: { headSel }, set: { setHead($0) })) { ForEach(["KEMAR", "KU100", "H3", "H4", "H5"], id: \.self) { Text(Self.HEADS[$0] ?? $0).tag($0) } }
      Text("Everyone's ears are different. Try each one and keep the one that sounds most outside your head.").font(.callout).foregroundStyle(.secondary) }
    Section("Room") { LabeledContent("Start from") { Menu("Choose…") {
        Button("Mixing room") { W = 4.5; D = 4.5; H = 2.5; seatBack = 1.4; seatLeft = 2.25; earY = 1.1; roomOn = true; absDB = [-3, -1, -8, -6, -1]; autoRT = true; reflDB = -6; tailOn = true; tailDB = -30; roomNote("Mixing room: a small studio with a little treatment, close and clear. The default") }
        Button("Living room") { W = 6; D = 5; H = 2.5; seatBack = 1.5; seatLeft = 3; earY = 1.1; roomOn = true; absDB = [-3, -1, -10, -6, -1]; autoRT = true; reflDB = -5.8; tailOn = true; tailDB = -26; roomNote("Living room: larger and furnished, with a little echo") }
        Button("Listening room") { W = 5.5; D = 7; H = 2.8; seatBack = 2.6; seatLeft = 2.75; earY = 1.2; roomOn = true; absDB = [-8, -6, -10, -6, -8]; autoRT = false; rt60 = 0.26; reflDB = -8; tailOn = true; tailDB = -28; roomNote("Listening room: a treated hi-fi room, with a short, even echo") }
        Button("Mastering room") { W = 5.5; D = 6.5; H = 3; seatBack = 2.5; seatLeft = 2.75; earY = 1.2; roomOn = true; absDB = [-10, -8, -12, -6, -10]; autoRT = false; rt60 = 0.3; reflDB = -8; tailOn = true; tailDB = -28; roomNote("Mastering room: a larger, well-damped studio, dry and exact") }
        Button("No room") { roomOn = false; tailOn = false; note = "No room: only the speakers. Very clear, but it can sound inside your head" } }.fixedSize() }
      slide("Width", $W, 2...12, 0.1, "%.1f m"); slide("Length", $D, 2...12, 0.1, "%.1f m"); slide("Height", $H, 2...6, 0.1, "%.1f m"); why("A small room sounds close and tight. A big one sounds more spacious, with later echoes") }
    Section("Your seat") { slide("From the back wall", $seatBack, 0.2...8, 0.1, "%.1f m"); slide("From the left wall", $seatLeft, 0.2...10, 0.1, "%.1f m"); slide("Ear height", $earY, 0.5...1.8, 0.05, "%.2f m"); why("Where you sit changes which echoes reach you first. Close to the back wall gives more bass and more echo from behind"); Button("Centre my seat") { seatLeft = W / 2 } }
    Section("Echo") { onOff("Wall reflections", $roomOn, "The first echoes off the walls, floor and ceiling. They put the sound outside your head; without them it is clearer, but can sound inside it"); if roomOn { slide("Reflections", $reflDB, -30...0, 0.1, "%.1f dB", "How strong those echoes are. More sounds like a real room, but less crisp")
        onOff("Room tail", $tailOn, "Gives the speakers an in-room feel, but adds a slight reverb effect"); if tailOn { slide("Tail level", $tailDB, -40...10, 1, "%+.0f dB", "How loud that reverb is. Keep it low for clear voices"); onOff("Length from the surfaces", $autoRT, "Works out how long the reverb lasts from the room's size and surfaces. Off, you set it"); if !autoRT { slide("Tail length", $rt60, 0.1...1.5, 0.05, "%.2f s", "How long the reverb takes to die away. Longer is grander, but muddier") } } } }
    if roomOn { Section("Surfaces") { why("How much sound each surface soaks up. 0 dB is bare and hard, like glass or tiles: a livelier room. Higher is soft, like curtains or carpet: a calmer, clearer one"); slide("Side walls", soak(0), 0...20, 1, "%.0f dB"); slide("Front wall", soak(1), 0...20, 1, "%.0f dB"); slide("Back wall", soak(2), 0...20, 1, "%.0f dB"); slide("Floor", soak(3), 0...20, 1, "%.0f dB"); slide("Ceiling", soak(4), 0...20, 1, "%.0f dB") } } }
  func soak(_ i: Int) -> Binding<Float> { Binding(get: { -absDB[i] }, set: { absDB[i] = -$0 }) }
  @ViewBuilder var upmixTab: some View {
    Section("Stereo") { why("7.1.4 Upmix spreads stereo over all the speakers around and above you. Passthrough leaves it exactly as it was made"); Picker("Stereo music and video", selection: $v.stereoUp) { Text("7.1.4 Upmix").tag(true); Text("Passthrough").tag(false) }.pickerStyle(.segmented); if !v.stereoUp { why("Choose 7.1.4 Upmix to use the settings below") } }
    Group { Section("Voices") { onOff("Centre speaker", $v.stereoCentre, "Plays voices from a speaker of their own, firmly in front. Off, the left and right share them: wider, but less anchored"); onOff("Natural voices", $v.voices, "Evens out speech and lead vocals, so they sound natural instead of coloured by the room"); if v.voices { slide("Room on voices", $v.vroom, 0...100, 10, "%.0f %%", "Puts voices in the room with the music. More sounds farther away and echoey; 0 is clear and close") } }
      Section("Around you") { slide("Sides and rears", $spreadPct, 0...100, 5, "%.0f %%", "How much of a wide sound may move to the sides and behind you. More surrounds you; less keeps the band in front") { setSpread() }; onOff("Keep doubled guitars in front", $dblOn, "Rock guitars recorded twice, one each side, stay at the front instead of wrapping around you").onChange(of: dblOn) { _ in setSpread() } }
      Section("Above you") { slide("Heights", $spreadHPct, 0...100, 5, "%.0f %%", "How much of a wide sound may rise overhead. More is taller and airier; less keeps it at ear level") { setSpread() }
        Picker("Sound sent up", selection: $hStrict) { Text("Most").tag(0.5); Text("More").tag(1.0); Text("Normal").tag(1.5); Text("Least").tag(2.5) }.pickerStyle(.segmented).onChange(of: hStrict) { v in VibeUpmix51.heightStrict = Float(v); UserDefaults.standard.set(v, forKey: "steer.hstrict") }
        why("What may go overhead. Most lets instruments rise too; Least sends up only the airy sounds, such as rain, applause and echo")
        onOff("Steady heights", $hSteady, "Cymbals stay put instead of jumping up with every hit. Off is livelier, but restless").onChange(of: hSteady) { v in VibeUpmix51.steadyHeights = v; UserDefaults.standard.set(v, forKey: "steer.hsteady") }
        onOff("Separate the heights", $hDecor, "Makes the overhead sound different enough not to blur the cymbals in front. It adds a very short trail to sounds above you").onChange(of: hDecor) { v in e.heightDecor = v; UserDefaults.standard.set(v, forKey: "steer.hdecor"); remanage() }
        if hDecor { onOff("Longer trail above and behind", Binding(get: { !shortScr }, set: { shortScr = !$0; setShort() }), "Bigger and more spacious, but drums, rain and choirs are less clean") } } }.disabled(!v.stereoUp) }
  var window: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        HStack { VStack(alignment: .leading, spacing: 2) { Text(v.on ? "Playing to \(v.outName)" : "Not playing").font(.headline); Text(v.note.isEmpty ? " " : v.note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }; Spacer(); if !v.on && !v.onCall { Button("Start") { v.start(e, settingsText) } } }
        roomBar
        Pad(pos: $pos, sel: $sel, link: link, room: (W, D, seatBack, seatLeft)).frame(minWidth: 380, minHeight: 230, maxHeight: .infinity).clipped()
        Text("Drag a speaker to move it").font(.callout).foregroundStyle(.secondary)
        if v.on || SNAP != nil { RoomView(about: settingsText(), playing: playing).frame(minWidth: 380, minHeight: 200, maxHeight: .infinity).background(Color(white: 0.1)).clipShape(RoundedRectangle(cornerRadius: 12)) }
        if !note.isEmpty { Text(note).fixedSize(horizontal: false, vertical: true) }
        let out = e.outside(); if !out.isEmpty && roomOn { Label("Outside the room: " + out.map { Self.NAMES[$0] ?? $0 }.joined(separator: ", ") + ". Move them in, or make the room bigger", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        if let u = undo, !e.ypaoBusy { Button(u.what) { undoIt() } }
        Text("Dolby, Dolby Atmos, DTS:X, Auro-3D and HomePod are trademarks of their owners, who have not made or approved VibeSurround.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }.padding(16).frame(minWidth: 412)
      Divider()
      VStack(spacing: 0) { Picker("", selection: $tab) { Text("Speakers").tag(0); Text("AV Receiver").tag(1); Text("Room").tag(2); Text("Upmix").tag(3) }.pickerStyle(.segmented).labelsHidden().padding([.horizontal, .top], 16)
        Form { switch tab { case 0: speakersTab; case 1: receiverTab; case 2: roomTab; default: upmixTab } }.formStyle(.grouped).id(tab) }.frame(width: 520)
    }.frame(minHeight: 740).background(Color(nsColor: .windowBackgroundColor)).tint(.accentColor)
  }
  var started: some View { window
    .onAppear { if let c = UserDefaults.standard.array(forKey: ypaoKey(e.headName)) as? [[Double]], c.count == NS { e.setYPAOCurves(c.map { $0.map { Float($0) } }) }
      e.matchOn = matchLoud; e.lfeOn = lfeOurs; e.heightDecor = hDecor; VibeUpmix51.heightStrict = Float(hStrict); VibeUpmix51.steadyHeights = hSteady; push()
      let env = ProcessInfo.processInfo.environment
      // ★ 12-25 YOUR LAST SETTINGS, not "App now", at every start (they were lost at each relaunch); App now is a button
      if env["STEER_SETTINGS"] == nil {
        if let saved = UserDefaults.standard.string(forKey: "steer.settings") { pasteSettings(saved)
          autoCentre = UserDefaults.standard.object(forKey: "steer.autoCentre") as? Bool ?? true; note = "" }
        
        restored = true }
      if let sp = env["STEER_SETTINGS"], let bk = env["STEER_BAKE"], let st = try? String(contentsOfFile: sp, encoding: .utf8) {
        pasteSettings(st)
        if let fp = env["STEER_EQFILE"], let t = try? String(contentsOfFile: fp, encoding: .utf8) {
          let c = t.split(separator: "\n").filter { $0.hasPrefix("EQ ") }.map { $0.split(separator: " ").dropFirst(2).compactMap { Float($0) } }
          if c.count == NS { e.setYPAOCurves(c) } }
        let nf = Int(env["STEER_NF"] ?? "") ?? 2048
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if env["STEER_BAKE2"] == "1" { e.bake2(to: bk, NF: nf) } else { e.bake(to: bk) }; exit(0) }
      }
      if let sp = env["STEER_SETTINGS"], let list = env["STEER_IN"], let out = env["STEER_OUT"],
         let st = try? String(contentsOfFile: sp, encoding: .utf8), let li = try? String(contentsOfFile: list, encoding: .utf8) {
        e.eng.mainMixerNode.outputVolume = 0
        if env["STEER_MATCH"] == "0" { e.matchOn = false }
        if let h = env["STEER_HSTRICT"], let v = Float(h) { VibeUpmix51.heightStrict = v }
        if let h = env["STEER_HSTEADY"] { VibeUpmix51.steadyHeights = h == "1" }
        if let h = env["STEER_HDECOR"] { e.heightDecor = h == "1" }
        if let fp = env["STEER_EQFILE"], let t = try? String(contentsOfFile: fp, encoding: .utf8) {   // test renders: YPAO EQ curves from a file
          let c = t.split(separator: "\n").filter { $0.hasPrefix("EQ ") }.map { $0.split(separator: " ").dropFirst(2).compactMap { Float($0) } }
          if c.count == NS { e.setYPAOCurves(c) } }
        if env["STEER_YPAO"] == "1" { pasteSettings(st); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
          e.load(URL(fileURLWithPath: li.split(separator: "\n").map(String.init).first ?? ""))
          DispatchQueue.main.asyncAfter(deadline: .now() + 6) { e.virtualYPAO { lv, sdb, cv in for (i, c) in cv.enumerated() { print("EQ", SPK[i], c.map { String(format: "%+.1f", $0) }.joined(separator: " ")) }; print("YPAO", lv.map { String(format: "%+.1f", $0) }.joined(separator: " "), "sub", sdb.map { String(format: "%+.1f", $0) } ?? "-"); fflush(stdout); exit(0) } } }; return }   // test renders at the room's own level (speaker-by-speaker checks)
        pasteSettings(st)
        if let lt = env["STEER_LIVETEST"] { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { e.liveTest(lt, out); exit(0) }; return }
        let files = li.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        DispatchQueue.global().async {
          Thread.sleep(forTimeInterval: 1.5)
          for f in files {
            var v0 = 0; DispatchQueue.main.sync { v0 = e.managedVersion; e.load(URL(fileURLWithPath: f)) }; print("loading", f, v0); fflush(stdout)
            while true { var v = 0; DispatchQueue.main.sync { v = e.managedVersion }; if v > v0 { break }; Thread.sleep(forTimeInterval: 0.2) }
            while true { var busy = true; DispatchQueue.main.sync { busy = e.eqOn && (e.eqBusy || e.eqFeed.count != NS) }; if !busy { break }; Thread.sleep(forTimeInterval: 0.2) }
            Thread.sleep(forTimeInterval: 0.5)
            let name = URL(fileURLWithPath: f).deletingPathExtension().lastPathComponent
            let sem = DispatchSemaphore(value: 0)
            let dst = URL(fileURLWithPath: out).appendingPathComponent(name + ".wav")
            if env["STEER_APPLE"] == "1" { DispatchQueue.main.sync { e.renderApple(to: dst) { m in print(m); fflush(stdout); sem.signal() } } }
            else { DispatchQueue.main.sync { e.renderFile(to: dst) { m in print(m); fflush(stdout); sem.signal() } } }
            sem.wait() }
          exit(0) } } }
    /* ★★ 12-27 VIBESURROUND'S SETTINGS (Stuart: "it simply lives in the menubar then you open the settings and the full steer settings appears"): opened by the
     *  menu bar app with --tune: live at once; closing the window sends the room and hands the sound back. */
    .onReceive(tick) { _ in let pl = v.playing; if pl != playing { playing = pl }; if !opened.isEmpty { let c = roomKey() != opened; if c != changed { changed = c } } }
    .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { opened = roomKey() }; if TUNING { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if ProcessInfo.processInfo.environment["STEER_LIVEFAKE"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { NSApp.windows.first { $0.styleMask.contains(.titled) && !($0 is NSPanel) }?.close() }; return }   // test: close itself
      if !Live.shared.on { Live.shared.start(e, settingsText) } } } }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { n in guard TUNING, let w = n.object as? NSWindow, w.styleMask.contains(.titled), !(w is NSPanel) else { return }
      sendRoom()
      Live.shared.stop(); DispatchQueue.main.async { NSApp.terminate(nil) } }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in if TUNING && (Live.shared.on || Live.shared.onCall) { sendRoom(); Live.shared.stop() } }
    .onAppear { if let o = ProcessInfo.processInfo.environment["STEER_ROOMOUT"], o.hasSuffix(".vibesurround") { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if let f = e.roomFile(settingsText()) { try? f.write(URL(fileURLWithPath: o)); print("room ok", f.up.count, f.sur.lv, f.vol, f.bass) } else { print("no room") }; exit(0) } } }
    .onAppear { if let o = ProcessInfo.processInfo.environment["STEER_ROOMOUT"], !o.hasSuffix(".vibesurround") { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { print(settingsText()); e.roomOut(o); exit(0) } } }
    .onAppear { if ProcessInfo.processInfo.environment["STEER_POKE"] != nil { let q: [(String, () -> Void)] = [("tail on +0", { tailOn = true; tailDB = 0 }), ("tail +10", { tailDB = 10 }), ("decay by hand 0.5 s", { autoRT = false; rt60 = 0.5 }), ("reflections -20", { reflDB = -20 }), ("width 7", { W = 7 }), ("depth 7", { D = 7 }), ("side walls -15", { absDB[0] = -15 }), ("Rs +6", { gainDB[4] = 6 }), ("sub -10", { subDB = -10 }), ("room off", { roomOn = false }), ("end", {})]
      for (i, x) in q.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 4 + 1.6 * Double(i)) { print("→", x.0); fflush(stdout); x.1() } } } }
    .onAppear { if let o = ProcessInfo.processInfo.environment["STEER_LOUNGE"] { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { e.loungeRoom { f, dry in if let f { try? dry?.write(URL(fileURLWithPath: o + ".dry")); try? f.write(URL(fileURLWithPath: o)); print("lounge ok") } else { print("no lounge") }; exit(0) } } } }
    .onAppear { if SNAP != nil, ProcessInfo.processInfo.environment["STEER_TRY"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { tryAll() } } else if let o = SNAP, ProcessInfo.processInfo.environment["STEER_HOLD"] == nil { DispatchQueue.main.async { for w in NSApp.windows { w.setFrame(NSRect(x: -9000, y: -9000, width: ProcessInfo.processInfo.environment["STEER_BIG"] != nil ? 1512 : 1040, height: ProcessInfo.processInfo.environment["STEER_BIG"] != nil ? 940 : ProcessInfo.processInfo.environment["STEER_SMALL"] != nil ? 768 : 1750), display: false) } }
      for k in 0..<4 { DispatchQueue.main.asyncAfter(deadline: .now() + 2 + 1.5 * Double(k)) { tab = k; if k == 3, let r = rooms.first { cur = r; W = 5.8; pos[3].x = -3; pattern = 1; tab = 0; note = "Room Optimiser: levels, EQ and time delays set"; undo = (settingsText(), nil, e.headName, v.sliders(), "Undo Room Optimiser") }; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if let h = NSApp.windows.first(where: { $0.styleMask.contains(.titled) })?.contentView, let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: o + "-\(k).png")); print("picture", k, h.bounds.size, "place", place ?? -1) }; if k == 3 { exit(0) } } } } } }
    .onAppear { if ProcessInfo.processInfo.environment["STEER_YPAOTWICE"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { let t0 = Date(); for k in 0..<2 { e.virtualYPAO { lv, sdb, _ in
      print("YPAO", k, String(format: "%.1f s", Date().timeIntervalSince(t0)), lv, sdb ?? -99, "paused", e.paused, "busy", e.ypaoBusy); fflush(stdout) } } } } }
  }
  var body: some View { started
    .onChange(of: pos) { _ in push() }.onChange(of: gainDB) { _ in push() }.onChange(of: delayMS) { _ in push() }
    .onChange(of: mode) { _ in push() }.onChange(of: subDB) { _ in push() }.onChange(of: subOn) { v in push(); e.manage(on: v, fc: Double(xover)) }
    .onChange(of: trimO) { _ in push() }.onChange(of: trimA) { _ in push() }.onChange(of: roomOn) { _ in push() }
    .onChange(of: W) { _ in push() }.onChange(of: D) { _ in push() }.onChange(of: H) { _ in push() }.onChange(of: reflDB) { _ in push() }.onChange(of: cReflOwn) { _ in push() }.onChange(of: cReflDB) { _ in push() }.onChange(of: aimAuto) { _ in push() }.onChange(of: aimDown) { _ in push() }.onChange(of: aimAcross) { _ in push() }.onChange(of: pattern) { _ in push() }.onChange(of: beam) { _ in push() }.onChange(of: tailOn) { _ in push() }.onChange(of: tailDB) { _ in push() }.onChange(of: rt60) { _ in push() }.onChange(of: absDB) { _ in push() }.onChange(of: autoRT) { _ in push() }.onChange(of: calibrated) { _ in push() }.onChange(of: speakerEQ) { _ in push() }.onChange(of: toneCal) { _ in e.toneExHeights = toneCal && toneExH; push(); e.manage(on: e.managed, fc: e.xoverHz) }.onChange(of: toneExH) { _ in e.toneExHeights = toneCal && toneExH; push(); e.manage(on: e.managed, fc: e.xoverHz) }.onChange(of: toneTop) { _ in e.setTone(keepTop: toneTop, airDb: Double(toneAir)) }.onChange(of: earY) { _ in push() }.onChange(of: seatLeft) { _ in push() }.onChange(of: seatBack) { _ in push() }
    .onChange(of: centreSmall) { v in e.centreSmall = v; e.centreHz = Double(centreHz); e.manage(on: subOn, fc: Double(xover)); note = "" }
    .onChange(of: e.loads) { _ in
      if e.fileHasCentre && autoCentre { if centreChoice == nil { centreChoice = centreOn }; if !centreOn { centreOn = true } }
      else if let c = centreChoice { centreChoice = nil; centreOn = c } }
    // ★ 12-27 live input carries a real centre channel: its speaker on while it plays, his choice back after (as for a 5.1 file)
    .onReceive(Live.shared.$on.removeDuplicates().dropFirst()) { v in
      if v { if autoCentre { if centreChoice == nil { centreChoice = centreOn }; centreOn = true } } else if let c = centreChoice { centreChoice = nil; centreOn = c } }
    .onChange(of: centreOn) { v in e.centreOff = !v; e.manage(on: subOn, fc: Double(xover)) }
    .onChange(of: aBlend) { _ in push() }.onChange(of: aPreset) { v in e.applePreset(v) }
  }
}

let SNAP = ProcessInfo.processInfo.environment["STEER_SNAP"]   // test: pictures of the four groups, off the screen, no sound card touched
let TUNING = CommandLine.arguments.contains("--tune")
@main struct SteerApp: App {
  init() {
    UserDefaults.standard.register(defaults: ContentView.tuned)   // ★ 12-29 his tuning is the default: before anything reads a setting (the layout and the head are read once)
    UserDefaults.standard.set(true, forKey: "ApplePersistenceIgnoreState")   // ★ 12-25 a window macOS remembered as closed never came back (batch renders hung with no window)
    // ★ 12-25 a batch render is invisible: no Dock icon, never takes focus (Stuart clicked a test window's buttons by accident)
    if Bundle.main.bundlePath.hasSuffix(".app") { let i = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath); i.size = NSSize(width: 512, height: 512); NSApplication.shared.applicationIconImage = i }   // ★ 12-29 the Dock kept an old icon through its own restart: hand it ours (it comes at 32 points: ask for 512, or the Dock blows up the small one)
    NSApplication.shared.setActivationPolicy(ProcessInfo.processInfo.environment["STEER_SETTINGS"] == nil && ProcessInfo.processInfo.environment["STEER_ROOMOUT"] == nil && SNAP == nil ? .regular : .prohibited); if ProcessInfo.processInfo.environment["STEER_SETTINGS"] == nil && ProcessInfo.processInfo.environment["STEER_ROOMOUT"] == nil && SNAP == nil { NSApplication.shared.activate(ignoringOtherApps: true) } }
  // ★ 12-25 (Stuart: "it reset when i changed songs too"): a WindowGroup opens a SECOND window — a fresh view — for a file
  //   sent from outside; handlesExternalEvents sends it to the open one instead. (A `Window` scene was tried: closed once,
  //   it did not come back at the next launch — Steer ran with no window.) Settings are saved anyway (saveIfChanged).
  var body: some Scene { WindowGroup("VibeSurround Settings") { ContentView().handlesExternalEvents(preferring: ["*"], allowing: ["*"]) }.handlesExternalEvents(matching: ["*"]).defaultSize(width: 1040, height: 800) }
}
