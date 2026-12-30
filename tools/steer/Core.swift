/* ★★★ 12-27 LIVE INPUT (Stuart: "add the live input to steer make it a virtual soundcard") — the Mac plays into "Steer Surround" (our own
 * 12-channel device, 7.1.4), Steer takes the channels, plays them through the room as it is set, and out to the headphones.
 *   device IO (its clock) → 512-sample blocks → one 4096-tap filter per channel and ear (bake2 + the sub, all in) → ring
 *   → the headphones' IO (THEIR clock): a sinc resampler steered by how full the ring is, so the two clocks never drift apart.
 * Real channels only: no upmix, no height scramble. A stereo song = the front pair. */
import Foundation
import AppKit
import AVFoundation
import CoreAudio
import Accelerate

/** ★ 12-28 the card is called VibeSurround (Stuart, the Mac's Sound menu: "do need to call that VibeSurround"); its hidden id keeps the old name, so macOS and both apps still know it */
let CARD_NAME = "VibeSurround"
let LIVE_UID = "SteerSurround_UID", LNF = 4096, LCH = 12
/** ★★ 12-28 GAME MODE (Stuart: "question is how do we reduce the latency" · "yeah game mode seems to be a good idea"): 128 samples at a time and a short queue instead of
 *  512 and 48 ms. Set ONLY with no engine running (VibeSurround.setGame): every buffer is made to its size. 512 = bit for bit the sound he chose. */
var LB = 512; var GAME: Bool { LB < 512 }; var BK: Int { 512 / LB }; var LG: vDSP_Length { GAME ? 8 : 10 }   // BK: blocks in 10.7 ms; LG: the transform, 2 blocks long
let LIVE_NAMES = ["L", "R", "C", "LFE", "Ls", "Rs", "Lb", "Rb", "Ltf", "Rtf", "Ltr", "Rtr"]

