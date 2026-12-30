/* ★★★ 12-30 THE RECEIVER (Stuart: "I want V1 to do it proper" · "present as a proper bitstream input like a real AV receiver"): a player that passes Dolby through hands our card the
 * undecoded stream. The card gives us the bytes; here they are unpacked (IEC 61937), named, decoded to 12 channels and fed to the same engine and the same room as ever.
 * Atmos: OpenJOC (Apache 2.0) places the objects among the room's 12 speakers. Plain Dolby Digital / Plus: macOS's own decoder. The room is NOT changed by any of this. */
import AudioToolbox
import CoreAudio
import Foundation
import OSLog

/** what is coming in, for the front panel and for the upmix: `kind` 0 = nobody said, 1 = Atmos (never add to it), 2 = a mix with only these channels, 3 = stereo or mono */
struct Input: Equatable { var kind = 0, name = "", chans = 0, lfe = false, kbps = 0, rate = 48000, raw = false, codec = "", tag = 0, mode = -1   // mode: Dolby's own number for which speakers (6 = quad), -1 nobody said. tag: the loudness the film says it has, -dB; the decoder takes 31 - tag dB off
  /** can this be what the engine hears? (0 = surround is really coming in, 1 and 2 = only L and R) */
  func fits(_ mode: Int) -> Bool { mode == 0 ? kind != 3 : kind == 3 || kind == 1 }
  /** "5.1", "7.1", "2.0" */
  var layout: String { chans == 0 ? "" : lfe ? "\(chans - 1).1" : "\(chans).0" }
  /** which of our 12 speakers the source itself has */
  var lit: [Bool] { var v = [Bool](repeating: false, count: 12); guard chans > 0 else { return v }; if chans <= 6, mode > 0 { v[0] = mode != 1; v[1] = mode != 1; v[2] = mode & 1 == 1; v[3] = lfe; v[4] = mode >= 4; v[5] = mode >= 4; return v }; let n = chans - (lfe ? 1 : 0); v[3] = lfe
    if n == 1 { v[2] = true; return v }; v[0] = true; v[1] = true; if n == 3 || n >= 5 { v[2] = true }; if n >= 4 { v[4] = true; v[5] = true }; if n >= 7 { v[6] = true; v[7] = true }; return v } }

/** a Dolby frame's own header: what a real receiver reads to light its display */
enum DolbyHead { struct Bits { let p: UnsafePointer<UInt8>, n: Int; var i = 0; mutating func take(_ k: Int) -> Int { var v = 0; for _ in 0..<k { v = v << 1 | (i < n * 8 ? Int(p[i >> 3] >> (7 - UInt8(i & 7))) & 1 : 0); i += 1 }; return v } }
  static let FULL = [2, 1, 2, 3, 3, 4, 4, 5]
  /** size of the frame at p, and what it says; nil: not a Dolby frame */
  static func frame(_ p: UnsafePointer<UInt8>, _ n: Int) -> (bytes: Int, plus: Bool, extra: Bool, ch: Int, lfe: Bool, rate: Int, tag: Int, mode: Int)? { guard n > 7, p[0] == 0x0B, p[1] == 0x77 else { return nil }; let id = Int(p[5] >> 3); var b = Bits(p: p, n: n); _ = b.take(16)
    if id > 10 { let t = b.take(2); _ = b.take(3); let z = (b.take(11) + 1) * 2, f = b.take(2); let r = f == 3 ? [24000, 22050, 16000, 0][b.take(2)] : { _ = b.take(2); return [48000, 44100, 32000][f] }(); let a = b.take(3), l = b.take(1) == 1; _ = b.take(5); return (z, true, t == 1, FULL[a], l, r, b.take(5), a) }
    _ = b.take(16); let f = b.take(2), c = b.take(6); guard f < 3, c < 38 else { return nil }; let k = [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512, 576, 640][c >> 1], z = f == 0 ? 4 * k : f == 2 ? 6 * k : 2 * (320 * k * 1000 / 147000 + (c & 1)); _ = b.take(8); let a = b.take(3)
    if a & 1 == 1 && a != 1 { _ = b.take(2) }; if a & 4 == 4 { _ = b.take(2) }; if a == 2 { _ = b.take(2) }; let l = b.take(1) == 1; return (z, false, false, FULL[a], l, [48000, 44100, 32000][f], b.take(5), a) }
  /** one packet, which may hold a second frame with the rears of a 7.1 */
  static func look(_ p: UnsafePointer<UInt8>, _ n: Int) -> Input? { guard let a = frame(p, n), a.bytes <= n else { return nil }; var ch = a.ch + (a.lfe ? 1 : 0), at = a.bytes, plus = a.plus; while at < n, let b = frame(p + at, n - at), b.bytes > 0 { if b.extra { ch = max(ch, 8) }; if b.plus { plus = true }; at += b.bytes }   // a disc's 7.1: a Dolby Digital core, the rears in a Plus frame behind it
    let blocks = 1536.0; return Input(kind: ch <= 2 ? 3 : 2, name: plus ? "Dolby Digital Plus" : "Dolby Digital", chans: ch, lfe: a.lfe, kbps: Int((Double(min(at, n) * 8) * Double(a.rate) / blocks / 1000).rounded()), rate: a.rate, raw: true, codec: plus ? "DD+" : "DD", tag: a.tag == 0 ? 31 : a.tag, mode: a.mode) } }