// ── CoreAudio, the few calls needed
enum CA {
  static func addr(_ s: AudioObjectPropertySelector, _ sc: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: sc, mElement: kAudioObjectPropertyElementMain) }
  static func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ v: T, _ sc: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
    var a = addr(s, sc), x = v, n = UInt32(MemoryLayout<T>.size); return withUnsafeMutablePointer(to: &x) { AudioObjectGetPropertyData(o, &a, 0, nil, &n, $0) } == noErr ? x : nil }
  @discardableResult static func set<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ v: T, _ sc: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
    var a = addr(s, sc), x = v; return withUnsafePointer(to: &x) { AudioObjectSetPropertyData(o, &a, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr }
  static func str(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String { var a = addr(s), n = UInt32(MemoryLayout<CFString?>.size); var r: Unmanaged<CFString>?
    return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &r) == noErr ? (r?.takeRetainedValue() as String? ?? "") : "" }
  static func all() -> [AudioObjectID] { var a = addr(kAudioHardwarePropertyDevices), n: UInt32 = 0; let sys = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr else { return [] }
    var v = [AudioObjectID](repeating: 0, count: Int(n) / 4); return AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &v) == noErr ? v : [] }
  static func channels(_ o: AudioObjectID, _ sc: AudioObjectPropertyScope) -> Int { var a = addr(kAudioDevicePropertyStreamConfiguration, sc), n: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(o, &a, 0, nil, &n) == noErr, n > 0 else { return 0 }
    let p = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16); defer { p.deallocate() }
    guard AudioObjectGetPropertyData(o, &a, 0, nil, &n, p) == noErr else { return 0 }
    return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) } }
  static func settable(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ sc: AudioObjectPropertyScope) -> Bool { var a = addr(s, sc), b = DarwinBoolean(false); return AudioObjectIsPropertySettable(o, &a, &b) == noErr && b.boolValue }
  /** ★★ 12-27 HOW LATE THE CARD SAYS IT IS (Stuart: "the audio sync is out on vibesurround"): macOS refuses a set of the latency itself, so nothing was ever told.
   *  Card 1.2 takes it as text and changes it the way macOS allows (a short break in the sound, so: before it starts, or in a quiet moment). */
  static func canTell(_ o: AudioObjectID) -> Bool { var a = addr(0x534C_6174, kAudioObjectPropertyScopeGlobal); return o != 0 && AudioObjectHasProperty(o, &a) }   // 'SLat'
  static func tell(_ o: AudioObjectID, _ frames: Double) -> Bool { var a = addr(0x534C_6174, kAudioObjectPropertyScopeGlobal); guard AudioObjectHasProperty(o, &a) else { return false }
    var v = "\(Int(max(0, min(96000, frames))))" as CFString; return AudioObjectSetPropertyData(o, &a, 0, nil, UInt32(MemoryLayout<CFString>.size), &v) == noErr }
  /** ★★ 12-28 CARD 1.4 LEAVES THE SOUND WHOLE while this process lives ('SWhl'): its volume is only a control then. Off by itself when the process ends. */
  static func canWhole(_ o: AudioObjectID) -> Bool { var a = addr(0x5357_686C); return o != 0 && AudioObjectHasProperty(o, &a) }
  static func isWhole(_ o: AudioObjectID) -> Bool { canWhole(o) && str(o, 0x5357_686C) == "\(getpid())" }
  @discardableResult static func whole(_ o: AudioObjectID, _ on: Bool) -> Bool { guard canWhole(o) else { return false }; var a = addr(0x5357_686C), v = "\(on ? getpid() : -getpid())" as CFString
    return AudioObjectSetPropertyData(o, &a, 0, nil, UInt32(MemoryLayout<CFString>.size), &v) == noErr && isWhole(o) == on }
  /** ★ 12-30 the card's one stream, and whether a player has set it to undecoded Dolby */
  static func stream(_ o: AudioObjectID) -> AudioObjectID { get(o, kAudioDevicePropertyStreams, AudioObjectID(0), kAudioObjectPropertyScopeOutput) ?? 0 }
  /** card 3.0 takes undecoded Dolby: Apple's own name for DD+ with Atmos is among its formats */
  static func canRaw(_ o: AudioObjectID) -> Bool { let s = stream(o); guard s != 0 else { return false }; var a = addr(kAudioStreamPropertyAvailablePhysicalFormats), n = UInt32(0); guard AudioObjectGetPropertyDataSize(s, &a, 0, nil, &n) == noErr, n > 0 else { return false }
    var v = [AudioStreamRangedDescription](repeating: AudioStreamRangedDescription(), count: Int(n) / MemoryLayout<AudioStreamRangedDescription>.stride); return AudioObjectGetPropertyData(s, &a, 0, nil, &n, &v) == noErr && v.contains { $0.mFormat.mFormatID == 0x6363_2B33 } }   // 'cc+3'
  static func isRaw(_ o: AudioObjectID) -> Bool { let s = stream(o); guard s != 0, let f = get(s, kAudioStreamPropertyPhysicalFormat, AudioStreamBasicDescription()) else { return false }; return f.mFormatID != kAudioFormatLinearPCM && f.mFormatID != 0 }
  static func unRaw(_ o: AudioObjectID) -> Bool { set(stream(o), kAudioStreamPropertyPhysicalFormat, AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: 9, mBytesPerPacket: 48, mFramesPerPacket: 1, mBytesPerFrame: 48, mChannelsPerFrame: 12, mBitsPerChannel: 32, mReserved: 0)) }
  /** our own cards are never headphones (12-30: a test card was taken for them, and the sound went nowhere) */
  static func isOurs(_ o: AudioObjectID) -> Bool { [LIVE_UID, "SteerSurround_UID", "VibeReceiverTest_UID"].contains(uid(o)) }
  /** Bluetooth or the headphone socket; the Mac's own speakers */
  static func isHeadphones(_ o: AudioObjectID) -> Bool { guard o != 0, !isOurs(o), channels(o, kAudioObjectPropertyScopeOutput) > 0 else { return false }
    let t = get(o, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0; if t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE { return true }
    return t == kAudioDeviceTransportTypeBuiltIn && (get(o, kAudioDevicePropertyDataSource, UInt32(0), kAudioObjectPropertyScopeOutput) ?? 0) == 0x6864_706e }   // 'hdpn'
  /* ★★★ 12-29 OFF = OUT OF THE SOUND MENU (Stuart: "the master off/on should hide it from the MacOS audio menu"): macOS's own way for a card to come and go is its box: given up, the
   *  device leaves every list; taken, it is back. The card remembers it. The box itself is always there, so "installed" is asked of the box, never of the device. */
  static func box() -> AudioObjectID? { var a = addr(kAudioHardwarePropertyBoxList), n: UInt32 = 0; let sys = AudioObjectID(kAudioObjectSystemObject); guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr, n > 0 else { return nil }
    var v = [AudioObjectID](repeating: 0, count: Int(n) / 4); guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &v) == noErr else { return nil }; return v.prefix(Int(n) / 4).first { str($0, kAudioBoxPropertyBoxUID) == LIVE_UID } }
  static var installed: Bool { find(LIVE_UID) != nil || box() != nil }
  @discardableResult static func show(_ v: Bool) -> Bool { guard let b = box() else { return false }; if get(b, kAudioBoxPropertyAcquired, UInt32(0)) == (v ? 1 : 0) { return true }; return set(b, kAudioBoxPropertyAcquired, UInt32(v ? 1 : 0)) }
  static func speakers() -> AudioObjectID? { all().first { channels($0, kAudioObjectPropertyScopeOutput) > 0 && !isHeadphones($0) && get($0, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn } }
  /** ★ 12-28 LEAVING: macOS falls back to whatever was chosen last, and that was our card, over the speakers: headphones pulled out later = silence. So the speakers
   *  are chosen for a moment (muted), then the headphones: the card is third. */
  static func leave(to o: AudioObjectID) { if let s = speakers(), s != o { let sc = kAudioObjectPropertyScopeOutput, m = get(s, kAudioDevicePropertyMute, UInt32(1), sc) ?? 1, can = settable(s, kAudioDevicePropertyMute, sc)
      if m == 0 && can { set(s, kAudioDevicePropertyMute, UInt32(1), sc) }; if m != 0 || can { defOut = s; Thread.sleep(forTimeInterval: 0.15) }; defOut = o; Thread.sleep(forTimeInterval: 0.1); if m == 0 && can { set(s, kAudioDevicePropertyMute, UInt32(0), sc) } } else { defOut = o } }
  static func alive(_ o: AudioObjectID) -> Bool { o != 0 && all().contains(o) && (get(o, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) ?? 0) != 0 }
  /** ★ 12-27 ONE BUTTON, ONE PASSWORD (Stuart: "well this is a usability nightmare"): no installer window, nothing for Gatekeeper to refuse */
  static var cardPkg: URL? { let b = Bundle.main.bundleURL, f = "VibeSurround sound card.pkg"; return [b.appendingPathComponent("Contents/Resources/" + f), b.deletingLastPathComponent().appendingPathComponent(f)].first { FileManager.default.fileExists(atPath: $0.path) } }
  /** the card's file is there but macOS has not loaded it: the Mac needs its restart */
  static var waiting: Bool { !installed && FileManager.default.fileExists(atPath: "/Library/Audio/Plug-Ins/HAL/SteerSurround.driver") }
  /** the headphones' own part of that: Bluetooth's radio and buffers, or next to nothing on a wire. What the system adds for our own turn (the buffer) counts as ours */
  static func own(_ o: AudioObjectID) -> UInt32 { let b = get(o, kAudioDevicePropertyBufferFrameSize, UInt32(0)) ?? 512, l = late(o); return l > b ? l - b : 0 }
  static func link(_ o: AudioObjectID) -> String { switch get(o, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0 { case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"; case kAudioDeviceTransportTypeUSB: return "USB"; case kAudioDeviceTransportTypeAirPlay: return "AirPlay"; case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "HDMI"; default: return "headphones" } }
  /** how late an output says it is heard, in its own frames */
  static func late(_ o: AudioObjectID) -> UInt32 { let sc = kAudioObjectPropertyScopeOutput; var a = addr(kAudioDevicePropertyStreams, sc), st = AudioObjectID(0), n = UInt32(4)
    let ok = AudioObjectGetPropertyData(o, &a, 0, nil, &n, &st) == noErr && st != 0
    return (get(o, kAudioDevicePropertyLatency, UInt32(0), sc) ?? 0) + (get(o, kAudioDevicePropertySafetyOffset, UInt32(0), sc) ?? 0) + (ok ? get(st, kAudioStreamPropertyLatency, UInt32(0)) ?? 0 : 0) + (get(o, kAudioDevicePropertyBufferFrameSize, UInt32(0)) ?? 512) }
  static func uid(_ o: AudioObjectID) -> String { str(o, kAudioDevicePropertyDeviceUID) }
  static func name(_ o: AudioObjectID) -> String { str(o, kAudioObjectPropertyName) }
  static func find(_ u: String) -> AudioObjectID? { all().first { uid($0) == u } }
  static var defOut: AudioObjectID { get { get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) ?? 0 }
    set { set(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, newValue) } }
  static func rate(_ o: AudioObjectID) -> Double { get(o, kAudioDevicePropertyNominalSampleRate, Double(0)) ?? 0 }
}

/** ★ 12-27 THE ROOM TAIL, LIVE (Stuart, slider at +10: "none of the adjustments … are taking effect when its live" · "I wanted to see what the room tail does"):
 *  Steer's own 8-line network (setupTail/tail) fed by every speaker, behind the same tone filter as the fronts; it had been left out of the live path. */
struct TailSet: Codable { var ex: [Float], hp: [Double], len: [Int], fb: [Float], pre: Int, g: Float, gain: [Float] }   // gain: per device channel, the filters' trim inside
final class LiveTail { static let XN = 4096
  private let x = buf(LiveTail.XN + LB), y = buf(LB), d = buf(8 * 8192), pre = buf(4096), lp = buf(8), o = buf(8); private var pos = 0, pp = 0, g: Float = 0, hp: (Float, Float, Float) = (0, 0, 0), bq = (0.0, 0.0, 0.0, 0.0, 0.0, 0.0)   // bq: the crossover's high-pass, twice
  let out = buf(2 * LB); private var idle = true
  deinit { for p in [x, y, d, pre, lp, o, out] { p.deallocate() } }
  /** the block's twelve channels (stride n) → out, both ears; false = nothing to add */
  func block(_ h: UnsafePointer<Float>, _ n: Int, _ t: TailSet?) -> Bool { let to = t?.g ?? 0; if to == 0 && g == 0 { if !idle { memset(d, 0, 8 * 8192 * 4); memset(pre, 0, 4096 * 4); memset(x, 0, (Self.XN + LB) * 4); idle = true }; return false }
    guard let t else { g = 0; return false }; idle = false
    let q = x + Self.XN; memset(q, 0, LB * 4); for c in 0..<t.gain.count where t.gain[c] != 0 { var k = t.gain[c]; vDSP_vsma(h + c * n, 1, &k, q, 1, q, 1, vDSP_Length(LB)) }
    let L = t.ex.count; t.ex.withUnsafeBufferPointer { vDSP_conv(q - (L - 1), 1, $0.baseAddress! + L - 1, -1, y, 1, vDSP_Length(LB), vDSP_Length(L)) }
    memmove(x, x + LB, Self.XN * 4)
    if t.hp.count == 4 { let b0 = t.hp[0], b1 = t.hp[1], a1 = t.hp[2], a2 = t.hp[3]
      for i in 0..<LB { let v = Double(y[i]), p = b0 * v + b1 * bq.0 + b0 * bq.1 - a1 * bq.2 - a2 * bq.3, z = b0 * p + b1 * bq.2 + b0 * bq.3 - a1 * bq.4 - a2 * bq.5; bq = (v, bq.0, p, bq.2, z, bq.4); y[i] = Float(z) } }
    let a: Float = 0.9806
    t.len.withUnsafeBufferPointer { ln in t.fb.withUnsafeBufferPointer { fb in
      for i in 0..<LB { let v = y[i], y1 = a * (hp.1 + v - hp.0), y2 = a * (hp.2 + y1 - hp.1); hp = (v, y1, y2)
        pre[pp] = y2; let xin = pre[(pp - t.pre + 4096) & 4095]; pp = (pp + 1) & 4095
        var sum: Float = 0, l: Float = 0, rr: Float = 0
        for j in 0..<8 { let w = d[j * 8192 + ((pos - ln[j] + 8192) & 8191)]; o[j] = w; sum += w }
        for j in 0..<8 { lp[j] += 0.55 * ((o[j] - 0.25 * sum) * fb[j] - lp[j]); d[j * 8192 + pos] = lp[j] + xin; l += j & 1 == 0 ? o[j] : -o[j]; rr += j & 2 == 0 ? o[j] : -o[j] }
        pos = (pos + 1) & 8191; let gg = g + (to - g) * Float(i) / Float(LB); out[i] = l * gg; out[LB + i] = rr * gg } } }
    g = to; return true } }
/** the room as one filter per channel and ear, in 8 partitions of 512 */
final class LiveSpectra { static var keep: [[Float]]?; var tail: TailSet?, lv = [Float](repeating: 1, count: LCH)   // lv: each speaker's level, for the meters
  static var P: Int { LNF / LB }; static var N: Int { 2 * LB }; private(set) var cut = 0; static let fs = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))!
  let n: Int   // 12 channels, or 18 with the speakers between (Solid.swift)
  let r = UnsafeMutablePointer<Float>.allocate(capacity: TCH * 2 * LNF), i = UnsafeMutablePointer<Float>.allocate(capacity: TCH * 2 * LNF)
  /** the time every speaker's sound takes to cross the room (~7 ms) is the same wait for all: a game does not need it */
  private static func lead(_ f: [[Float]]) -> Int { let pk = f.map { $0.map(abs).max() ?? 0 }.max() ?? 0; return max(0, (f.compactMap { $0.firstIndex { abs($0) > 0.0005 * pk } }.min() ?? 0) - 4) }
  init(_ g: [[Float]]) { let c = GAME ? Self.lead(g) : 0, f = c > 0 ? g.map { Array($0[c...]) + [Float](repeating: 0, count: c) } : g; cut = c; n = f.count / 2; let P = Self.P, N = Self.N; var t = [Float](repeating: 0, count: N)
    for h in 0..<n * 2 { for p in 0..<P { for k in 0..<N { t[k] = k < LB ? f[h][p * LB + k] / Float(4 * N) : 0 }
      var z = DSPSplitComplex(realp: r + (h * P + p) * LB, imagp: i + (h * P + p) * LB)
      t.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &z, 1, vDSP_Length(LB)) }
      vDSP_fft_zrip(Self.fs, &z, 1, LG, FFTDirection(kFFTDirection_Forward)) } } }
  deinit { r.deallocate(); i.deallocate() }
  /** ★★★ 12-27 CLEAR (Stuart, Atmos v Apple: "ours also needs the full +8 to sound as clean as apples" — Highs at 8, bass at 0): our render against Apple's own of
   *  three Atmos demos was −4…−6 dB at 2.8–5.6 kHz and −4 above 11 kHz, level at 8 kHz; the +8 shelf filled the hole and overshot 8 kHz by 6–9 dB. This is the
   *  measured difference, so Highs 0 = Apple's tone. Real surround only: stereo music was voiced by ear. */
  static func clear(_ x: [Float]) -> [Float] { bell(shelf(bell(x, 3436, 5.69, 1.49), 6000, 4.23, high: true), 8000, -3.55, 3) }
  /** ★★ 12-27 THE STEREO UPMIX'S TOP (Stuart: "the 7.1.4 upmix seems a bit muffled at the top end"): against the stereo it came from, five pieces of music: −2…−4 dB at 2–4 kHz, −3.5 at the very top */
  static func clearUp(_ x: [Float]) -> [Float] { ProcessInfo.processInfo.environment["VS_OLDUP"] != nil ? x : shelf(bell(x, 2750, 3.2, 1.3), 12500, 2.5, high: true) }
  /** ★★ 12-28 NATURAL VOICES (Stuart, YouTube through the upmix: "the voices seem a bit thin and its grating"; "centre on voices sound better but thin centre off and its wider
   *  but still thin"): what both sides share comes out of the centre's filter, folded or not, and that stood +6…8 dB at 2–3 kHz and −2 at 1 kHz. Evened out from 200 Hz to 12 kHz
   *  in thirds of an octave, level at 400–1250 Hz kept, minimum phase. ONLY the centre's two filters (4, 5); `plain` = the same two before his own Bass and Highs. */
  /** ★★★ 12-28 LESS ROOM ON THE MIDDLE (Stuart: "how do we stop mono voices reverbing into the height?"): mono sends the heights NOTHING (measured); it was the middle's own
   *  bounces off ceiling, floor and walls, −9.7 dB under the voice. `room` = how much of them stays (1 = all), above the bass, from 2.3 ms after the direct sound. */
  static func dryer(_ x: [Float], _ room: Float) -> [Float] { let lo = low(x), pk = x.map(abs).max() ?? 0, on = x.firstIndex { abs($0) > 0.25 * pk } ?? 0; return (0..<x.count).map { i in lo[i] + (x[i] - lo[i]) * (1 - (1 - room) * min(1, max(0, Float(i - on - 90) / 24))) } }
  static func voice(_ f0: [[Float]], _ p0: [[Float]], room: Double, even: Bool = true) -> [[Float]] { guard f0.count > 5, p0.count == 2, even || room < 1 else { return f0 }; var f = f0, plain = p0; /* even false: drier, the tone as it was */ if room < 1 { for q in 4...5 { f[q] = dryer(f[q], Float(room)); plain[q - 4] = dryer(plain[q - 4], Float(room)) } }
    let n = LNF, h = n / 2, S = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .FORWARD)!, I = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .INVERSE)!; defer { vDSP_DFT_DestroySetup(S); vDSP_DFT_DestroySetup(I) }
    let zero = [Float](repeating: 0, count: n); func ft(_ d: OpaquePointer, _ a: [Float], _ b: [Float]) -> ([Float], [Float]) { var x = zero, y = zero; vDSP_DFT_Execute(d, a, b, &x, &y); return (x, y) }
    func thirds(_ y: [[Float]]) -> [Float] { var p = [Float](repeating: 0, count: h + 2); for x in y { let (a, b) = ft(S, x, zero); for k in 0...h { p[k + 1] += a[k] * a[k] + b[k] * b[k] } }; for k in 1...h + 1 { p[k] += p[k - 1] }
      return (0...h).map { k -> Float in let lo = Int(Float(k) * 0.891), hi = min(h, Int(Float(k) * 1.122) + 1); return 0.5 * log((p[hi + 1] - p[lo]) / Float(hi + 1 - lo) + 1e-20) } }
    var e = thirds(plain); if !even { e = zip(e, thirds(p0)).map { $0 - $1 } }
    let hz = 48000 / Float(n), b0 = Int(400 / hz), b1 = Int(1250 / hz), mid = even ? e[b0...b1].reduce(0, +) / Float(b1 - b0 + 1) : 0
    var g = (0...h).map { k -> Float in let F = Float(k) * hz, w = min(1, max(0, (F - 140) / 100)) * min(1, max(0, (15000 - F) / 3000)); return max(-1.15, min(0.7, mid - e[k])) * w }
    g += (1..<h).reversed().map { g[$0] }; var c = ft(I, g, zero).0.map { $0 / Float(n) }; for i in 1..<h { c[i] *= 2 }; for i in h + 1..<n { c[i] = 0 }
    let (lr, li) = ft(S, c, zero); var o = f; for q in 4...5 { let (a, b) = ft(S, f[q], zero); var u = zero, v = zero; for k in 0..<n { let m = exp(lr[k]), cs = m * cos(li[k]), sn = m * sin(li[k]); u[k] = a[k] * cs - b[k] * sn; v[k] = a[k] * sn + b[k] * cs }; o[q] = ft(I, u, v).0.map { $0 / Float(n) } }; return o }
  /** ★★ 12-29 2.0.7 THE CENTRE AS FORWARD AS THE REST (Stuart, Wu-Tang in Atmos, ODB walking across the front: "there is a dip as he walks through the centre"): evened by Natural voices, the centre speaker stood
   *  5.5 dB under left and right at 2.5–5 kHz and 2 dB under them in all; in Apple's own mixer 0.9 and 0.3. Real surround only, after `voice`: still even, no room on it ("infinitely better" on films). */
  static func forward(_ f: [[Float]]) -> [[Float]] { guard f.count > 5, ProcessInfo.processInfo.environment["VS_NOMID"] == nil else { return f }; var o = f; for q in 4...5 { o[q] = bell(bell(f[q], 185, 1.5, 1.2), 3400, 2.8, 0.8).map { $0 * 1.19 } }   // ✗ 2.0.9 had 4 dB here for a fuller centre: the midbass fill does that ("Fullness on wide sounds only" off), and both together were 5…7 dB
    /* ★★ 12-29 THE BODY OF A VOICE WITHOUT THE CENTRE (Glamorous in Atmos: "a bit thin in her vocal line … she isnt using the centre channel either"): a sound alike in left and right stood 2–4 dB under Apple's mixer
     *  at 350–900 Hz, its top was right. So the sum of the two gets that back, fixed, in the filters: what differs between them, which is where each sound stands, is as it was. ✗ 2.0.5 played it from the centre: "very
     *  recessed", and it folded Glamorous's TWO voices, one just left and one just right, into one. ✗ 2.0.6–7 lifted it only while the two were alike: on dialogue it moved 3 dB in 50 ms ("Emma Stones voice … I heard it
     *  pumping, plus there is a gravelly tone to it"). NOTHING HERE MAY FOLLOW THE SOUND. */
    for e in 0..<2 { let m = zip(f[e], f[2 + e]).map { 0.5 * ($0 + $1) }, y = bell(m, 580, 3.2, 0.75); for i in 0..<m.count { let d = y[i] - m[i]; o[e][i] += d; o[2 + e][i] += d } }
    return shared(o) }
  /** ★★ 12-29 2.0.13 A VOICE BETWEEN LEFT AND RIGHT, FILLED IN (Stuart, Gin and Juice in Atmos: "a weird recessed hollow sound on Snoops Vocals and the snare drum that seems anchored with him … a straght line from fronts to head"):
   *  the two alike lost 6 dB at 800 and 1130 Hz to the room's own bounces (the centre is evened by `voice`, this never was) and stood 4 dB under the centre speaker (Apple's mixer 0.4). The sum of the two is raised where it
   *  falls under the line from 450 Hz to 2 kHz, 5 dB at most and never lowered, and 1 dB in all above the bass. From the room itself, FIXED; what differs between left and right is as it was. */
  static func shared(_ f: [[Float]]) -> [[Float]] {
    let n = LNF, h = n / 2, S = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .FORWARD)!, I = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .INVERSE)!; defer { vDSP_DFT_DestroySetup(S); vDSP_DFT_DestroySetup(I) }
    let zero = [Float](repeating: 0, count: n), hz = 48000 / Float(n); func ft(_ d: OpaquePointer, _ a: [Float], _ b: [Float]) -> ([Float], [Float]) { var x = zero, y = zero; vDSP_DFT_Execute(d, a, b, &x, &y); return (x, y) }
    let m = (0..<2).map { e in zip(f[e], f[2 + e]).map { 0.5 * ($0 + $1) } }, F = m.map { ft(S, $0, zero) }
    var p = [Float](repeating: 0, count: h + 2); for k in 0...h { p[k + 1] = p[k] + F.map { $0.0[k] * $0.0[k] + $0.1[k] * $0.1[k] }.reduce(0, +) }
    let e = (0...h).map { k -> Float in let lo = Int(Float(k) * 0.93), hi = min(h, Int(Float(k) * 1.075) + 1); return 4.342945 * log((p[hi + 1] - p[lo]) / Float(hi + 1 - lo) + 1e-20) }
    func mean(_ a: Float, _ b: Float) -> Float { let r = e[Int(a / hz)...Int(b / hz)]; return r.reduce(0, +) / Float(r.count) }
    let a = mean(380, 520), z = mean(1750, 2250), up = { (x: Float) in min(1, max(0, x)) }
    var g = (0...h).map { k -> Float in let q = Float(k) * hz, t = a + (z - a) * up(log2(max(q, 1) / 450) / log2(2000 / 450)); return (min(5, max(0, t - e[k])) * up((q - 520) / 120) * up((1900 - q) / 300) + up((q - 120) / 130)) * 0.1151293 }
    g += (1..<h).reversed().map { g[$0] }; var c = ft(I, g, zero).0.map { $0 / Float(n) }; for i in 1..<h { c[i] *= 2 }; for i in h + 1..<n { c[i] = 0 }
    let (lr, li) = ft(S, c, zero); var o = f
    for e in 0..<2 { let (x, y) = F[e]; var u = zero, v = zero; for k in 0..<n { let w = exp(lr[k]), cs = w * cos(li[k]) - 1, sn = w * sin(li[k]); u[k] = x[k] * cs - y[k] * sn; v[k] = x[k] * sn + y[k] * cs }
      let d = ft(I, u, v).0; for i in 0..<n { o[e][i] += d[i] / Float(n); o[2 + e][i] += d[i] / Float(n) } }
    return o }
  /** ★★ 12-29 2.0.10 DIALOGUE LEVEL (Stuart, Amazing Spider-Man 2: "I can hear the ambience of new york a bit much over the line"; the Centre at +2.5 instead of +0.5: "she does seem a bit clearer over the ambience"; "apples makes the
   *  dialogue very full and loud"): the centre speaker, films and Atmos only, with up to 1.5 dB of body as it goes up. His own like Bass and Treble: no room holds it and the Room Optimiser does not touch it. */
  static let DLG = 2.0
  static func dialogue(_ f: [[Float]], _ dB: Double) -> [[Float]] { guard f.count > 5, dB != 0 else { return f }; var o = f; let g = Float(pow(10, dB / 20)); for q in 4...5 { o[q] = bell(f[q], 200, max(0, min(1.5, dB / 2)), 0.7).map { $0 * g } }; return o }
  /** ★★★ 12-29 2.0.12 THE CENTRE IN STEP WITH THE FRONTS (Stuart, ODB walking left to right: "changes in tone quite a lot … when he goes into the centre it does seem like he thins out"): a front speaker reaches its own ear
   *  ~0.23 ms before the centre does, so a voice shared by the two cancelled at 2…2.5 kHz (−6…−8 dB; Apple +1…2). The centre's two filters move earlier by the lag at which they match the fronts' near ears best
   *  (above ~1 kHz, from the room itself, so any layout). The centre moves, not the fronts: those stay in step with the sides and tops. Fixed: nothing follows the sound. */
  static func inStep(_ f: [[Float]]) -> [[Float]] { guard f.count > 5, ProcessInfo.processInfo.environment["VS_NOMID"] == nil else { return f }
    let n = min(1024, f[0].count), hp = { (x: [Float]) -> [Float] in var l: Float = 0, m: Float = 0; return x.prefix(n).map { l += 0.18 * ($0 - l); let h = $0 - l; m += 0.45 * (h - m); return m } }   // about 1.5…5 kHz
    let a = [hp(f[0]), hp(f[3])], c = [hp(f[4]), hp(f[5])]; var best = 0, top: Float = 0
    for k in 0...20 { var s: Float = 0; for e in 0..<2 { for i in k..<n { s += a[e][i - k] * c[e][i] } }; if s > top { top = s; best = k } }
    if ProcessInfo.processInfo.environment["VS_STEP"] != nil { let lead = f[4].prefix(best).map { $0 * $0 }.reduce(0, +) / f[4].map { $0 * $0 }.reduce(1e-20, +); FileHandle.standardError.write("centre earlier by \(best) samples, lost \(10 * log10(lead + 1e-20)) dB\n".data(using: .utf8)!) }
    guard best > 0 else { return f }; var o = f; for q in 4...5 { o[q] = Array(f[q].dropFirst(best)) + [Float](repeating: 0, count: best) }; return o }
  static func bell(_ x: [Float], _ f: Double, _ db: Double, _ q: Double) -> [Float] {
    let A = pow(10, db / 40), w = 2 * Double.pi * f / 48000, al = sin(w) / 2 / q, c = -2 * cos(w), a0 = 1 + al / A, b0 = (1 + al * A) / a0, b2 = (1 - al * A) / a0, c1 = c / a0, a2 = (1 - al / A) / a0
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0; return x.map { let v = Double($0), o = b0 * v + c1 * x1 + b2 * x2 - c1 * y1 - a2 * y2; x2 = x1; x1 = v; y2 = y1; y1 = o; return Float(o) } }
  static func shelf(_ x: [Float], _ f: Double, _ db: Double, high: Bool) -> [Float] { if db == 0 { return x }
    let A = pow(10, db / 40), w = 2 * Double.pi * f / 48000, c = cos(w), al = sin(w) / 2 * 2.0.squareRoot(), q = 2 * A.squareRoot() * al, s: Double = high ? 1 : -1
    let b0 = A * ((A + 1) + s * (A - 1) * c + q), b1 = -2 * s * A * ((A - 1) + s * (A + 1) * c), b2 = A * ((A + 1) + s * (A - 1) * c - q)
    let a0 = (A + 1) - s * (A - 1) * c + q, a1 = 2 * s * ((A - 1) - s * (A + 1) * c), a2 = (A + 1) - s * (A - 1) * c - q
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0; return x.map { let v = Double($0), o = (b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0; x2 = x1; x1 = v; y2 = y1; y1 = o; return Float(o) } }
  /** Steer's bake (11 speakers × 2 ears × nf) + its bass management → the twelve channels' whole paths */
  static func paths(fir: [Float], nf: Int, subW: [Float], subDelay: Int, ex: [Float], managed: Bool, xover: Double, lfe: Bool, bass: Double = 0, highs: Double = 0, clear cl: Bool = false) -> [[Float]] {
    func lr4(_ x: [Float], high: Bool) -> [Float] {   // two identical 2nd-order Butterworths, as manage()
      let w = 2 * Double.pi * xover / 48000, a = sin(w) / (2 * 0.70710678), c = cos(w), a0 = 1 + a, b1 = (high ? -(1 + c) : 1 - c) / a0, b0 = (high ? (1 + c) / 2 : (1 - c) / 2) / a0, a1 = -2 * c / a0, a2 = (1 - a) / a0
      var y = x.map(Double.init); for _ in 0..<2 { var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0; for k in 0..<y.count { let v = y[k], o = b0 * v + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2; x2 = x1; x1 = v; y2 = y1; y1 = o; y[k] = o } }
      return y.map { Float($0) } }
    var h = [[Float]](repeating: [Float](repeating: 0, count: LNF), count: 22), sub = [Float](repeating: 0, count: LNF)
    for f in 0..<22 { for k in 0..<min(nf, LNF) { h[f][k] = fir[f * nf + k] }; if managed { h[f] = lr4(h[f], high: true) } }
    if managed { for k in 0..<ex.count where subDelay + k < LNF { sub[subDelay + k] = ex[k] }; sub = lr4(sub, high: false)
      for s in 0..<11 { for e in 0..<2 { for k in 0..<LNF { h[s * 2 + e][k] += subW[s] * sub[k] } } } }
    /* ★★ 12-27 "BIGGER" for films and Atmos (Stuart: Apple's "far more dramatic bigger more pounding bass and sparkly highs, but … a room like reverb on
     *  the voices"): measured on three Atmos demos, mids matched, Apple's renderer is +3…+5 dB from 2 kHz up and +1…+2 under 40 Hz; no reverb is added. */
    if cl { for f in 0..<22 { h[f] = clear(h[f]) } }
    if bass != 0 || highs != 0 { for f in 0..<22 { h[f] = shelf(shelf(h[f], 100, bass, high: false), 2400, highs, high: true) } }
    for f in 0..<22 { for k in 0..<256 { h[f][LNF - 1 - k] *= Float(k) / 256 } }
    let t: Float = 0.447, l: Float = lfe ? 3.1622777 * 0.5 : 0   // Steer's surround trim; the LFE +10 dB, half to each front
    // the device: L R C LFE Ls Rs Lb Rb Ltf Rtf Ltr Rtr → the bake: L R C Ls Rs Lb Rb Ltf Rtf Ltr Rtr
    let all: [[Float]] = (0..<24).map { q in let c = q / 2, e = q % 2
      return c == 3 ? (0..<LNF).map { t * l * (h[e][$0] + h[2 + e][$0]) } : h[(c < 3 ? c : c - 1) * 2 + e].map { $0 * t } }; return all }
}

func buf(_ n: Int) -> UnsafeMutablePointer<Float> { let p = UnsafeMutablePointer<Float>.allocate(capacity: n); p.initialize(repeating: 0, count: n); return p }

/* ★★★ 12-27 NO LIMITER (Stuart: "limiter is pissing me off" · "the limiter killed all the dynamics" · "the limiter is still hitting remove it fully please"):
 *  nothing here turns the sound down by itself. The Volume is the headroom (−6 clears the loudest Atmos demo); `over` says when it is not enough. */
/** the panel's Volume: 0 dB = as loud as a plain stereo mix of the same channels (measured 12-27: the room's trim leaves it 10.4 dB under) */
/** the stereo Trim's 0 = as loud as the original (measured 12-29 on five clips: +3 here is within 0.7 dB); inside, and in room files, the old figures stay */
let TRIM0 = 3.0
/** ★ 1.35 both ways (Stuart: "needs a plus/minus setting to compensate for low input volumes") */
let TRIMS = -12.0...12.0
func trimmed(_ v: Double, _ zero: Double) -> Double { min(max(v, TRIMS.lowerBound + zero), TRIMS.upperBound + zero) }
let LIVE_STEREO = -6.0, LIVE_UP = 0.5   // stereo sits this far under the slider (Atmos albums are mastered far quieter); the upmix's own level v the stereo
func liveGain(_ db: Double) -> Float { Float(pow(10, (db + 10.4) / 20)) }
/** ★★ 12-27 STEREO MUSIC THROUGH THE UPMIXER, LIVE (Stuart: "stereo music would get the full 7.1.4 upmix we spent ages working on"): the same
 *  VibeUpmix51, shares and scrambles as a file in Steer, block by block; its eleven speakers go in as the card's channels */