/** bytes in, 12 channels out. One thread only. `out`: interleaved, how many channels, how many frames */
final class DolbyIn { private var hold = [UInt8](), joc: OpaquePointer?, conv: AudioConverterRef?, convFor = "", isJoc: Bool?, tried = 0
  private(set) var dts: UInt64 = 0   // when DTS last came: we cannot decode it, and the panel says so instead of staying silent about it
  private(set) var input = Input(), packets = 0, refused = 0, delay = 0, worst = 0.0, pauses = 0; private let mapped = UnsafeMutablePointer<Float>.allocate(capacity: 12 * 8192), pcm = UnsafeMutablePointer<Float>.allocate(capacity: 12 * 8192)
  private var pk = [UInt8](), pkDesc = AudioStreamPacketDescription()
  deinit { if joc != nil { openjoc_decoder_destroy(joc) }; if let conv { AudioConverterDispose(conv) }; mapped.deallocate(); pcm.deallocate() }
  /** a seek, another song, a break: nothing of the old one may leak into the new */
  func reset() { hold.removeAll(keepingCapacity: true); if joc != nil { openjoc_decoder_destroy(joc); joc = nil }; if let conv { AudioConverterDispose(conv); self.conv = nil }; convFor = ""; isJoc = nil; tried = 0; delay = 0 }
  func push(_ p: UnsafePointer<UInt8>, _ n: Int, _ out: (UnsafePointer<Float>, Int, Int) -> Void) { hold.append(contentsOf: UnsafeBufferPointer(start: p, count: n))
    var i = 0; let c = hold.count; var need = false
    while i + 8 <= c { if !(hold[i] == 0x72 && hold[i + 1] == 0xF8 && hold[i + 2] == 0x1F && hold[i + 3] == 0x4E) { i += 2; continue }
      let t = Int(hold[i + 4]) & 31, l = Int(hold[i + 6]) | Int(hold[i + 7]) << 8, z = t == 21 ? l : l / 8   // DD+ gives its length in bytes, the rest in bits
      if t == 3 { pauses += 1 }; if t == 11 || t == 12 || t == 13 { dts = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }; guard t == 21 || t == 1, z > 8, z <= 24568 else { i += 8; continue }; if i + 8 + (z + 1) / 2 * 2 > c { need = true; break }
      pk.removeAll(keepingCapacity: true); let a = i + 8; for j in 0..<(z + 1) / 2 { pk.append(hold[a + 2 * j + 1]); pk.append(hold[a + 2 * j]) }; if pk.count > z { pk.removeLast() }
      let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); packet(out); worst = max(worst, Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 1e6); i = a + (z + 1) / 2 * 2 }
    if !need && i > c - 8 { i = max(i, c - 6) & ~1 }; hold.removeFirst(min(i, c)) }
  private func packet(_ out: (UnsafePointer<Float>, Int, Int) -> Void) { packets += 1; guard var h = pk.withUnsafeBufferPointer({ DolbyHead.look($0.baseAddress!, $0.count) }) else { refused += 1; return }
    if h.codec != input.codec || h.chans != input.chans || h.mode != input.mode { isJoc = nil; tried = 0 }
    if h.codec == "DD+", isJoc != false { atmos(&h, out) } else { isJoc = false }
    if isJoc == true { h.kind = 1; h.name = "Dolby Atmos" }; if isJoc == false { plain(h, out) }; if isJoc != nil { input = h } }
  private func atmos(_ h: inout Input, _ out: (UnsafePointer<Float>, Int, Int) -> Void) {
    if isJoc == nil { var k: OpaquePointer?, c = OPENJOC_CLASSIFICATION_UNKNOWN; if openjoc_classifier_create(&k) == OPENJOC_STATUS_OK { for _ in 0..<2 where c == OPENJOC_CLASSIFICATION_UNKNOWN { _ = openjoc_classifier_send_chunk(k, pk, pk.count, &c) }; if c == OPENJOC_CLASSIFICATION_UNKNOWN { _ = openjoc_classifier_finish(k, &c) }; openjoc_classifier_destroy(k) }
      isJoc = c == OPENJOC_CLASSIFICATION_CONFIRMED_JOC; if isJoc == false { return }; if let conv { AudioConverterDispose(conv); self.conv = nil } }
    if joc == nil { var g = openjoc_decoder_config(); openjoc_decoder_config_init_v1_7(&g); g.render_mode = UInt32(OPENJOC_RENDER_SPEAKER.rawValue); let e = "7.1.4".withCString { s -> openjoc_status in g.speaker_layout = s; return openjoc_decoder_create(&g, &joc) }; if e != OPENJOC_STATUS_OK { joc = nil; isJoc = false; return } }
    let e = openjoc_decoder_send_packet(joc, pk, pk.count, Int64.min, 0)
    if e != OPENJOC_STATUS_OK && e != OPENJOC_STATUS_NEED_MORE_INPUT && e != OPENJOC_STATUS_FRAME_AVAILABLE && e != OPENJOC_STATUS_OUTPUT_PENDING { refused += 1; tried += 1; openjoc_decoder_destroy(joc); joc = nil; if tried > 8 { isJoc = nil; tried = 0 }; return }   // start it afresh on the next packet
    while true { var f = openjoc_pcm_frame(); openjoc_pcm_frame_init(&f); let r = openjoc_decoder_receive_frame(joc, &f); guard r == OPENJOC_STATUS_OK || r == OPENJOC_STATUS_FRAME_AVAILABLE, f.sample_count > 0, let d = f.data else { break }
      let n = min(8192, f.sample_count); guard f.channel_count == 12 else { refused += 1; break }; if delay == 0 { var o = openjoc_output_info(); openjoc_output_info_init(&o); if openjoc_decoder_get_output_info(joc, &o) == OPENJOC_STATUS_OK { delay = Int(o.latency_samples) } }
      for i in 0..<n { let s = d + i * 12, q = mapped + i * 12; q[0] = s[0]; q[1] = s[1]; q[2] = s[2]; q[3] = s[3]; q[4] = s[6]; q[5] = s[7]; q[6] = s[4]; q[7] = s[5]; q[8] = s[8]; q[9] = s[9]; q[10] = s[10]; q[11] = s[11] }   // theirs: rears before sides
      tried = 0; out(mapped, 12, n) } }
  /** Dolby Digital, and Plus without Atmos: macOS decodes these itself */
  private func plain(_ h: Input, _ out: (UnsafePointer<Float>, Int, Int) -> Void) { let key = h.codec + "\(h.chans) \(h.rate) \(h.mode) \(h.lfe)"; let m = h.chans <= 2 ? 2 : h.chans <= 6 ? 6 : 8
    if conv == nil || key != convFor { if let conv { AudioConverterDispose(conv); self.conv = nil }; convFor = key
      var a = AudioStreamBasicDescription(mSampleRate: Double(h.rate), mFormatID: h.codec == "DD+" ? kAudioFormatEnhancedAC3 : kAudioFormatAC3, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1536, mBytesPerFrame: 0, mChannelsPerFrame: UInt32(h.chans <= 2 ? h.chans : m), mBitsPerChannel: 0, mReserved: 0)
      var b = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: UInt32(4 * m), mFramesPerPacket: 1, mBytesPerFrame: UInt32(4 * m), mChannelsPerFrame: UInt32(m), mBitsPerChannel: 32, mReserved: 0)
      // ★★ 12-30 (Money, quad with a sub, from VLC): told the true count, macOS dropped the sub of a 4.1, 3.1 and 2.1 and BOTH REARS of a 4.0. Told six, it gives each speaker its own and silence for the rest
      guard AudioConverterNew(&a, &b, &conv) == noErr, let conv else { refused += 1; return }
      var l = AudioChannelLayout(); l.mChannelLayoutTag = m == 2 ? kAudioChannelLayoutTag_Stereo : m == 6 ? kAudioChannelLayoutTag_MPEG_5_1_A : kAudioChannelLayoutTag_MPEG_7_1_C; AudioConverterSetProperty(conv, kAudioConverterOutputChannelLayout, UInt32(MemoryLayout<AudioChannelLayout>.size), &l)
      }   // ours: L R C LFE Ls Rs Lb Rb
    guard let conv else { refused += 1; return }; given = false; var n = UInt32(8192), l = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: UInt32(m), mDataByteSize: UInt32(8192 * m * 4), mData: pcm))
    let e = AudioConverterFillComplexBuffer(conv, { _, k, b, d, u in let me = Unmanaged<DolbyIn>.fromOpaque(u!).takeUnretainedValue(); if me.given { k.pointee = 0; return 1 }; me.given = true; k.pointee = 1
      me.pk.withUnsafeMutableBufferPointer { q in b.pointee.mBuffers.mData = UnsafeMutableRawPointer(q.baseAddress!); b.pointee.mBuffers.mDataByteSize = UInt32(q.count) }; me.pkDesc = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(me.pk.count)); if let d { d.pointee = withUnsafeMutablePointer(to: &me.pkDesc) { $0 } }; return noErr }, Unmanaged.passUnretained(self).toOpaque(), &n, &l, nil)
    if e != noErr && e != 1 { refused += 1 }; if n > 0 { out(pcm, m, Int(n)) } }
  private var given = false }