/** one speaker of the upmix: the upmixer's channel, its share, the card's channel, its scramble */
struct UpFeed: Codable { var feed: Int, g: Float, dev: Int, ap: [Int] }
final class LiveUp { let up = VibeUpmix51(height: false, top2: true, flat: true)
  final class AP { let D: Int, x = buf(512), y = buf(512); init(_ d: Int) { D = d }; deinit { x.deallocate(); y.deallocate() } }
  private let ch: [(feed: Int, g: Float, dev: Int, ap: [AP])], u = buf(LB * 8), v = buf(LB); let o = buf(LCH * LB); private var n = 0
  /* 12-30 THE SURROUNDS' OWN UPMIX (Stuart, a helicopter only in the surrounds: no heights at all): a surround mix's front heights come from its fronts, its rear heights from its surrounds */
  let two: LiveUp?; init(_ s: [UpFeed], second: Bool = true) { ch = s.filter { second || $0.dev >= 8 }.map { ($0.feed, $0.g, $0.dev, $0.ap.map { AP($0) }) }; two = second ? LiveUp(s, second: false) : nil; up.topsOnly = !second; memset(o, 0, LCH * LB * 4) }   // the second: heights only
  deinit { u.deallocate(); v.deallocate(); o.deallocate(); rb.deallocate() }
  /** a 5.1 mix's surround as the rear behind it plays it: the same scramble as the upmix's own rear (e: 0 left, 1 right) */
  private lazy var rs = [6, 7].map { d in ch.first { $0.dev == d }?.ap.map { AP($0.D) } ?? [] }; private let rb = buf(LB); private var rn = [0, 0]
  func rear(_ e: Int, _ x: UnsafePointer<Float>) -> UnsafePointer<Float> { memcpy(rb, x, LB * 4); let n = rn[e]; for a in rs[e] { for k in 0..<LB { let j = (n + k) & 511, d = (n + k - a.D) & 511, z = -0.5 * rb[k] + a.x[d] + 0.5 * a.y[d]; a.x[j] = rb[k]; a.y[j] = z; rb[k] = z } }; rn[e] = n + LB; return UnsafePointer(rb) }
  func block(_ l: UnsafePointer<Float>, _ r: UnsafePointer<Float>) { up.process(l: l, r: r, frames: LB, dst: u)
    for c in ch { let q = o + c.dev * LB; for k in 0..<LB { q[k] = u[k * 8 + c.feed] * c.g }
      for a in c.ap { let x = a.x, y = a.y, D = a.D; for k in 0..<LB { let j = (n + k) & 511, d = (n + k - D) & 511, z = -0.5 * q[k] + x[d] + 0.5 * y[d]; x[j] = q[k]; y[j] = z; q[k] = z } } }
    n += LB } }
/** ★★★ 12-28 WHEN TO SAY HOW LATE WE ARE (Stuart: "its fucked and killing my sound"): macOS restarts the card's sound for a moment at every change, and 1.13 took that
 *  for a shortage, held more, said so, restarted it again: once a second, for ever. So: once before the sound starts, then ONLY in silence, at most every 10 s, from
 *  the figures we chose and never from the measured queue. Never while anything plays. */
let VS_SETGAME = Notification.Name("net.vibesdr.vibesurround.setgame")   // Settings asks for Game mode; the menu bar app does it and answers with VS_GAME
let VS_GAME = Notification.Name("net.vibesdr.vibesurround.game")   // the switch was moved while Settings is open
struct Teller { private(set) var told = 0.0; private var at = Date.distantPast
  mutating func start(_ card: AudioObjectID, _ ms: Double) -> Bool { told = 0; return say(card, ms) }
  mutating func quiet(_ card: AudioObjectID, _ ms: Double, _ blocks: Int) -> Bool { guard blocks >= 100, abs(ms - told) > 25, -at.timeIntervalSinceNow > 10 else { return false }; return say(card, ms) }
  private mutating func say(_ card: AudioObjectID, _ ms: Double) -> Bool { at = Date(); guard CA.tell(card, min(1500, ms) * 48) else { return false }; told = ms; return true } }
/* ★★★ 12-28 A LEVEL EACH for stereo and for surround, and nothing that moves by itself. AUTO LEVEL (1.20–1.23) is GONE: Stuart's Music has Sound Check on, so songs arrive already levelled
 * and it turned them down a second time ("auto level even lower now"); it took 5 dB off Electro's dubstep and Coma White's chorus. Not to come back. */
final class LiveCore {   // no allocation, no lock held while computing: called by the two devices' own threads
  static var P: Int { LiveSpectra.P }; static var N: Int { LiveSpectra.N }; static let RN = 1 << 16
  private let hist = buf(TCH * LiveCore.N), xr = buf(TCH * LiveCore.P * LB), xi = buf(TCH * LiveCore.P * LB), ar = buf(LB), ai = buf(LB), t = buf(LiveCore.N), w = buf(4 * LB), held = buf(2 * LB)
  private let ring = buf(2 * LiveCore.RN), tab = buf(257 * 32)
  let inPk = buf(LCH), outPk = buf(2)
  let seenRing = buf(LCH * 32768); private(set) var seenPos = 0   // the raw channels, for the room picture
  /** the highest peak since last asked, before the headphones: over 1 = it clips, the Volume must come down */
  private(set) var peak: Float = 0; func peakReset() { peak = 0 }
  /* ★★ 12-29 1.34 TOO LOUD ONLY WHEN IT IS (Stuart, In Bloom: "I dont hear any clipping … but its bright red"): one sample over used to be enough. Now what is cut off is weighed against the
   *  music over about a second. A very hot master cuts 28 dB under itself before we touch it, so red starts at -24; the figure = about how many dB of Trim cure it (3 dB of trim ~ 10 dB). */
  private var cutE: Float = 0, sigE: Float = 0
  var over: Float { let r = 10 * log10f(max(cutE, 1e-20) / max(sigE, 1e-6)); return mode == 2 || r < -24 ? 0 : 1 + (r + 24) / 3 }
  private func weigh(_ p: UnsafePointer<Float>, _ m: Float, _ e: Float) { let k = Float(LB) / 96000; var c: Float = 0; if m > 1 { for i in 0..<LB { let a = abs(p[i]) - 1; if a > 0 { c += a * a } } }; cutE += c - cutE * k; sigE += e - sigE * k }
  private var slot = 0, fill = 0, cur: LiveSpectra?; private let tail = LiveTail(); var now: LiveSpectra? { cur }
  private var lk = os_unfair_lock(), next: LiveSpectra?, wr = 0   // shared: the newest filters, how much is in the ring (total frames)
  private var rd = 0.0, primed = false, avg = 0.0, adj = 0.0
  private(set) var dry = 0, jumps = 0, fillMs = 0.0
  /* ★★ 12-27 THE CUSHION GROWS (Stuart: "when I put my airpods back on and resumed the youtube video it was breaking up until i had to quit vibesurround", a
   *  compile running): it ran dry, started again with the same ~48 ms and ran dry again, for good. Each time dry now adds 21 ms (150 at most); two clean
   *  minutes give 5 ms back, so a quiet Mac returns to the short delay. */
  /** ★ 12-30 undecoded Dolby comes 32 ms at a time: Game mode's short queue would run dry between two packets */
  var lump = 0.0
  /* ★★★ 12-30 LIP SYNC, MEASURED WITH CLICKS (Stuart: "need to really scrutinise lip sync"): the card tells players 40 ms more while undecoded, but the sound came out 15-35 ms sooner than told in Game mode,
   *  55-75 in normal, and crept later for a minute. RAWLUMP is what makes it exactly those 40 ms later than ordinary sound; and it starts there (HALF: the queue swings by half a packet), so nothing creeps. */
  static let RAWLUMP = 2350.0, HALF = 768.0
  /** the first packet after silence is in: play from exactly there. Our own silence before it kept its own time, up to 32 ms out of step */
  func align(_ took: Double) { os_unfair_lock_lock(&lk); alignAt = wr; alignMs = took; os_unfair_lock_unlock(&lk) }
  private var alignAt = 0, alignMs = 0.0   // alignMs: how long that packet took to decode (the first takes 10 ms, the rest 3)
  private(set) var extra = 0.0; private var clean = 0.0; var fixedCushion = false
  /** how much is meant to be held, in ms: the steady 48 and what shortages added */
  var holds: Double { (GAME ? 448 : 2304) / 48 + (extra + lump) / 48 }
  /** ★ 12-30 what a shortage added belongs to those headphones (Stuart: "our delay is 79ms" on a wire: 19 of it came with him from his AirPods). Asked before the sound starts, never during it; the same pair back again keeps its own */
  private var worn = ""; func wears(_ id: String) -> Double { defer { worn = id }; guard !worn.isEmpty, id != worn, extra > 0 else { return 0 }; let was = extra / 48; extra = 0; clean = 0; return was }
  private func ranDry() { dry += 1; clean = 0; if !fixedCushion && quiet < 20 { extra = GAME ? min(2400, extra + 128) : min(7200, extra + 1024) } }
  deinit { for p in [hist, xr, xi, ar, ai, t, w, held, ring, tab, inPk, outPk, seenRing, dryL, dryR, dryL2, dryR2, roomPk, past, surPk, surNil] { p.deallocate() } }
  init() {   // a Kaiser-windowed sinc, 32 taps, 256 steps between samples
    func i0(_ x: Double) -> Double { var s = 1.0, u = 1.0; for k in 1..<30 { u *= (x / 2 / Double(k)) * (x / 2 / Double(k)); s += u }; return s }
    for p in 0...256 { var sum = 0.0, v = [Double](repeating: 0, count: 32)
      for k in 0..<32 { let x = Double(k - 15) - Double(p) / 256, u = x / 16, c = 0.96; v[k] = abs(u) >= 1 ? 0 : (x == 0 ? c : sin(.pi * c * x) / (.pi * x)) * i0(9 * (1 - u * u).squareRoot()) / i0(9); sum += v[k] }
      for k in 0..<32 { tab[p * 32 + k] = Float(v[k] / sum) } } }
  private var nextS: LiveSpectra?, nextU: LiveUp?, u: LiveUp?, wt: (Float, Float, Float) = (0, 0, 0), run = 0, dryRun = 0; private(set) var quiet = 1000; private let dryL = buf(LB), dryR = buf(LB), dryL2 = buf(LB), dryR2 = buf(LB); private var surG: Float = 1
  /* ★★ 12-29 1.33 "AS IT IS" IS THE ORIGINAL (Stuart: "our passthrough sounds flatter and nastier than simply routing the audio directly to the airpods … which is not a fair comparison"):
   *  it was the same sound 9 dB down (the slider's -3 and LIVE_STEREO). Nothing is taken off now, and no slider touches it. */
  func level(_ db: Double, surround: Double? = nil) { vol = liveGain(surround ?? db); volD = 1; volS = Float(pow(10, (db + LIVE_STEREO + LIVE_UP) / 20)) }
  /** ★★★ 12-27 Solid.swift: on = what two neighbours share comes from one speaker between them */
  var solid = false; private let sol = Solid(); private var solW: Float = 0, solRun = 0; var solidLate: Double { mode == 0 && solid && (cur?.n ?? 0) == TCH ? Double(Solid.late) : 0 }
  /** the engine's own delay, in samples: measured with clicks (VS_CLICK) */
  func path(_ m: Int) -> Double { bare(m) + (m == 0 && tops ? wait : 0) }
  private func bare(_ m: Int) -> Double { GAME ? [Double(488 - (cur?.cut ?? 300)), Double(2552 - (cur?.cut ?? 300)), 128][m] : [872.0, 2936.0, 512.0][m] }
  /** how much of that has passed before the room picture's copy (seenRing) is written */
  var written: Double { mode == 1 ? bare(1) - bare(0) : mode == 0 && tops ? wait : 0 }
  /* ★★★ 12-30 WHAT A 5.1 OR 7.1 MIX LEAVES EMPTY (Stuart: "5.1 should get heights and the extra surrounds upmixed into the output like a real home cinema system would do and like steer did").
   *  As Steer did it with his files (12-25/26): the heights are what our upmix makes of the mix's own L and R; a 5.1's surrounds are shared with the rears, 3 dB down each, the rears scrambled.
   *  The rest stays the mix's own. The upmix is 2048 samples late, so all surround waits for it, ALWAYS: then nothing jumps as they come or go. A mix with its own never gets ours: they come in
   *  only after 8 s of surround with those speakers silent, and leave at the first sound of real ones. Real heights = an Atmos mix: all of it is left alone.
   *  "also quadraphonic too, basically anything you feed it should output as 7.1.4": quad = the same, its front pair left as mixed (as Steer did). A centre made for it was tried: 3–4 dB brighter
   *  above 2 kHz on Dark Side of the Moon, heard as a change of tone when it came in. No surrounds (3.0) = the upmix's, after 20 s: a film may open without a sound behind. */
  /* ★★★ 12-30 A GAME WITH ITS OWN HEIGHTS DOES NOT WAIT (Stuart: "game mode needs to be lowest latency as possible"): nothing of ours is added to it, so all twelve go straight out, 43 ms less.
   *  ALL TWELVE ALWAYS TOGETHER: 5.1 and 7.1 with our heights late behind them was tried for an hour and taken out unheard (Stuart: "hesitant to add extra delay to the speakers especially as we spent
   *  so long getting them tight and singing together"). Never for music (no picture) nor films (told the delay, they hold the picture). Real heights once heard: over in 20 ms, and it stays so
   *  until one of our own speakers is wanted again. */
  static let WAIT = 2048; var quick = false; private var quickF: Float = 0; private(set) var direct = false; private var wait: Double { direct ? 0 : Double(Self.WAIT) }; var tops = ProcessInfo.processInfo.environment["VS_NOTOPS"] == nil
  struct Fill { var own = false, alone = 0; var w: Float = 0
    mutating func next(_ pk: Float, _ more: Bool, _ on: Bool, _ playing: Bool, _ new: Bool, _ secs: Int = 8, hold: Bool = false, lim: Float = 3e-5) { if !on { own = false; alone = 0; w = 0; return }; if new { own = false; alone = 0 }   // stereo, or half a minute of nothing: from the start. 2 s of nothing: perhaps another mix, ask again
      if pk > lim || more { own = true }; if own || hold { alone = 0; w = max(0, w - Float(LB) / 12000); return }; if playing { alone += LB }; if alone >= secs * 48000 { w = min(1, w + Float(LB) / 96000) } } }
  private let past = buf(LCH * 4096); private var pastPos = 0, upOn = false; private(set) var fillT = Fill(), fillR = Fill(), fillS = Fill(), fillM = Fill(); var topW: Float { fillT.w }; var rearW: Float { fillR.w }; var sideW: Float { max(fillM.w, fillS.w) }
  /* 12-30 ATMOS IS NEVER FILLED (Stuart: "in some cases the heights wont have anything until very specific parts of the song"): Apple's decoder leaves a trace in heights that sound empty (My Way: -76 to -94 dB),
   *  a 5.1 or quad file leaves exactly nothing: any trace = Atmos. Not always there (10 s of true nothing in a quiet part).
   *  Apple Music has plain 5.1 as well (Stankonia, his find: rears and heights all exactly nothing), so there anything in the REARS is also taken for Atmos, and half a minute of nothing in all six asks
   *  again: the next song of a playlist may be a 5.1. */
  struct AtmosEar { private(set) var held = false; private var none = 0
    /** true = ask everything again */
    mutating func next(_ music: Bool, _ top: Float, _ rear: Float, _ playing: Bool, _ new: Bool) -> Bool { if !music { held = false; none = 0; return new }; if rear > 1e-7 { held = true }
      none = max(top, rear) > 1e-7 ? 0 : playing ? none + LB : none; if new || none >= 30 * 48000 { held = false; none = 0; return true }; return false } }
  private var ear = AtmosEar()
  /** ★★★ 12-30 what the source SAYS it is (Input.kind): 1 Atmos: nothing is ever added · 2 only the channels it has: the rest is filled at once · 0, 3: listen, as before */
  var told = 0; private var toldWas = 0
  var atmosApp = false
  var canSolid: Bool { (next?.n ?? TCH) == TCH }   // an older room file has no speakers between
  private func solidBlock(_ s: LiveSpectra?) { let want: Float = solid && mode == 0 && s?.n == TCH ? 1 : 0; if want == 0 && solW == 0 { solRun = 0; return }
    if solRun == 0 { sol.reset() }; solRun += 1; let o = sol.block(hist + LB, Self.N), to: Float = want == 1 && solRun < 4 ? 0 : want, f = solW; solW = to   // its first blocks are not whole yet
    for c in 0..<TCH { let h = hist + c * Self.N + LB, q = o + c * LB; for k in 0..<LB { let g = f + (to - f) * Float(k) / Float(LB); h[k] = (c < LCH ? h[k] * (1 - g) : 0) + q[k] * g } }
    if to == 0 && want == 0 { solFlush = Self.P + 1 } }
  private var solFlush = 0
  /* 12-30 for the log, figures only: over 10 s of surround, how loud each channel was and how often it was EXACTLY nothing (never written) rather than very quiet (Stuart: an Atmos song whose
   *  heights play only at one moment, and one with no front heights at all: neither may be taken for a 5.1) */
  let surPk = buf(LCH), surNil = buf(LCH); private(set) var surN = 0
  func surTake() -> String? { guard surN * LB >= 480000 else { return nil }; let n = ["L", "R", "C", "LFE", "Ls", "Rs", "Lb", "Rb", "Ltf", "Rtf", "Ltr", "Rtr"], k = Float(surN); defer { for c in 0..<LCH { surPk[c] = 0; surNil[c] = 0 }; surN = 0 }
    return (0..<LCH).map { c in surPk[c] == 0 ? "\(n[c]) NOTHING" : String(format: "%@ %.0f%@", n[c], 20 * log10f(surPk[c]), surNil[c] > 0 ? String(format: " (nothing %.0f %%)", 100 * surNil[c] / k) : "") }.joined(separator: " · ") }
  var stereoUp = true; private(set) var mode = 0        // 0 the source's own channels · 1 stereo upmixed · 2 stereo as it is
  var volS: Float = 1, volD: Float = 1
  func set(_ s: LiveSpectra, _ st: LiveSpectra? = nil, _ up: LiveUp? = nil) { os_unfair_lock_lock(&lk); let old = (next, nextS, nextU); next = s; nextS = st; if let up { nextU = up }; os_unfair_lock_unlock(&lk); _ = old }
  /** what is arriving (12 channels, or only two?) and the block for the room, faded from one kind to the other over one block */
  /* ★ 12-27 THE SECOND METERS (Stuart: "could put a 2nd set of VU meters to show the output too"): each speaker of the room after the upmix, the sub, and what
   *  leaves for the headphones. A centre folded into the fronts is shown there (the room picture too: it lit a silent centre). */
  let roomPk = buf(LCH); var foldC = false { didSet { VibeUpmix51.centreTC = foldC || ProcessInfo.processInfo.environment["VS_OLDC"] != nil ? 0 : 0.05 } }; private var subZ: (Float, Float) = (0, 0)
  private func meters(_ s: LiveSpectra?) { let N = Self.N, up = mode == 1 && wt.1 > 0, g: Float = up ? 0.447 : 1; var a: Float = 0
    if mode == 2 { return }
    for k in 0..<LB { var m: Float = 0; for c in 0..<LCH { m += hist[c * N + LB + k] * (c == 3 ? 3.16 : 1) }; subZ.0 += 0.0104 * (m * g - subZ.0); subZ.1 += 0.0104 * (subZ.0 - subZ.1); a = max(a, abs(subZ.1)) }
    let lv = s?.lv ?? [Float](repeating: 1, count: LCH); a *= 0.5 * lv[3]; if a > roomPk[3] { roomPk[3] = a }   // two fronts' bass in one box: 6 dB under their sum
    for c in 0..<LCH where c != 3 { let h = hist + c * N + LB; a = 0
      if up && foldC && c < 3 { let q = hist + 2 * N + LB; if c == 2 { continue }; for k in 0..<LB { a = max(a, abs(h[k] + 0.7071 * q[k])) } } else { vDSP_maxmgv(h, 1, &a, vDSP_Length(LB)) }
      if a * g * lv[c] > roomPk[c] { roomPk[c] = a * g * lv[c] } }
    if up && foldC { for k in 0..<LB { let j = (seenPos - LB + k) & 32767, q = 0.7071 * seenRing[2 * 32768 + j]; seenRing[j] += q; seenRing[32768 + j] += q; seenRing[2 * 32768 + j] = 0 } } }
  private var sub = 0, trace = 0
  /* ★★ 12-28 1.26 THE BURST (Stuart, flicking through YouTube Shorts: "a huge sudden loud burst of volume for a second then it calms down"): 5 ms at −90 dBFS in ANY other channel turned
   *  a stereo video into "surround" for 3 s, +4 dB (measured). Now, from stereo, the others must be within 40 dB of the fronts, or go on for a quarter of a second. Once surround: as before.
   *  And a note for the log: figures only, never sound — a jump of 10 dB over the last 3 s, with what came in, so the log says whose it was. */
  struct Burst { var inDB: Float = 0, inWas: Float = 0, outDB: Float = 0, outWas: Float = 0, mode = 0, gain: Float = 1 }
  var burst: Burst?, flips = 0, flip = (from: 0, to: 0, front: Float(0), others: Float(0))
  private var eIn: Float = 0, eOut: Float = 0, eN = 0, avIn: Float = 0, avOut: Float = 0, eRun = 0, eHold = 0
  private func watchLevel() { eN += LB; guard eN >= 4800 else { return }; let i = eIn / Float(eN), o = eOut / Float(eN); eIn = 0; eOut = 0; eN = 0; eHold = max(0, eHold - 1)
    if o < 1e-7 { return }; if eRun >= 5, eHold == 0, o > 0.01, o > 10 * avOut { let d = { (x: Float) in 10 * log10f(max(x, 1e-12)) }; burst = Burst(inDB: d(i), inWas: d(avIn), outDB: d(o), outWas: d(avOut), mode: mode, gain: inGain); eHold = 50 }
    eRun += 1; let k: Float = eRun < 30 ? 1 / Float(eRun) : 1 / 30; avIn += (i - avIn) * k; avOut += (o - avOut) * k }
  private func source() { let N = Self.N; var f: Float = 0, m: Float = 0, a: Float = 0, top: Float = 0, rear: Float = 0, side: Float = 0
    for c in 0..<LCH { vDSP_maxmgv(hist + c * N + LB, 1, &a, vDSP_Length(LB)); if c < 2 { f = max(f, a) } else { m = max(m, a) }; if c > 7 { top = max(top, a) } else if c > 5 { rear = max(rear, a) } else if c > 3 { side = max(side, a) } }
    if mode == 0 && quiet == 0 { surN += 1; for c in 0..<LCH { vDSP_maxmgv(hist + c * N + LB, 1, &a, vDSP_Length(LB)); if a == 0 { surNil[c] += 1 } else if a > surPk[c] { surPk[c] = a } } }
    let was = mode; for c in 0..<2 { var e: Float = 0; vDSP_svesq(hist + c * N + LB, 1, &e, vDSP_Length(LB)); eIn += e }
    trace = m > 1e-5 ? trace + 1 : 0; if mode != 0, m > 1e-5, m < 0.01 * f, trace * LB < 12000 { m = 0 }   // a trace, not a surround mix
    sub += 1; let whole = sub % BK == 0; if m > 1e-5 || (told == 1 || told == 2) && f > 1e-5 { mode = 0; run = 0 } else if f > 1e-5 { if whole { run += 1 }; if mode != 0 || quiet >= 20 || run > 280 || told == 3 { mode = stereoUp && u != nil ? 1 : 2 } }   // surround → stereo only after a pause between songs, or 3 s of nothing but L and R
    if m > 1e-5 || f > 1e-5 { quiet = 0 } else if whole { quiet += 1 }
    if mode != was, quiet < 20 { flip = (was, mode, f, m); flips += 1 }
    let tw = topW, rw = rearW, sw = fillS.w, on = tops && u != nil && mode == 0 && quiet < 2800; let mw = fillM.w; let new = ear.next(atmosApp, top, rear, quiet == 0, quiet >= 188) || told != toldWas, hold = told == 1 || told != 2 && ear.held, secs = told == 2 ? 0 : 8; toldWas = told; fillT.next(top, false, on, quiet == 0, new, secs, hold: hold, lim: 1e-7); fillR.next(rear, told == 2 ? false : fillT.own, on, quiet == 0, new, secs, hold: hold); fillS.next(side, fillT.own || fillR.own, on, quiet == 0, new, 20, hold: hold)
    fillM.next(side, fillT.own, on, quiet == 0, new, hold: hold || !fillR.own)   // surrounds sent to the rears with nothing at the sides (VLC does that with quad): the sides get their share
    let work = mode == 1 || wt.1 > 0 || (on && !fillT.own && quiet <= 200)
    if work && !upOn { u?.up.reset(); u?.two?.up.reset() }; upOn = mode == 1 || (on && !fillT.own)
    let to: (Float, Float, Float) = (mode == 0 ? 1 : 0, mode == 1 ? 1 : 0, mode == 2 ? 1 : 0), w = wt; wt = to; dryRun = mode == 2 ? dryRun + 1 : 0
    let l = hist + LB, r = hist + N + LB, st = Float(1) / Float(LB)
    for k in 0..<LB { let g = w.2 + (to.2 - w.2) * Float(k) * st; dryL[k] = l[k] * g; dryR[k] = r[k] * g }
    if work, let u { u.block(l, r) }
    if on && !fillT.own && quiet <= 200, let q = u?.two { let to: Float = fillR.own && fillM.own ? 0.7071 : 1, g0 = surG; surG += max(-Float(LB) / 96000, min(Float(LB) / 96000, to - surG))   // sides and rears both real: together as loud as one pair
      for k in 0..<LB { let g = g0 + (surG - g0) * Float(k) * st; dryL2[k] = (hist[4 * N + LB + k] + hist[6 * N + LB + k]) * g; dryR2[k] = (hist[5 * N + LB + k] + hist[7 * N + LB + k]) * g }; q.block(dryL2, dryR2) }
    if !quick || mode != 0 || fillT.w > 0 || fillR.w > 0 || fillS.w > 0 || fillM.w > 0 { direct = false } else if fillT.own { direct = true }
    if tops { let f0 = quickF, f1: Float = direct ? min(1, f0 + Float(LB) / 960) : max(0, f0 - Float(LB) / 960); quickF = f1
      for c in 0..<LCH { let h = hist + c * N + LB, z = past + c * 4096
        if f0 == 0 && f1 == 0 { for k in 0..<LB { let j = (pastPos + k) & 4095, v = h[k]; h[k] = z[(j - Self.WAIT) & 4095]; z[j] = v } }
        else { for k in 0..<LB { let j = (pastPos + k) & 4095, v = h[k], f = f0 + (f1 - f0) * Float(k) * st; h[k] = f == 1 ? v : z[(j - Self.WAIT) & 4095] * (1 - f) + v * f; z[j] = v } } }; pastPos = (pastPos + LB) & 4095 }
    if w.1 > 0 || to.1 > 0, let u {
      for c in 0..<LCH { let h = hist + c * N + LB, q = u.o + c * LB; for k in 0..<LB { let t = Float(k) * st; h[k] = h[k] * (w.0 + (to.0 - w.0) * t) + q[k] * (w.1 + (to.1 - w.1) * t); seenRing[c * 32768 + ((seenPos - LB + k) & 32767)] = h[k] * (to.1 > 0 ? 0.447 : 1) } } }
    else if w.0 != 1 || to.0 != 1 { for c in 0..<LCH { let h = hist + c * N + LB; for k in 0..<LB { h[k] *= w.0 + (to.0 - w.0) * Float(k) * st } } }
    if tw > 0 || topW > 0, let u, let v = u.two { for c in 8..<LCH { let h = hist + c * N + LB, q = u.o + c * LB, z = v.o + c * LB, m: Float = c < 10 ? 1 : sw; for k in 0..<LB { let t = Float(k) * st; h[k] += 0.447 * (q[k] * m + z[k] * (1 - m)) * (tw + (topW - tw) * t) * (w.0 + (to.0 - w.0) * t) } } }   // 0.447: the upmix's level is a stereo song's (upFeeds)
    if tops && mode == 0, !fillT.own || rw > 0 || mw > 0, let u { let m = mw > 0 || fillM.w > 0, w0 = m ? mw : rw, w1 = m ? fillM.w : rearW   // one of the two at a time: each needs the other's speakers empty
      for e in 0..<2 { let sd = hist + (4 + e) * N + LB, bk = hist + (6 + e) * N + LB, a = m ? bk : sd, b = m ? sd : bk, q = u.rear(e, a); if w0 > 0 || w1 > 0 { for k in 0..<LB { let g = w0 + (w1 - w0) * Float(k) * st; b[k] += q[k] * 0.7071 * g; a[k] *= 1 - 0.2929 * g } } } }
    if sw > 0 || fillS.w > 0, let u { let d = 0.447 * st * (fillS.w - sw)
      for c in 4..<8 { let h = hist + c * N + LB, q = u.o + c * LB; for k in 0..<LB { h[k] += q[k] * (0.447 * sw + Float(k) * d) } } }
    if tops && mode == 0 { for c in 0..<LCH { let h = hist + c * N + LB; for k in 0..<LB { seenRing[c * 32768 + ((seenPos - LB + k) & 32767)] = h[k] } } } }
  private func conv(_ s: LiveSpectra, _ e: Int, _ out: UnsafeMutablePointer<Float>) { let P = Self.P, n = vDSP_Length(LB), nc = min(s.n, wide)
    memset(ar, 0, LB * 4); memset(ai, 0, LB * 4); var acc = DSPSplitComplex(realp: ar, imagp: ai), dc: Float = 0, ny: Float = 0
    for c in 0..<nc { for p in 0..<P { let xo = (c * P + (slot + p) % P) * LB, ho = ((c * 2 + e) * P + p) * LB
      dc += xr[xo] * s.r[ho]; ny += xi[xo] * s.i[ho]
      var X = DSPSplitComplex(realp: xr + xo, imagp: xi + xo), H = DSPSplitComplex(realp: s.r + ho, imagp: s.i + ho); vDSP_zvma(&X, 1, &H, 1, &acc, 1, &acc, 1, n) } }
    ar[0] = dc; ai[0] = ny; vDSP_fft_zrip(LiveSpectra.fs, &acc, 1, LG, FFTDirection(kFFTDirection_Inverse))
    t.withMemoryRebound(to: DSPComplex.self, capacity: LB) { vDSP_ztoc(&acc, 1, $0, 2, n) }; memcpy(out, t + LB, LB * 4) }
  /** interleaved frames from the sound card (ch channels) */
  var inGain: Float = 1   // VolumeLink: puts back what the card's volume took off
  var inGlide = false; private var igNow: Float = 1, igTo: Float = 1, igLeft = 0   // card 1.4: a change of inGain glides over 10 ms
  private(set) var fed = 0, pulled = 0   // frames in and out, for the log
  func feed(_ x: UnsafePointer<Float>, _ ch: Int, _ frames: Int) { fed += frames; let want = inGain; if want != igTo { igTo = want; igLeft = inGlide ? 480 : 0; if !inGlide { igNow = want } }
    for i in 0..<frames { if igLeft > 0 { igNow += (igTo - igNow) / Float(igLeft); igLeft -= 1; if igLeft == 0 { igNow = igTo } }; let ig = igNow
      for c in 0..<LCH { let v = c < ch ? (ig == 1 ? x[i * ch + c] : max(-1.5, min(1.5, x[i * ch + c] * ig))) : 0; hist[c * Self.N + LB + fill] = v; seenRing[c * 32768 + (seenPos & 32767)] = v; if abs(v) > inPk[c] { inPk[c] = abs(v) } }
      seenPos += 1; fill += 1; if fill == LB { fill = 0; block() } } }
  private var wide = LCH   // how many channels are worked out now
  private func block() { let P = Self.P, N = Self.N
    os_unfair_lock_lock(&lk); let sM = next, sS = nextS, w0 = wr; if nextU !== u { swap(&u, &nextU); nextU = u }; os_unfair_lock_unlock(&lk)
    source(); let s = mode == 1 ? sS ?? sM : sM; meters(s); solidBlock(s)
    if solW > 0 || solRun > 0 { wide = TCH } else if solFlush > 0 { solFlush -= 1; for c in LCH..<TCH { memset(hist + c * N + LB, 0, LB * 4) } } else { wide = LCH }
    let wet = quiet <= 200 && tail.block(hist + LB, N, s?.tail)
    if quiet > 200 { for k in 0..<LB { let q = ((w0 + k) & (Self.RN - 1)) * 2; ring[q] = 0; ring[q + 1] = 0 }; if let s { cur = s }; os_unfair_lock_lock(&lk); wr = w0 + LB; os_unfair_lock_unlock(&lk); return }   // 2 s of silence: nothing to work out
    slot = (slot + P - 1) % P
    for c in 0..<wide { let h = hist + c * N; var z = DSPSplitComplex(realp: xr + (c * P + slot) * LB, imagp: xi + (c * P + slot) * LB)
      h.withMemoryRebound(to: DSPComplex.self, capacity: LB) { vDSP_ctoz($0, 2, &z, 1, vDSP_Length(LB)) }; vDSP_fft_zrip(LiveSpectra.fs, &z, 1, LG, FFTDirection(kFFTDirection_Forward)); memcpy(h, h + LB, LB * 4) }
    guard let s else { return }
    let old = cur ?? s; var pk: Float = 0
    let vt = mode == 0 ? vol : mode == 1 ? volS : volNow, vdt = volD, skip = dryRun > 12 * BK
    for e in 0..<2 { if skip { memset(w + e * LB, 0, LB * 4) } else { conv(s, e, w + e * LB) }; if old !== s && !skip { conv(old, e, w + (2 + e) * LB); for k in 0..<LB { let f = Float(k) / Float(LB); w[e * LB + k] = w[e * LB + k] * f + w[(2 + e) * LB + k] * (1 - f) } }
      if wet { vDSP_vadd(w + e * LB, 1, tail.out + e * LB, 1, w + e * LB, 1, vDSP_Length(LB)) }
      for k in 0..<LB { w[e * LB + k] = w[e * LB + k] * (volNow + (vt - volNow) * Float(k) / Float(LB)) + (e == 0 ? dryL : dryR)[k] * (volDNow + (vdt - volDNow) * Float(k) / Float(LB)) }
      var m: Float = 0; vDSP_maxmgv(w + e * LB, 1, &m, vDSP_Length(LB)); pk = max(pk, m) }
    volNow = vt; volDNow = vdt; for e in 0..<2 { var q: Float = 0; vDSP_svesq(w + e * LB, 1, &q, vDSP_Length(LB)); eOut += q; var m: Float = 0; vDSP_maxmgv(w + e * LB, 1, &m, vDSP_Length(LB)); weigh(w + e * LB, m, q) }; watchLevel()
    peak = max(peak, pk); for k in 0..<LB { let q = ((w0 + k) & (Self.RN - 1)) * 2; ring[q] = w[k]; ring[q + 1] = w[LB + k] }
    cur = s
    os_unfair_lock_lock(&lk); wr = w0 + LB; os_unfair_lock_unlock(&lk) }
  /** frames for the headphones, at THEIR rate; l/r written every `stride` */
  func pull(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ stride: Int, _ frames: Int, _ outRate: Double) { pulled += frames
    os_unfair_lock_lock(&lk); let have = wr, al = alignAt; alignAt = 0; os_unfair_lock_unlock(&lk)
    let base = 48000 / outRate, target = (GAME ? 256 : 1536) + 1.5 * Double(frames) * base + extra + lump, full = Double(have) - rd
    if primed && full > target + (GAME && lump == 0 ? 1440 : 9600) { primed = false; jumps += 1 }
    let top = target + (lump > 0 ? Self.HALF : 0)
    if al > 0, Double(al) > top + 64 { primed = true; rd = min(Double(al) - 512, Double(al) - top + alignMs * 48); avg = target }
    if !primed { if Double(have) < top + 64 || (have == lastHave) { for i in 0..<frames { l[i * stride] = 0; r[i * stride] = 0 }; lastHave = have; return }
      primed = true; rd = Double(have) - top; avg = target }
    lastHave = have; clean += Double(frames) / outRate; if extra > 0 && clean > 120 { clean = 0; extra = max(0, extra - 240) }
    avg += ((Double(have) - rd) - avg) * (GAME ? 0.005 : 0.02); adj = max(-0.0015, min(0.0015, (avg - target) / target * 0.002)); fillMs = avg / 48
    let step = still ? base : base * (1 + adj)
    for i in 0..<frames { let ip = Int(rd)
      if ip + 17 >= have { primed = false; ranDry(); for j in i..<frames { l[j * stride] = 0; r[j * stride] = 0 }; return }
      let f = Float((rd - Double(ip)) * 256), p = Int(f), u = f - Float(p), a = tab + p * 32, b = a + 32; var x: Float = 0, y: Float = 0
      for k in 0..<32 { let c = a[k] + u * (b[k] - a[k]), q = ((ip + k - 15) & (Self.RN - 1)) * 2; x += c * ring[q]; y += c * ring[q + 1] }
      l[i * stride] = x; r[i * stride] = y; if abs(x) > outPk[0] { outPk[0] = abs(x) }; if abs(y) > outPk[1] { outPk[1] = abs(y) }
      rd += step } }
  var vol: Float = 1; private var volNow: Float = 1, volDNow: Float = 1   // ★ the panel's Volume
  private var lastHave = 0; var still = false   // still: the test's fixed resampler
}