/** the undecoded side of the card's memory, read by a thread of its own: the player has the card to itself then, so no callback of ours can run on it */
final class Receiver { private let feed: CardFeed, core: LiveCore, dolby = DolbyIn(); private var stopped = false, th: pthread_t?; private let ended = DispatchSemaphore(value: 0)
  private(set) var input = Input(), fresh = Date.distantPast, resets = 0; var packets: Int { dolby.packets }; var refused: Int { dolby.refused }; var delay: Int { dolby.delay }; private(set) var gaps = 0
  var isDTS: Bool { dolby.dts != 0 && clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - dolby.dts < 1_000_000_000 }
  func worst() -> Double { dolby.worst }
  private var lk = os_unfair_lock(); var now: Input { os_unfair_lock_lock(&lk); defer { os_unfair_lock_unlock(&lk) }; return input }
  init(_ f: CardFeed, _ k: LiveCore) { feed = f; core = k; Unmanaged.passRetained(self).toOpaque(); let me = Unmanaged.passUnretained(self).toOpaque(); pthread_create(&th, nil, { p in let r = Unmanaged<Receiver>.fromOpaque(p).takeUnretainedValue(); r.run(); r.ended.signal(); Unmanaged<Receiver>.fromOpaque(p).release(); return nil }, me) }
  func stop() { guard !stopped else { return }; stopped = true; _ = ended.wait(timeout: .now() + 0.5); core.told = 0; core.lump = 0 }
  private func run() { pthread_setname_np("VibeSurround receiver"); var tb = mach_timebase_info(); mach_timebase_info(&tb); let ms = { (x: Double) in UInt32(x * 1e6 * Double(tb.denom) / Double(tb.numer)) }   // the sound's own priority: a busy Mac must not make it late
    var pol = thread_time_constraint_policy(period: ms(32), computation: ms(6), constraint: ms(14), preemptible: 1); withUnsafeMutablePointer(to: &pol) { $0.withMemoryRebound(to: integer_t.self, capacity: 4) { _ = thread_policy_set(mach_thread_self(), thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY), $0, 4) } }
    let zero = UnsafeMutablePointer<Float>.allocate(capacity: 1536 * 12); zero.initialize(repeating: 0, count: 1536 * 12); defer { zero.deallocate() }
    let now = { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 }; var last = now(), silent = true, g0 = Float(0); feed.rawStart(); core.told = 0; core.lump = LiveCore.RAWLUMP
    while !stopped { var got = false; let still = silent && core.quiet >= 20, t0 = now(); let gain = feed.rawGain
      if let miss = feed.raw({ p, n in self.dolby.push(p, n) { x, ch, m in let first = !got; got = true; let q = UnsafeMutablePointer(mutating: x); let g1: Float = gain; if g0 != 1 || g1 != 1 { let d = (g1 - g0) / Float(m); for i in 0..<m { let g = g0 + d * Float(i + 1); for c in 0..<ch { q[i * ch + c] *= g } } }; g0 = g1; self.core.told = self.dolby.input.kind; self.core.feed(x, ch, m); if first && still { self.core.align(now() - t0) } } }), miss { dolby.reset(); resets += 1 }
      let t = now(); if got { last = t; if silent { silent = false }; if dolby.input != input { os_unfair_lock_lock(&lk); input = dolby.input; os_unfair_lock_unlock(&lk) }; fresh = Date() }
      else if t - last > (silent ? 32 : 39) { last += 32; if !silent { silent = true; gaps += 1; dolby.reset() }; g0 = 0; core.feed(zero, 12, 1536); if t - last > 200 { last = t } }   // paused: silence at the same pace, so the engine rests as ever. What comes next begins afresh, faded in
      usleep(got ? 20000 : silent ? 8000 : 2000) } } }