/** ★ 12-27 THE ROOM FILE (Stuart: "get that running in the menu bar"): what Steer's "Send to VibeSurround" writes and VibeSurround plays — the filters BEFORE
 *  the bass and highs sliders, which the player adds itself. */
struct RoomFile: Codable {
  struct Side: Codable { var fir: Data, tail: TailSet?, lv: [Float]
    func spectra(_ bass: Double, _ highs: Double, clear cl: Bool, away: Double = 0, up: Bool = false, voice: Bool = false, vroom: Double = 1, dlg: Double = 0) -> LiveSpectra {
      let f = fir.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }, sh = { (x: [Float]) in LiveSpectra.shelf(LiveSpectra.shelf(cl ? LiveSpectra.clear(x) : up ? LiveSpectra.clearUp(x) : x, 100, bass, high: false), 2400, highs, high: true) }
      var a = (0..<f.count / LNF).map { sh(Array(f[$0 * LNF..<($0 + 1) * LNF])) }; a = LiveSpectra.away(LiveSpectra.phantoms(a, sh), away)
      if voice || vroom < 1 { a = LiveSpectra.voice(a, voice ? (4...5).map { let x = Array(f[$0 * LNF..<($0 + 1) * LNF]); return cl ? LiveSpectra.clear(x) : LiveSpectra.clearUp(x) } : [a[4], a[5]], room: vroom, even: voice) }   // last: the spots between are made from the untouched centre
      if voice && cl { a = LiveSpectra.forward(a) }; if cl { a = LiveSpectra.inStep(LiveSpectra.dialogue(a, dlg)) }
      let s = LiveSpectra(a); s.lv = lv
      if var t = tail { if t.g != 0 && (cl || bass != 0 || highs != 0) { t.ex = sh(t.ex + [Float](repeating: 0, count: max(0, min(512, LiveTail.XN - t.ex.count)))) }; s.tail = t }; return s } }
  var v = 1, made: Date, about: String, sur: Side, st: Side, up: [UpFeed], foldC: Bool
  var steady: Bool, strict: Float, spread: Float, spreadH: Float, doubled: Bool
  var vol: Double, stereoUp: Bool, big: Bool, bass: Double, highs: Double, sbass: Double, solid: Bool?, away: Double?, room: [Float]?, shighs: Double?, voices: Bool?, vroom: Double?, avoices: Bool?, avroom: Double?, avol: Double?, dlg: Double? = nil
  var name: String? = nil, base: String? = nil, head: String? = nil, curves: [[Double]]? = nil, centre: Bool? = nil   // ★ 12-29 his own rooms: "" = Default, nil = not saved (base: the room it began as); the rest is what Settings needs to open it again
  func statics() { if let r = room { LiveSpectra.room = r }; VibeUpmix51.steadyHeights = steady; VibeUpmix51.heightStrict = strict; VibeUpmix51.spreadMax = spread; VibeUpmix51.spreadMaxH = spreadH; VibeUpmix51.doubled = doubled }
  static var url: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/VibeSurround/Room.vibesurround") }
  static func read(_ u: URL) -> RoomFile? { (try? Data(contentsOf: u)).flatMap { try? PropertyListDecoder().decode(RoomFile.self, from: $0) } }
  func write(_ u: URL) throws { try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); let e = PropertyListEncoder(); e.outputFormat = .binary; try e.encode(self).write(to: u, options: .atomic) }
}
/** ★★★ 12-29 YOUR OWN ROOMS (Stuart: "save users own custom room and allow users to have multiple rooms they can switch between"): a file each, named by its name, whole: the filters the menu app plays and the
 *  settings the window opens. Default is built in and cannot be written over. A change nobody saved is kept too, as one more room, so switching never loses it. */
enum Rooms { static let DEF = "Default", UNS = "Unsaved changes"
  static var home: URL { ProcessInfo.processInfo.environment["VS_ROOMS"].map { URL(fileURLWithPath: $0) } ?? RoomFile.url.deletingLastPathComponent() }   // (tests keep theirs elsewhere)
  static var now: URL { home.appendingPathComponent("Room.vibesurround") }; static var unsaved: URL { home.appendingPathComponent("Unsaved.vibesurround") }; static var dir: URL { home.appendingPathComponent("Rooms") }
  static func url(_ n: String) -> URL { dir.appendingPathComponent(n + ".vibesurround") }
  static func names() -> [String] { ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "vibesurround" }.map { $0.deletingPathExtension().lastPathComponent }.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
  static var hasUnsaved: Bool { FileManager.default.fileExists(atPath: unsaved.path) }
  /** a name a file can have; nil: not one we can use */
  static func clean(_ s: String) -> String? { let t = String(s.map { "/:\n\r\t".contains($0) ? "-" : $0 }).trimmingCharacters(in: .whitespaces), n = String(t.prefix(60)).trimmingCharacters(in: .whitespaces); return n.isEmpty || n.hasPrefix(".") || [DEF, UNS].contains { $0.caseInsensitiveCompare(n) == .orderedSame } ? nil : n }
  static func has(_ n: String) -> Bool { names().contains { $0.caseInsensitiveCompare(n) == .orderedSame } }
  /** the built-in room: the app's, or the app Settings lives in */
  static let standard: RoomFile? = (Bundle.main.url(forResource: "Room", withExtension: "vibesurround") ?? Optional(Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Room.vibesurround"))).flatMap(RoomFile.read)
  static func open(_ n: String?) -> RoomFile? { guard let n else { var f = RoomFile.read(unsaved); f?.name = nil; return f }; if n.isEmpty { return standard }; var f = RoomFile.read(url(n)); f?.name = n; return f }
  /** which room is on: rooms from before names are Default if they are the same sound */
  static func current() -> String? { guard let f = RoomFile.read(now) else { return "" }; if let n = f.name { return n.isEmpty || has(n) ? n : nil }; if f.base == nil, let s = standard, s.sur.fir == f.sur.fir, s.st.fir == f.st.fir { return "" }; return nil } }
/** ★★★ 12-29 1.28 ONE LISTENER ONLY (Stuart, AirPods off and on again: "broken up and slow … opened the settings it cleaned up, closed … went to shit again"): headphones that vanish can keep our
 *  old callback, and when they come back it pulls beside the new one, each taking half the sound (17 gaps a second; made again on the bench with two). Each callback holds its own gate, shut as it is let go. */
/* ★★★ 12-29 1.37 NOTHING IS RECORDED (Stuart: "the mic icon itself is annoying ... plus it also hides if an app is genuinely sneakily trying to use the mic"): card 2.0 has no input. It writes
 *  the sound into memory we made and named to it; the card gives it only to programs signed by us. Layout = SteerShare.h in the card: change both or neither. An older card (its input still
 *  there) is read as before. Reading starts where its input stood, two buffers behind what the players write, and then goes on without a break: the same sound, the same delay. */
final class CardFeed { static let F = 16384, HEAD = 4096, RAW = 1 << 20
  private let p: UnsafeMutableRawPointer, ch: Int, bytes: Int, buf: UnsafeMutablePointer<Float>, card: AudioObjectID; private var at: Int64 = 0, on = false, epoch: UInt32 = 0; private(set) var jumps = 0, late = 0
  static func can(_ o: AudioObjectID) -> Bool { var a = CA.addr(0x5353_6872); return o != 0 && AudioObjectHasProperty(o, &a) }   // 'SShr'
  static func owner(_ o: AudioObjectID) -> Int32 { var a = CA.addr(0x5353_6872), n = UInt32(MemoryLayout<CFString?>.size); var v: Unmanaged<CFString>? = nil; guard AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr, let s = v?.takeRetainedValue() else { return 0 }; return Int32(s as String) ?? 0 }
  static func name(_ o: AudioObjectID, _ s: String) -> OSStatus { var a = CA.addr(0x5353_6872), v = s as CFString; return withUnsafeMutablePointer(to: &v) { AudioObjectSetPropertyData(o, &a, 0, nil, UInt32(MemoryLayout<CFString>.size), $0) } }
  /** the memory: made by us, named to the card, and the name taken away again at once so nobody else can open it */
  init?(_ card: AudioObjectID, _ ch: Int = 12, give: ((String) -> OSStatus)? = nil) { self.ch = ch; self.card = card; bytes = Self.HEAD + Self.F * ch * 4 + Self.RAW; let nm = "/vsr." + String(UInt64.random(in: .min ... .max), radix: 36)
    let um = umask(0); let fd = vsShmOpen(nm, O_RDWR | O_CREAT | O_EXCL, 0o666); umask(um); guard fd >= 0 else { return nil }; defer { close(fd); shm_unlink(nm) }
    guard ftruncate(fd, off_t(bytes)) == 0, let m = mmap(nil, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0), m != MAP_FAILED else { return nil }; p = m; buf = .allocate(capacity: 8192 * ch); buf.initialize(repeating: 0, count: 8192 * ch)
    let e = give?(nm) ?? Self.name(card, nm); guard e == noErr, p.load(as: UInt32.self) == 0x5653_7368, Int(p.load(fromByteOffset: 12, as: UInt32.self)) == ch, Int(p.load(fromByteOffset: 8, as: UInt32.self)) == Self.F else { return nil } }   // deinit gives the memory back
  deinit { munmap(p, bytes); buf.deallocate() }
  /* ★ 12-30 the undecoded side (SteerShare.h: rawEnd, rawFormat, rawRate, then 1 MB of bytes behind the sound) */
  private var rawAt: UInt64 = 0, rawKind: UInt32 = 0; var rawEnd: UInt64 { p.load(fromByteOffset: 56, as: UInt64.self) }; var rawGain: Float { p.load(fromByteOffset: 24, as: Float.self) }
  var rawBase: UInt64 = 0   // where the last one ended: never play its tail again
  func rawStart() { let e = rawEnd; rawAt = max(rawBase, e > 49152 ? e - 49152 : 0); rawKind = p.load(fromByteOffset: 64, as: UInt32.self) }   // the packets that came while we were getting ready
  /** whatever is new, in one or two pieces; true = some was missed or the format changed: begin afresh; nil = nothing new */
  func raw(_ go: (UnsafePointer<UInt8>, Int) -> Void) -> Bool? { let e = rawEnd; OSMemoryBarrier(); guard e != rawAt else { return nil }; let k = p.load(fromByteOffset: 64, as: UInt32.self); if e < rawAt || e - rawAt > UInt64(Self.RAW * 3 / 4) || k != rawKind { rawAt = e; rawKind = k; return true }
    let b = (p + Self.HEAD + Self.F * ch * 4).assumingMemoryBound(to: UInt8.self), n = Int(e - rawAt), a = Int(rawAt % UInt64(Self.RAW)), f = min(n, Self.RAW - a); go(b + a, f); if f < n { go(b, n - f) }; rawAt = e; return false }
  private static let perFrame = AudioGetHostClockFrequency() / 48000
  /** the sound's own thread: the next n frames; `out` = when this turn's output is due */
  func next(_ n: Int, _ out: UInt64) -> UnsafePointer<Float> { let N = min(n, 8192), zero = { () -> UnsafePointer<Float> in memset(self.buf, 0, N * self.ch * 4); return UnsafePointer(self.buf) }
    let end = p.load(fromByteOffset: 48, as: Int64.self); OSMemoryBarrier(); let ep = p.load(fromByteOffset: 20, as: UInt32.self); guard end > 0 else { on = false; return zero() }
    var s = 0.0, h = UInt64(0), g = Float(1), ok = false; for _ in 0..<4 { let a = p.load(fromByteOffset: 16, as: UInt32.self); OSMemoryBarrier(); s = p.load(fromByteOffset: 32, as: Double.self); h = p.load(fromByteOffset: 40, as: UInt64.self); g = p.load(fromByteOffset: 24, as: Float.self); OSMemoryBarrier(); if a & 1 == 0, a == p.load(fromByteOffset: 16, as: UInt32.self) { ok = true; break } }
    if ok { let want = Int64((s + (Double(out) - Double(h)) / Self.perFrame).rounded()) - Int64(2 * N); if !on || ep != epoch || abs(want - at) > 64 { if on { jumps += 1 }; at = want; epoch = ep; on = true } }   // one clock for both: it never drifts, so out by more than a hair is a restart
    guard on else { return zero() }; let a = at; at += Int64(N); guard a >= 0 else { return zero() }
    guard a + Int64(N) <= end, a >= end - Int64(Self.F - N) else { if a + Int64(N) > end { late += 1 }; return zero() }
    let q = (p + Self.HEAD).assumingMemoryBound(to: Float.self), i = Int(a % Int64(Self.F)), f = min(N, Self.F - i); memcpy(buf, q + i * ch, f * ch * 4); if f < N { memcpy(buf + f * ch, q, (N - f) * ch * 4) }
    if g != 1 { vDSP_vsmul(buf, 1, &g, buf, 1, vDSP_Length(N * ch)) }; return UnsafePointer(buf) } }
/** the one ear on the card, for the menu app, Settings and the tests: the memory when the card gives it, else its input as before. Silence is played into the card, which keeps its clock going. */
func hear(_ p: inout AudioDeviceIOProcID?, _ card: AudioObjectID, _ k: LiveCore, _ g: Gate?, _ f: CardFeed?) -> OSStatus { AudioDeviceCreateIOProcIDWithBlock(&p, card, nil) { _, i, _, oo, ot in
    let o = UnsafeMutableAudioBufferListPointer(oo); for b in o { if let m = b.mData { memset(m, 0, Int(b.mDataByteSize)) } }; if let g, !g.open { return }
    if let f { guard let b = o.first, b.mNumberChannels > 0 else { return }; let n = min(8192, Int(b.mDataByteSize) / 4 / Int(b.mNumberChannels)); k.feed(f.next(n, ot.pointee.mHostTime), 12, n); return }
    guard let b = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: i)).first, let m = b.mData, b.mNumberChannels > 0 else { return }
    let ch = Int(b.mNumberChannels); k.feed(m.assumingMemoryBound(to: Float.self), ch, Int(b.mDataByteSize) / 4 / ch) } }