/* ★★★ 12-30 WHAT APPLE MUSIC SAYS IT IS PLAYING. Music decodes everything itself and sends 12 channels with no word of what they were, but it writes one line per song in macOS's log:
 * "codec: ac-3; channels: 6; layout: 5.1" or "codec: ec+3; channels: 16; layout: 9.1.6". Only those lines are read, only when Music says the song changed. No permission is needed on an
 * administrator's account; elsewhere it says nothing and we listen for ourselves as before. */
final class MusicSays { static func parse(_ s: String) -> Input? { guard let r = s.range(of: "activeFormat:") else { return nil }; var v = [String: String](); for x in s[r.upperBound...].split(separator: ";") { let a = x.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }; if a.count == 2 { v[a[0]] = a[1] } }
    guard let c = v["codec"] else { return nil }; let n = Int(v["channels"] ?? "") ?? 2, k = Int((v["bitrate"] ?? "").prefix { $0.isNumber }) ?? 0; var i = Input(); i.kbps = k; i.chans = n; i.codec = c
    if let q = v["sampleRate"].flatMap({ Double($0.prefix { $0.isNumber || $0 == "." }) }) { i.rate = Int(q < 1000 ? q * 1000 : q) }
    if c.contains("+3") || n > 8 { i.kind = 1; i.name = "Dolby Atmos"; i.chans = 6; i.lfe = true } else if n > 2 { i.kind = 2; i.lfe = v["layout"]?.hasSuffix(".1") ?? (n == 6 || n == 8); i.name = c.hasPrefix("ac") ? "Dolby Digital" : c.hasPrefix("ec") ? "Dolby Digital Plus" : "Surround" }
    else { i.kind = 3; i.name = c.hasPrefix("alac") ? "Lossless" : c.hasPrefix("mp4a") ? "AAC" : c.uppercased() }; return i }
  /* ★★★ 12-30 WHOSE FORMAT (Stuart: "Apple Music is reporting Dolby, I am hearing Dolby, VibeSurround shows stereo"): half a second into a song Music loads the NEXT one and writes that one's
   * format too, so the last line was the next song's. Each "AUDIO CHANGE" gives its song's two numbers just above its format; "ITEM BEGIN" (and RESUME, TICK) says which song is heard. When one
   * song runs into the next no format is written again: it was, minutes before, so they are kept. Nothing known about the song: nil, and we listen for ourselves. */
  private var formats = [String: Input](), of = "", playing = "", session = "", seen: Date?
  static let WORDS = ["AUDIO CHANGE", "activeFormat:", "ITEM BEGIN", "ITEM RESUME", "ITEM TICK"]
  func line(_ s: String) { let head = s.split(separator: " ").first { $0.hasPrefix("mus:") }.map(String.init) ?? session; if head != session { session = head; formats = [:]; of = ""; playing = "" }   // Music was started again: its numbers begin anew
    if s.contains("activeFormat:") { if !of.isEmpty, let i = Self.parse(s) { formats[of] = i }; return }
    for w in Self.WORDS { guard let r = s.range(of: w) else { continue }; let n = s[r.upperBound...].split(separator: " ").prefix(2); guard n.count == 2, n.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return }; let id = n.joined(separator: " "); if w == "AUDIO CHANGE" { of = id } else { playing = id }; return } }
  var now: Input? { formats[playing] }
  /** reads on from where it was; the first time, `secs` back. false: the log cannot be read */
  func read(_ secs: Double) -> Bool { let from = seen.map { $0.addingTimeInterval(-2) } ?? Date(timeIntervalSinceNow: -secs)
    guard let s = try? OSLogStore.local(), let e = try? s.getEntries(at: s.position(date: from), matching: NSPredicate(format: "subsystem == 'com.apple.amp.mediaplaybackcore' AND category == 'PlaybackEvents' AND (" + Self.WORDS.map { "composedMessage CONTAINS '\($0)'" }.joined(separator: " OR ") + ")")) else { return false }
    for x in e { line(x.composedMessage); seen = x.date }; return true } }