/** shm_open takes its mode as a C variable argument, which Swift will not call */
private func vsShmOpen(_ n: String, _ f: Int32, _ m: mode_t) -> Int32 { typealias Fn = @convention(c) (UnsafePointer<CChar>, Int32, Int, Int, Int, Int, Int, Int, Int) -> Int32
  guard let s = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "shm_open") else { return -1 }; let o = unsafeBitCast(s, to: Fn.self)
  #if arch(arm64)
  return o(n, f, 0, 0, 0, 0, 0, 0, Int(m))   // Apple silicon: variable arguments go on the stack
  #else
  return o(n, f, Int(m), 0, 0, 0, 0, 0, 0)
  #endif
}

final class Gate { var open = true }
/** let a callback go: gate first, then the device; what the device would not let go is tried again later */
enum Procs { private static var left = [(AudioObjectID, AudioDeviceIOProcID)]()
  static func end(_ o: AudioObjectID, _ p: AudioDeviceIOProcID, _ g: Gate?) -> String? { g?.open = false; let a = AudioDeviceStop(o, p), b = AudioDeviceDestroyIOProcID(o, p); if b != noErr { left.append((o, p)) }; return a == noErr && b == noErr ? nil : "stop \(a), let go \(b)" }
  static func again() { left.removeAll { AudioDeviceStop($0.0, $0.1); return AudioDeviceDestroyIOProcID($0.0, $0.1) == noErr || !CA.all().contains($0.0) } } }
/** ★★ 12-28 1.25 THE SLIDERS IN SETTINGS ARE THE MENU'S (he listened with Settings open: Level +3 and Bass 0 there, +8 and +2.5 waiting in the menu for when it closed). Sent whenever one moves, as
 *  JSON; the room itself still goes with "Send to VibeSurround". */
struct Sliders: Codable, Equatable { var vol, avol, bass, highs, sbass, shighs, away, vroom, avroom, dlg: Double; var stereoUp, solid, voices, avoices: Bool }
let VS_SLIDERS = Notification.Name("net.vibesdr.vibesurround.sliders")
let VS_ROOM = Notification.Name("net.vibesdr.vibesurround.room"), VS_YIELD = Notification.Name("net.vibesdr.vibesurround.yield"), VS_BACK = Notification.Name("net.vibesdr.vibesurround.back")

/* ★★★ 12-27 THE MAC'S VOLUME = THE HEADPHONES' (Stuart: "the volume control on the mac controls an intermediate volume not the airpods"): the keys move our card's volume, which the
 * driver multiplies in; the headphones stood at 64 % underneath. Now the two follow each other, and what the card took off is put back (32-bit float: nothing is lost), so the
 * sound reaches the headphones whole. Only when the headphones HAVE a volume the Mac can set; else the card's own works as before.
 * ★★ 12-28 1.27 THE CRACKLE (Stuart: "when increasing the volume … there is an audible crackle"): the card stepped at once, the putting back came some ms later, so every step was a blip.
 * Card 1.4 takes nothing off while we ask (`whole`): nothing to put back. Headphones without a volume: the card's volume is done here, gliding. An older card: as before. */
final class VolumeLink { private var card = AudioObjectID(0), out = AudioObjectID(0), core: LiveCore?, blocks = [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)](), last: Float = -1; private(set) var linked = false, isWhole = false, even = false
  /* ★ 12-29 1.33 AN EVEN VOLUME (Stuart: "all quiet until about 2/3 then suddenly all the control is in the last 1/3"): the AirPods' slider is −100…0 dB in a straight line, 6 dB a key
   *  press, so half way is −50. On such headphones OUR slider uses their top half (−50…0, 3 dB a press) and falls to nothing under a tenth. Others: slider = slider, as before.
   *  `last` is on the card's scale. The headphones round to 1/127, so what they answer counts only from 0.02. */
  static func toPhones(_ v: Float, _ even: Bool) -> Float { !even ? v : v >= 0.1 ? 0.5 + 0.5 * v : max(0, v) * 5.5 }
  static func toCard(_ w: Float, _ even: Bool) -> Float { !even ? w : w >= 0.55 ? min(1, 2 * w - 1) : max(0, w) / 5.5 }
  private static func steep(_ o: AudioObjectID) -> Bool { for e in [UInt32(0), 1] { var a = CA.addr(kAudioDevicePropertyVolumeScalarToDecibels, kAudioObjectPropertyScopeOutput), x: Float32 = 0.5, z = UInt32(4); a.mElement = e
    if AudioObjectHasProperty(o, &a), AudioObjectGetPropertyData(o, &a, 0, nil, &z, &x) == noErr { return x < -40 } }; return false }
  static let VOL = AudioObjectPropertySelector(0x766d_7663)   // 'vmvc': the one the sound menu moves
  private func vol(_ o: AudioObjectID) -> Float? { CA.get(o, Self.VOL, Float32(0), kAudioObjectPropertyScopeOutput) }
  private func mute(_ o: AudioObjectID) -> UInt32 { CA.get(o, kAudioDevicePropertyMute, UInt32(0), kAudioObjectPropertyScopeOutput) ?? 0 }
  func start(_ c: AudioObjectID, _ o: AudioObjectID, _ k: LiveCore) { stop(); card = c; out = o; core = k; let sc = kAudioObjectPropertyScopeOutput
    guard UserDefaults.standard.object(forKey: "volLink") as? Bool ?? true else { return }   // tried on the real card 12-27: keys, crown, mute, zero
    if CA.settable(o, Self.VOL, sc), CA.settable(c, Self.VOL, sc), let w = vol(o) { linked = true; even = Self.steep(o); let v = Self.toCard(w, even); CA.set(c, Self.VOL, v, sc); CA.set(c, kAudioDevicePropertyMute, mute(o), sc); last = v }   // the card takes the headphones' volume, never the other way: no jump
    if CA.canWhole(c) { if !linked { k.inGain = off(); Thread.sleep(forTimeInterval: 0.03) }; isWhole = CA.whole(c, true); if !isWhole { CA.whole(c, false); k.inGain = 1 }; k.inGlide = isWhole }   // our own volume first, then the card's goes: quiet for a moment, never loud
    guard linked || isWhole else { return }; whole()
    for x in linked ? [c, o] : [c] { for s in [Self.VOL, kAudioDevicePropertyMute] { var a = CA.addr(s, sc); let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.moved(x, s) }
      if AudioObjectAddPropertyListenerBlock(x, &a, DispatchQueue.main, b) == noErr { blocks.append((x, a, b)) } } } }
  /** once a second: the card (restarted, say) must still be leaving the sound whole */
  func check() -> Bool { guard isWhole, !CA.isWhole(card) else { return true }; isWhole = CA.whole(card, true); core?.inGlide = isWhole; whole(); return false }
  private func off() -> Float { let dB = CA.get(card, kAudioDevicePropertyVolumeDecibels, Float32(0), kAudioObjectPropertyScopeOutput) ?? 0; return dB <= -63.9 ? 0 : powf(10, min(0, dB) / 20) }
  private func moved(_ x: AudioObjectID, _ s: AudioObjectPropertySelector) { guard linked else { if isWhole { whole() }; return }; let y = x == card ? out : card, sc = kAudioObjectPropertyScopeOutput
    if s == Self.VOL { guard let n = vol(x) else { return }; let v = x == card ? n : Self.toCard(n, even), t = x == card ? Self.toPhones(v, even) : v
      if abs(v - last) > (x == card || !even ? 0.004 : 0.02) { last = v; if let w = vol(y), abs(w - t) > 0.004 { CA.set(y, Self.VOL, t, sc) } }; whole() }
    else if mute(x) != mute(y) { CA.set(y, kAudioDevicePropertyMute, mute(x), sc) } }
  private func whole() { let g = off(); core?.inGain = g == 0 ? 0 : isWhole ? (linked ? 1 : g) : linked ? 1 / g : 1 }
  func stop() { for (o, a, b) in blocks { var a = a; AudioObjectRemovePropertyListenerBlock(o, &a, DispatchQueue.main, b) }; blocks = []; linked = false; if isWhole { isWhole = false; CA.whole(card, false); core?.inGlide = false }; core?.inGain = 1 } }

/** what happened, for finding faults: Application Support/VibeSurround/log.txt, the last ~200 KB */
func vlog(_ t: String) { let u = Rooms.home.appendingPathComponent("log.txt"), f = DateFormatter(); f.dateFormat = "dd/MM HH:mm:ss.SSS"; let l = Data((f.string(from: Date()) + "  " + t + "\n").utf8)
  if let n = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? Int, n > 200_000 { try? FileManager.default.removeItem(at: u) }
  if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(l); try? h.close() } else { try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? l.write(to: u) } }

/** ★★ 12-29 2.0.14 A VOLUME TRIM FOR EACH APP (Stuart: "Atmos music needs it higher" · "-6 - -10 for movies which is odd as normally movies are mastered quieter"): a film's peaks fill every speaker at once and its LFE plays
 *  10 dB up, Atmos music leaves room. macOS says who plays into our card, without asking for anything (14.2 and later; before that, and for programs without a face, the trim stays as it is).
 *  The menu bar app owns the trims ("trims" in its settings); Settings only reads them, so closing it can never write a film's trim over Music's. */
final class WhoPlays { static let MUSIC = "com.apple.Music", APP = "net.vibesdr.vibesurround"
  static let ALL = "*"   // after "Reset all trims": every app without its own is at 0 too, films as well (Stuart 12-30: "a reset button to reset all trims to 0")
  static func first(_ id: String) -> Double { id == MUSIC ? 0 : -8 }
  static func trim(_ t: [String: Double], _ id: String) -> Double { min(max(t[id] ?? t[ALL] ?? first(id), TRIMS.lowerBound), TRIMS.upperBound) }
  static func stereo(_ t: [String: Double], _ id: String) -> Double { min(max(t[id] ?? 0, TRIMS.lowerBound), TRIMS.upperBound) }
  /** a browser plays through a helper: the app he sees is the one that counts */
  static func face(_ b: String) -> String { if b.hasPrefix("com.apple.WebKit") { return "com.apple.Safari" }; if b == "org.mozilla.plugincontainer" { return "org.mozilla.firefox" }; if let r = b.range(of: ".helper") { return String(b[..<r.lowerBound]) }; return b }
  /** the one that has just begun; else the same as before while it goes on; else whoever is left */
  static func choose(_ now: [String], _ was: [String], _ cur: String) -> String { now.first { !was.contains($0) } ?? (now.contains(cur) ? cur : now.first ?? cur) }
  /** ★ 12-30 what holds its picture for us, or has none: everything else that plays is taken for a game (Steam, CrossOver and the like have no name we could know) */
  static let WATCHED = ["com.apple.Music", "com.apple.TV", "com.apple.QuickTimePlayerX", "com.apple.podcasts", "com.apple.finder", "com.apple.Photos", "com.apple.FinalCut", "com.apple.logic10", "com.spotify.client", "org.videolan.vlc", "com.colliderli.iina", "io.mpv", "com.firecore.infuse", "tv.plex.", "com.plexapp.", "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "org.mozilla.", "com.brave.Browser", "company.thebrowser.", "com.operasoftware.", "com.vivaldi.", "com.netflix.", "com.amazon.aiv", "com.disney.", "com.tidal.", "com.vibesdr.", "net.vibesdr."]
  static func game(_ id: String) -> Bool { !WATCHED.contains { id.hasPrefix($0) } }
  /** only games are playing: one film or song among them and nothing is hurried */
  private(set) var games = false
  private(set) var id: String; private(set) var music = false   /* Apple Music is playing now (its surround is Atmos) */; private var was: [String] = [], faces: [Int32: String] = [:]
  init(_ id: String) { self.id = id }
  static func name(_ id: String) -> String { NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id }
  private static func list(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ sc: AudioObjectPropertyScope) -> [AudioObjectID] { var a = AudioObjectPropertyAddress(mSelector: s, mScope: sc, mElement: 0), n: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(o, &a, 0, nil, &n) == noErr, n >= 4 else { return [] }; var v = [AudioObjectID](repeating: 0, count: Int(n) / 4); return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? Array(v.prefix(Int(n) / 4)) : [] }
  /** true when another app has taken over */
  func look(_ card: AudioObjectID) -> Bool { guard card != 0 else { return false }; var now = [String](), seen: [Int32: String] = [:]
    for p in Self.list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal) where (CA.get(p, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0 {
      let pid = CA.get(p, kAudioProcessPropertyPID, Int32(0)) ?? 0; guard pid > 0, pid != getpid(), Self.list(p, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput).contains(card) else { continue }
      let f = faces[pid] ?? { let b = Self.face(CA.str(p, kAudioProcessPropertyBundleID)); return !b.isEmpty && !b.hasPrefix("net.vibesdr.") && NSRunningApplication.runningApplications(withBundleIdentifier: b).contains { $0.activationPolicy == .regular } ? b : "" }(); seen[pid] = f
      if !f.isEmpty, !now.contains(f) { now.append(f) } }
    music = now.contains(Self.MUSIC); faces = seen; games = !seen.isEmpty && now.allSatisfy(Self.game); let n = Self.choose(now, was, id); was = now; guard n != id else { return false }; id = n; return true } }
