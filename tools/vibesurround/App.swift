/* ★★★ 12-27 VIBESURROUND (Stuart: "if we can make it an invisible bridge that lives in the menu bar then that would be ace" · "vibesurround will be what steer is
 * now just in the menubar"): the Mac plays into our sound card, this plays it through his room to the headphones. The engine is Steer's own (../steer/Core.swift);
 * the room comes from Steer, which is inside this app as "Settings…". Sleeps when nothing plays; steps aside for speakers and calls. */
import SwiftUI
import AVFoundation
import CoreAudio
import ServiceManagement
import CoreMotion

let SYS = AudioObjectID(kAudioObjectSystemObject), OUTS = kAudioObjectPropertyScopeOutput
let TUNER = "net.vibesdr.steer-test"

/** what to do, from what is true now — on its own so it can be tested without a sound card */
enum Act: Equatable { case nothing, play, aside, handBack, lost }
func decide(on: Bool, yielded: Bool, card: Bool, defIsCard: Bool, defUsed: Bool, defCall: Bool, outAlive: Bool, outUsed: Bool, outCall: Bool) -> Act {
  if !card { return .nothing }
  if !on { return defIsCard ? .handBack : .aside }   // before the settings window: off with it open left the Mac on a card nobody played
  if yielded { return .aside }
  if defIsCard { return !outAlive ? .lost : outUsed && !outCall ? .play : .handBack }   // .lost: the headphones went, the speakers take over
  return defUsed && !defCall ? .play : .aside }

/* ★★ 12-27 HIS PICK WINS (Stuart: "I can no longer connect directly to the airpods to A/B"): choosing the headphones in the Sound menu while we play through them
 *  = straight to them, until he chooses the card or turns the switch on again, or they go away. Not a pick: the moment we took over ourselves, or macOS moving
 *  the sound as they go on or off the head. */
func picked(running: Bool, defIsOut: Bool, sinceTook: Double, sinceWear: Double) -> Bool { running && defIsOut && sinceTook > 1 && sinceWear > 3 }

/* ★★ 12-27 TAKEN OFF = PAUSE (Stuart: "our app blocks the airpods so removing them from my head doesnt auto pause"): macOS pauses only when the AirPods are the
 *  chosen output, and now that is our card. The headphones' motion sensors come and go with the head (to be proven: the log says); we pause the player and
 *  start it again when they are back on. */
final class Wear: NSObject, CMHeadphoneMotionManagerDelegate { private let m = CMHeadphoneMotionManager(); private var act: Any?; var changed: ((Bool) -> Void)?; private(set) var worn: Bool?
  func start() { guard !m.isConnectionStatusActive else { return }; vlog("motion: allowed \(CMHeadphoneMotionManager.authorizationStatus().rawValue) available \(m.isDeviceMotionAvailable)"); m.delegate = self; m.startConnectionStatusUpdates()
    if #available(macOS 15.0, *) { let a = CMHeadphoneActivityManager(); act = a; if a.isStatusAvailable { a.startStatusUpdates(to: .main) { s, e in vlog("activity status \(s.rawValue) \(e?.localizedDescription ?? "")") } } } }
  func headphoneMotionManagerDidConnect(_ x: CMHeadphoneMotionManager) { DispatchQueue.main.async { self.set(true) } }
  func headphoneMotionManagerDidDisconnect(_ x: CMHeadphoneMotionManager) { DispatchQueue.main.async { self.set(false) } }
  private func set(_ v: Bool) { vlog("headphones \(v ? "on" : "off") the head (motion)"); guard worn != v else { return }; worn = v; changed?(v) } }
/** pause or play whatever is playing: the system's own command first, then the players that take instructions */
enum Player { static let send: (@convention(c) (UInt32, CFDictionary?) -> Bool)? = { guard let h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW), let f = dlsym(h, "MRMediaRemoteSendCommand") else { return nil }; return unsafeBitCast(f, to: (@convention(c) (UInt32, CFDictionary?) -> Bool).self) }()
  static func command(_ play: Bool) -> Bool { let ok = send?(play ? 0 : 1, nil) ?? false; vlog("system \(play ? "play" : "pause"): \(ok)"); return ok }
  static func script(_ play: Bool, _ ids: [String]) -> [String] { ids.filter { id in guard !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return false }; var e: NSDictionary?
    let r = NSAppleScript(source: "tell application id \"\(id)\"\n" + (play ? "play\nreturn true" : "if player state is playing then\npause\nreturn true\nend if\nreturn false") + "\nend tell")?.executeAndReturnError(&e); vlog("\(id) \(play ? "play" : "pause"): \(r?.booleanValue ?? false) \(e?[NSAppleScript.errorMessage] ?? "")"); return r?.booleanValue ?? false } } }

/** what the receiver adds, ms: the card says the same (kRxExtra in its source) */
let RX_LATE = 40.0
@MainActor final class Surround: ObservableObject { static let shared = Surround()
  let d = UserDefaults.standard
  @Published var on = UserDefaults.standard.object(forKey: "on") as? Bool ?? true { didSet { d.set(on, forKey: "on"); direct = false; reconcile() } }
  @Published var direct = false; private var took = Date.distantPast, wore = Date.distantPast
  var live: Bool { on && !direct }
  @Published var status = ""
  @Published var outName = ""
  @Published var playing = false
  var open = false
  @Published var vol: Double { didSet { d.set(vol, forKey: "vol"); lev(); if !switching { strims[who.id] = vol - TRIM0; d.set(strims, forKey: "strims") } } }   // stereo, the app's own (12-29: "I can give VibeSDR a +3")
  @Published var avol = UserDefaults.standard.object(forKey: "avol") as? Double ?? 0 { didSet { d.set(avol, forKey: "avol"); lev(); if !switching { trims[who.id] = avol; d.set(trims, forKey: "trims") } } }   // films and Atmos; vol = stereo. 0: his tuning is the default (12-29)
  @Published var dlg = UserDefaults.standard.object(forKey: "dlg") as? Double ?? LiveSpectra.DLG { didSet { d.set(dlg, forKey: "dlg"); refilter() } }   // the centre speaker in films and Atmos
  /** ★★ 12-29 each app's own trim for films and Atmos (WhoPlays, Core.swift): the slider shows and moves the one that plays */
  private var trims = UserDefaults.standard.dictionary(forKey: "trims") as? [String: Double] ?? [WhoPlays.MUSIC: UserDefaults.standard.object(forKey: "avol") as? Double ?? 0], switching = false
  private var strims = UserDefaults.standard.dictionary(forKey: "strims") as? [String: Double] ?? [WhoPlays.MUSIC: (UserDefaults.standard.object(forKey: "vol") as? Double ?? TRIM0) - TRIM0]
  private let who = WhoPlays(UserDefaults.standard.string(forKey: "player") ?? WhoPlays.MUSIC)
  @Published private(set) var playerName = WhoPlays.name(UserDefaults.standard.string(forKey: "player") ?? WhoPlays.MUSIC)
  private func ask() { let other = who.look(card); core.atmosApp = who.music; if who.music, -saidAt.timeIntervalSinceNow > (said == nil ? core.mode == 0 ? 30 : .infinity : said!.fits(core.mode) ? .infinity : 3) { saidAt = Date(); askMusic() }; tellEngine(); guard other else { return }; let v = WhoPlays.trim(trims, who.id), w = WhoPlays.stereo(strims, who.id); d.set(who.id, forKey: "player"); d.set(trims, forKey: "trims"); d.set(strims, forKey: "strims"); playerName = WhoPlays.name(who.id); vlog(String(format: "playing: %@ · its trims %+.0f dB stereo, %+.0f dB multichannel", playerName, w, v)); switching = true; avol = v; if vol != w + TRIM0 { vol = w + TRIM0 }; switching = false }
  func toneTest() -> Bool { let all = CA.all().filter { !CA.isOurs($0) && !CA.uid($0).isEmpty }; guard all.count >= 2 else { print("needs two outputs"); return false }; let a = all[0], b = all[1]; toneOf = CA.uid(a); tones = [:]; shighs = 5; tone(a); let first = shighs == 5 && toneName == CA.name(a)
    tone(b); let new = [bass, highs, sbass, shighs] == Tone.NEW && toneName == CA.name(b); sbass = 1; highs = 6; tone(a); let back = shighs == 5 && sbass == 3 && highs == 3; tone(b); let again = sbass == 1 && highs == 6 && shighs == 3
    let kept = d.dictionary(forKey: "tones") as? [String: [Double]] == tones && tones.count == 2; print("keeps his", first, "new pair", new, "back", back, "again", again, "saved", kept, CA.name(a), "/", CA.name(b)); return first && new && back && again && kept }
  func resetTrims() { trims = [WhoPlays.ALL: 0]; strims = [:]; d.set(trims, forKey: "trims"); d.set(strims, forKey: "strims"); switching = true; avol = 0; vol = TRIM0; switching = false; vlog("all trims back to 0") }
  func lev() { core.level(vol, surround: avol) }
  @Published var away = UserDefaults.standard.object(forKey: "away") as? Double ?? 10 { didSet { d.set(away, forKey: "away"); refilter() } }
  @Published var solid = UserDefaults.standard.object(forKey: "solid") as? Bool ?? true { didSet { d.set(solid, forKey: "solid"); core.solid = solid } }
  /** ★★ 12-28 GAME MODE: the engine is made again at the other size, with nothing running */
  @Published private(set) var game = UserDefaults.standard.bool(forKey: "game")
  func setGame(_ v: Bool) { guard v != game else { return }; game = v; d.set(v, forKey: "game"); let was = io != .off; stopIO(); q.sync {}; Thread.sleep(forTimeInterval: 0.03); LB = v ? 128 : 512; core = LiveCore(); flipTold = 0; dryTold = 0; jumpTold = 0; if let f = file { take(f) }; vlog("game mode \(v)"); DistributedNotificationCenter.default().postNotificationName(VS_GAME, object: v ? "1" : "0", userInfo: nil, deliverImmediately: true); if was { reconcile() } }
  @Published var stereoUp: Bool { didSet { d.set(stereoUp, forKey: "stereoUp"); core.stereoUp = stereoUp } }
  @Published var bass: Double { didSet { d.set(bass, forKey: "bass"); keepTone(); refilter() } }
  @Published var highs: Double { didSet { d.set(highs, forKey: "highs"); keepTone(); refilter() } }
  @Published var shighs = UserDefaults.standard.object(forKey: "shighs") as? Double ?? 3 { didSet { d.set(shighs, forKey: "shighs"); keepTone(); refilter() } }
  /** ★★ 12-30 EACH PAIR OF HEADPHONES ITS OWN BASS AND TREBLE (Stuart: "switching to the steelseries wants 5dB of high end boost rather than the 3dB i use for Airpods … have it remembered like the
   *  volume trim is per app"). By the output's own ID: whatever is in the headphone socket is one pair to a Mac. The first time, the pair in use keeps what the sliders say */
  private var tones = UserDefaults.standard.dictionary(forKey: "tones") as? [String: [Double]] ?? [:], toneOf = UserDefaults.standard.string(forKey: "toneOf") ?? UserDefaults.standard.string(forKey: "out") ?? "", toning = false
  @Published private(set) var toneName = UserDefaults.standard.string(forKey: "toneName") ?? "your headphones"
  private func keepTone() { guard !toning, !toneOf.isEmpty else { return }; tones[toneOf] = [bass, highs, sbass, shighs]; d.set(tones, forKey: "tones") }
  private func tone(_ o: AudioObjectID) { let u = CA.uid(o); guard o != 0, !u.isEmpty, !CA.isOurs(o) else { return }; if toneName != CA.name(o) { toneName = CA.name(o); d.set(toneName, forKey: "toneName") }
    if tones.isEmpty { keepTone() }; guard u != toneOf || tones[u] == nil else { return }; toneOf = u; d.set(u, forKey: "toneOf"); let t = Tone.of(tones, u); toning = true; if bass != t[0] { bass = t[0] }; if highs != t[1] { highs = t[1] }; if sbass != t[2] { sbass = t[2] }; if shighs != t[3] { shighs = t[3] }; toning = false; keepTone()
    vlog(String(format: "tone for %@: stereo bass %+.1f treble %+.1f, multichannel bass %+.1f treble %+.1f", toneName, t[2], t[3], t[0], t[1])) }
  @Published var avoices = UserDefaults.standard.object(forKey: "avoices") as? Bool ?? true { didSet { d.set(avoices, forKey: "avoices"); refilter() } }
  @Published var avroom = UserDefaults.standard.object(forKey: "avroom") as? Double ?? 0 { didSet { d.set(avroom, forKey: "avroom"); refilter() } }
  @Published var vroom = UserDefaults.standard.object(forKey: "vroom") as? Double ?? 0 { didSet { d.set(vroom, forKey: "vroom"); refilter() } }
  @Published var voices = UserDefaults.standard.object(forKey: "voices") as? Bool ?? true { didSet { VibeUpmix51.voicesDown = voices; d.set(voices, forKey: "voices"); refilter() } }
  @Published var sbass: Double { didSet { d.set(sbass, forKey: "sbass"); keepTone(); refilter() } }
  let bars = Bars(); private var cut: Float { bars.cut }
  @Published var hasCard = CA.installed
  @Published private(set) var yielded = false   // Settings has the sound: its sliders are the ones that work
  @Published var oldName = CA.find(LIVE_UID).map { CA.name($0) != CARD_NAME } ?? false   // the card still says "Steer Surround": the panel offers the new one
  @Published var made = ""
  @Published var canTell = CA.find(LIVE_UID).map { CA.canTell($0) } ?? true   // an older card cannot say how late it is: the panel offers the new one
  @Published var canShare = CA.find(LIVE_UID).map { CardFeed.can($0) } ?? true   // card 2.0: no microphone icon
  @Published var canRaw = CA.find(LIVE_UID).map { CA.canRaw($0) } ?? true   // card 3.0: takes undecoded Dolby, as a receiver does
  @Published var canWhole = CA.find(LIVE_UID).map { CA.canWhole($0) } ?? true   // card 1.4: no crackle as the volume moves
  private(set) var core = LiveCore(); private var file: RoomFile?, busy = false, again = false, q = DispatchQueue(label: "vibesurround.filters", qos: .userInitiated)
  private var card: AudioObjectID = 0, out: AudioObjectID = 0, pIn: AudioDeviceIOProcID?, pOut: AudioDeviceIOProcID?, tm: Timer?, loud = Date(), teller = Teller(), rate = 0.0, ticks = 0
  private var watched = Set<String>()
  enum IO { case off, asleep, listening, playing }; private(set) var io = IO.off
  // ── ★★★ 12-30 the receiver (../receiver/Receiver.swift)
  @Published private(set) var input = Input(); @Published private(set) var lit = [Bool](repeating: false, count: LCH)
  private var rx: Receiver?, said: Input?, saidAt = Date.distantPast; private let says = MusicSays(); private var rawIdle = 0, inTold = ""; private let logQ = DispatchQueue(label: "vibesurround.musicsays", qos: .utility)
  private var lights = Lights()
  var isRaw: Bool { rx != nil }
  /** the player has set the card to undecoded Dolby: it has the card to itself, so our callback goes and the receiver's own thread begins. The headphones never stop. */
  private func rawChanged() { guard io != .off, card != 0 else { return }; let v = CA.isRaw(card); guard v != (rx != nil) else { return }
    if v, let f = feed, CardFeed.owner(card) == getpid() { if let p = pIn { if let e = Procs.end(card, p, gIn) { vlog("the card, handing over: " + e) }; pIn = nil }; core.quick = false; rx = Receiver(f, core); vlog("RECEIVER: undecoded Dolby"); loud = Date(); if io != .playing { wake() } }
    else { vlog(v ? "RECEIVER: starting" : "RECEIVER: back to ordinary sound"); stopIO(); later(0.05) } }
  /** Music writes down what it plays (MusicSays): asked when it says the song changed, and again (ask) while what it said is not what comes in: Music may play a second or two of stereo, then turn to Atmos (Stuart 12-30) */
  private func askMusic() { logQ.async { guard self.says.read(3600) else { return }; let i = self.says.now; DispatchQueue.main.async { guard i != self.said else { return }; self.said = i; self.tellEngine(); self.show() } } }
  private func tellEngine() { let q = GAME && rx == nil && who.games; if q != core.quick { core.quick = q; vlog(q ? "a game: with its own heights, all of it goes straight out" : "no game: surround waits for the upmix") }; guard rx == nil else { return }; core.told = who.music ? said?.kind ?? 0 : 0 }
  private func show() { var i = Input(), l = [Bool](repeating: false, count: LCH); defer { if i != input { input = i }; if l != lit { lit = l } }; if let r = rx, r.isDTS { i = Input(name: "DTS", raw: true, codec: "DTS"); return }; guard io != .off, playing else { lights = Lights(); return }
    if let r = rx { i = r.now; l = i.lit } else if who.music, let m = said, m.fits(core.mode) { i = m; l = i.lit }
    else { i.name = "PCM"; i.chans = core.mode == 0 ? 12 : 2; if core.mode == 0 { l = lights.step((0..<LCH).map { core.inPk[$0] }, who.id) } else { lights = Lights(); l[0] = true; l[1] = true } }
    if i.kind == 1 { for c in 0..<LCH { l[c] = true } }   // Atmos: its objects may go to any of the twelve. The bars show where there is sound (Stuart 12-30: two boxes flickered)
    for c in 0..<LCH { core.inPk[c] = 0 }
    let t = "\(i.name) \(i.layout) \(i.kbps) kbps \(i.rate) Hz · \(i.raw ? "undecoded" : "decoded by the player")\(i.raw ? ", loudness tag -\(i.tag): turned down \(31 - i.tag) dB" : "") · \(who.id)"; if t != inTold { inTold = t; vlog("INPUT: " + t) } }
  private func rxTick() { guard let r = rx else { rawIdle = 0; return }; if ticks % (open ? 100 : 10) == 0 { vlog(String(format: "receiver: %d packets, %d refused, slowest %.1f ms, decoder %.1f ms, pauses %d, afresh %d", r.packets, r.refused, r.worst(), Double(r.delay) / 48, r.gaps, r.resets)) }
    if running(card) { rawIdle = 0; return }; rawIdle += 1; if rawIdle == (open ? 50 : 5), (CA.get(card, kAudioDevicePropertyHogMode, Int32(-1), OUTS) ?? -1) == -1 { vlog("RECEIVER: the player left without setting the card back: \(CA.unRaw(card))") } }

  init() { let d = UserDefaults.standard; if d.bool(forKey: "game") { LB = 128; core = LiveCore() }; let f = Surround.load()
    if !d.bool(forKey: "clear1") { d.set(true, forKey: "clear1"); d.set(3.0, forKey: "highs") }   // a new Mac starts with his 12-29 05:00 lock
    if !d.bool(forKey: "nolim") { d.set(true, forKey: "nolim"); if let v = d.object(forKey: "vol") as? Double { d.set(max(-20, v - 6), forKey: "vol") } }   // no limiter any more: the headroom is in the Volume   // the tone is built in now: Highs starts from it
    if !d.bool(forKey: "trim0") { d.set(true, forKey: "trim0"); d.set(TRIM0, forKey: "vol") }   // 1.34: as loud as the original
    vol = trimmed(d.object(forKey: "vol") as? Double ?? TRIM0, TRIM0); stereoUp = d.object(forKey: "stereoUp") as? Bool ?? f?.stereoUp ?? true
    bass = d.object(forKey: "bass") as? Double ?? (f?.big == false ? 0 : f?.bass ?? 0); highs = d.object(forKey: "highs") as? Double ?? 3; sbass = d.object(forKey: "sbass") as? Double ?? 3
    take(f) }
  static func load() -> RoomFile? { RoomFile.read(Rooms.now) ?? Rooms.standard }
  private func take(_ f: RoomFile?) { guard let f else { status = "No room yet: open Settings"; return }
    file = f; f.statics(); core.foldC = f.foldC; core.stereoUp = stereoUp; core.solid = solid; lev(); let t = DateFormatter(); t.dateFormat = "d MMM, HH:mm"; made = t.string(from: f.made)
    core.set(f.sur.spectra(bass, highs, clear: true, away: away, voice: avoices, vroom: avroom / 100, dlg: dlg), f.st.spectra(sbass, shighs, clear: false, up: true, voice: voices, vroom: vroom / 100), LiveUp(f.up)); VibeUpmix51.voicesDown = voices }
  /** the sliders: new filters off the main thread, the newest figures win */
  private func refilter() { guard let f = file else { return }; if busy { again = true; return }; busy = true; let b = bass, h = highs, s = sbass, sh = shighs, w = away, vo = voices, vr = vroom / 100, av = avoices, ar = avroom / 100, dl = dlg, k = core
    q.async { let x = f.sur.spectra(b, h, clear: true, away: w, voice: av, vroom: ar, dlg: dl), y = f.st.spectra(s, sh, clear: false, up: true, voice: vo, vroom: vr); k.set(x, y); DispatchQueue.main.async { self.busy = false; if self.again { self.again = false; self.refilter() } } } }
  /** the sliders as they stand in Settings; only what moved, so the filters are made once */
  func take(_ s: Sliders) { if yielded, let o = UserDefaults(suiteName: TUNER)?.string(forKey: "live.out").flatMap(CA.find), used(o) { tone(o) }   // Settings may be on other headphones
    func p<T: Equatable>(_ k: ReferenceWritableKeyPath<Surround, T>, _ v: T) { if self[keyPath: k] != v { self[keyPath: k] = v } }
    p(\.bass, s.bass); p(\.highs, s.highs); p(\.sbass, s.sbass); p(\.shighs, s.shighs); p(\.away, s.away); p(\.vroom, s.vroom); p(\.avroom, s.avroom); p(\.dlg, s.dlg); p(\.stereoUp, s.stereoUp); p(\.solid, s.solid); p(\.voices, s.voices); p(\.avoices, s.avoices) }
  /** ★ 12-29 for the room picture (RoomWindow.swift): where the speakers stand, and how many frames ago what is heard now went past (the upmix writes its own later) */
  var place: RoomPlace { RoomPlace(file?.about ?? "") }
  var heardLag: Int { Int(late(core.mode, core.holds) * 48 - core.written) }
  /** a new room from the tuner, with its sliders */
  @Published var roomName: String? = Rooms.current(); @Published var roomNames = Rooms.names(); @Published var hasUnsaved = Rooms.hasUnsaved
  func listRooms() { roomName = Rooms.current(); roomNames = Rooms.names(); hasUnsaved = Rooms.hasUnsaved }
  /** ★ 12-29 another of his rooms, from the menu. Bass, treble, trim and upmix stay as they are: they are his headphones' and his taste, and a room must never jump in loudness by them */
  func pick(_ n: String?) { guard !yielded, n != roomName, var f = Rooms.open(n) else { listRooms(); return }
    f.vol = vol; f.avol = avol; f.dlg = dlg; f.stereoUp = stereoUp; f.big = true; f.bass = bass; f.highs = highs; f.sbass = sbass; f.shighs = shighs; do { try f.write(Rooms.now) } catch { status = "Could not open the room: \(error.localizedDescription)"; return }
    if ProcessInfo.processInfo.environment["VS_ROOMS"] == nil, let t = UserDefaults(suiteName: TUNER) { t.set(f.about, forKey: "steer.settings"); if let h = f.head { t.set(h, forKey: "steer.head"); let k = "steer.ypaoRoomCurves.Atmos 7.1.4." + h; if let c = f.curves { t.set(c, forKey: k) } else { t.set([[Double]](), forKey: k) } }; if let c = f.centre { t.set(c, forKey: "live.stereoCentre") } }   // Settings opens on the same room
    vlog("room: \(n ?? Rooms.UNS)"); newRoom() }
  func newRoom() { listRooms(); guard let f = RoomFile.read(Rooms.now) else { return }; file = nil; stereoUp = f.stereoUp; bass = f.big ? f.bass : 0; highs = f.big ? f.highs : 0; sbass = f.sbass; shighs = f.shighs ?? shighs; voices = f.voices ?? voices; vroom = f.vroom ?? vroom; avoices = f.avoices ?? avoices; avroom = f.avroom ?? avroom; dlg = f.dlg ?? dlg; if let v = f.solid { solid = v }; if let v = f.away { away = v }; take(f) }

  func start() { watch(SYS, kAudioHardwarePropertyServiceRestarted)
    watch(SYS, kAudioHardwarePropertyDefaultOutputDevice); watch(SYS, kAudioHardwarePropertyDevices)
    let n = DistributedNotificationCenter.default(), m = OperationQueue.main
    n.addObserver(forName: VS_ROOM, object: nil, queue: m) { _ in MainActor.assumeIsolated { self.newRoom() } }
    n.addObserver(forName: VS_SLIDERS, object: nil, queue: m) { x in guard let t = x.object as? String, let s = try? JSONDecoder().decode(Sliders.self, from: Data(t.utf8)) else { return }; MainActor.assumeIsolated { self.take(s) } }
    n.addObserver(forName: VS_YIELD, object: nil, queue: m) { _ in MainActor.assumeIsolated { self.yielded = true; self.reconcile() } }   // the Mac stays on the card (12-29): Settings reads "out" for the headphones
    n.addObserver(forName: VS_SETGAME, object: nil, queue: m) { x in let v = x.object as? String == "1"; MainActor.assumeIsolated { self.setGame(v) } }
    n.addObserver(forName: VS_BACK, object: nil, queue: m) { _ in MainActor.assumeIsolated { self.back() } }
    n.addObserver(forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: m) { _ in MainActor.assumeIsolated { for s in [0.3, 1.5, 4] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { self.askMusic() } } } }
    let w = NSWorkspace.shared.notificationCenter
    w.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: m) { x in   // the tuner crashed or was forced to quit: never stay silent
      let id = (x.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier; MainActor.assumeIsolated { if id == TUNER { self.back() } } }
    w.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: m) { _ in MainActor.assumeIsolated { self.stopIO(); self.later(1.5) } }
    guard CA.installed else { status = (CA.waiting ? "Restart your Mac to finish installing" : "The sound card isn't installed"); return }
    guard let c = CA.find(LIVE_UID) else { reconcile(); return }   // hidden: reconcile brings it back if we are on
    if CardFeed.can(c) { reconcile(); return }   // card 2.0: nothing to ask, nothing is recorded
    AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { ok ? self.reconcile() : (self.status = "macOS is blocking the sound card: Privacy & Security → Microphone → turn VibeSurround on, then quit and open it again") } } }
  private func back() { guard yielded else { return }; yielded = false
    if let o = UserDefaults(suiteName: TUNER)?.string(forKey: "live.out").flatMap(CA.find), CA.alive(o), used(o) { out = o; d.set(CA.uid(o), forKey: "out") }; later(0.05) }   // Settings may have moved to other headphones
  private func later(_ s: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { self.reconcile() } }
  private func watch(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) { let k = "\(o) \(s)"; guard !watched.contains(k) else { return }; watched.insert(k); var a = CA.addr(s)
    AudioObjectAddPropertyListenerBlock(o, &a, DispatchQueue.main) { _, _ in MainActor.assumeIsolated { self.changed(o, s) } } }
  private func changed(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) {
    if s == kAudioHardwarePropertyServiceRestarted { vlog("macOS's sound service restarted"); stopIO(); watched = []; for x in [kAudioHardwarePropertyServiceRestarted, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] { watch(SYS, x) }; later(2); return }   // a new sound card was installed
    if s == kAudioStreamPropertyPhysicalFormat { rawChanged(); return }
    if s == kAudioDevicePropertyDeviceIsRunningSomewhere && o == card { rawChanged(); if io == .asleep && running(card) { wake() }; return }
    if s == kAudioDevicePropertyNominalSampleRate { if o == out && io == .playing && CA.rate(o) != rate { stopIO(); later(0.3) }; return }
    if s == kAudioHardwarePropertyDefaultOutputDevice && !on && !yielded && io == .off && card != 0 && CA.defOut == card { vlog("the card was chosen: on"); on = true; return }
    later(0.15) }   // let macOS finish changing its mind
  private func running(_ o: AudioObjectID) -> Bool { (CA.get(o, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) ?? 0) != 0 }

  /** headphones? Bluetooth and the headphone socket are, unless he says otherwise; anything else only when he ticks it */
  func used(_ o: AudioObjectID) -> Bool { guard o != 0, !CA.isOurs(o) else { return false }
    if let v = (d.dictionary(forKey: "use") as? [String: Bool])?[CA.uid(o)] { return v }
    return CA.isHeadphones(o) }
  func use(_ v: Bool) { let o = current; guard o != 0 else { return }; var m = d.dictionary(forKey: "use") as? [String: Bool] ?? [:]; m[CA.uid(o)] = v; d.set(m, forKey: "use"); reconcile() }
  /** the device his sound really comes out of */
  var current: AudioObjectID { let o = CA.defOut; return CA.uid(o) == LIVE_UID ? out : o }
  /** a call: the headphones' own microphone is in use by something */
  private func call(_ o: AudioObjectID) -> Bool { let u = CA.uid(o); guard u.hasSuffix(":output"), let m = CA.find(String(u.dropLast(7)) + ":input") else { return false }
    watch(m, kAudioDevicePropertyDeviceIsRunningSomewhere); return running(m) }

  func reconcile() { guard !Uninstall.gone else { return }; defer { if card != 0 { let v = CA.canTell(card); if v != canTell { canTell = v }; let z = CA.canWhole(card); if z != canWhole { canWhole = z }; let y = CardFeed.can(card); if y != canShare { canShare = y }; let x = CA.canRaw(card); if x != canRaw { canRaw = x }; let w = CA.name(card) != CARD_NAME; if w != oldName { oldName = w } } }
    var c = CA.find(LIVE_UID); hasCard = c != nil || CA.box() != nil
    if c == nil, hasCard, on || yielded { if !yielded, CA.show(true) { vlog("into the Sound menu"); for _ in 0..<10 { c = CA.find(LIVE_UID); if c != nil { break }; Thread.sleep(forTimeInterval: 0.03) } }; if c == nil { status = "Starting"; if asked < 5 { asked += 1; later(0.5) } else { status = "The sound card did not start: restart your Mac" }; return } }; asked = 0
    card = c ?? 0; if card != 0 { watch(card, kAudioDevicePropertyDeviceIsRunningSomewhere); let s = CA.stream(card); if s != 0 { watch(s, kAudioStreamPropertyPhysicalFormat) } }
    if io != .off, card != 0, rx == nil, CA.isRaw(card) { rawChanged() }
    let df = CA.defOut, isCard = card != 0 && (df == card || rx != nil && CA.isRaw(card))
    if isCard || out == 0 { if out == 0 || !CA.all().contains(out) { out = d.string(forKey: "out").flatMap(CA.find) ?? 0 }; if CA.isOurs(out) || out == 0 { out = CA.all().first(where: used) ?? 0; vlog("the headphones: \(out == 0 ? "none found" : CA.name(out))") } }   // 12-30: a test card had been remembered as the headphones, and the sound was handed to itself
    let hp = CA.all().filter(used), ids = Set(hp.map(CA.uid)), new = hp.first { known != nil && !known!.contains(CA.uid($0)) }; known = ids   // ★ 12-27 the headphones just plugged in or put on win (Live.follow in Steer)
    if live, !yielded, let n = new, n != out || !isCard { if isCard { vlog("\(CA.name(n)) connected: over to them"); stopIO(); out = n; d.set(CA.uid(n), forKey: "out") } else if lost { vlog("\(CA.name(n)) connected"); lost = false; CA.defOut = n; return } }
    let alive = CA.alive(out)
    if isCard || (df != out && direct) { direct = false }
    else if live && !yielded && picked(running: io != .off, defIsOut: df == out && alive, sinceTook: -took.timeIntervalSinceNow, sinceWear: -wore.timeIntervalSinceNow) {
      /* ★★★ 12-30 macOS's AirPods switching: 2.0 s after the last sound to AirPods on a head, with the Mac on what it takes for a TV's speakers (our card says HDMI), it moves the Mac to them.
       * That was taken for his own pick and we turned ourselves off (Stuart: "it keeps turning itself off though when you finish playing something"). mayRest keeps it from happening; this puts it back if it does. */
      if stopped.timeIntervalSinceNow > -5, putBack.timeIntervalSinceNow < -20 { putBack = Date(); vlog("macOS moved to \(CA.name(df)) by itself: put back"); CA.defOut = card; return }
      vlog("he chose \(CA.name(df)): straight to them"); direct = true }
    defer { vlog("\(CA.name(df)) → \(io) · \(status)") }
    let a = decide(on: live, yielded: yielded, card: card != 0, defIsCard: isCard, defUsed: used(df), defCall: call(df), outAlive: alive, outUsed: used(out), outCall: alive && call(out))
    switch a {
    case .nothing: stopIO(); outName = CA.name(df); status = hasCard ? "Off" : (CA.waiting ? "Restart your Mac to finish installing" : "The sound card isn't installed")
    case .play: lost = false; if !isCard { if out != df { stopIO() }; out = df; d.set(CA.uid(df), forKey: "out") }
      guard file != nil else { return }
      watch(out, kAudioDevicePropertyNominalSampleRate); outName = CA.name(out); tone(out); if io == .off { guard startIO() else { return } }; if !isCard { took = Date(); CA.defOut = card }; if wear.changed == nil { wear.changed = { [weak self] v in MainActor.assumeIsolated { self?.worn(v) } }; wear.start() }; say()
    case .aside: stopIO(); outName = CA.name(df); status = !on ? "Off" : direct ? "Straight to the headphones, no VibeSurround. Turn the switch on to bring it back" : yielded ? "Settings are open: the sound comes from there" : call(df) ? "On a call: stepping aside" : "Stepping aside for \(CA.name(df))"
      if !on, !yielded, card != 0, CA.show(false) { vlog("out of the Sound menu") }   // off: the Mac is already on something else (.handBack came first)
    case .handBack: stopIO(); if let s = alive ? out : hp.first ?? speakers() { CA.defOut = s }
    case .lost: stopIO(); if let s = hp.first ?? speakers() { lost = hp.isEmpty; CA.defOut = s; status = "The headphones went away" } } }
  private func speakers() -> AudioObjectID? { CA.speakers() }
  private var known: Set<String>?, lost = false, asked = 0, putBack = Date.distantPast, stopped = Date.distantPast

  // ── the two devices
  private func startIO() -> Bool { let k = core, raw = CA.isRaw(card); if !raw { CA.set(card, kAudioDevicePropertyNominalSampleRate, Double(48000)) }; rate = CA.rate(out); let rt = rate; guard rt > 0 else { return false }
    for x in raw ? [out] : [card, out] { CA.set(x, kAudioDevicePropertyBufferFrameSize, UInt32(LB)) }
    let c = k.wears(CA.uid(out)); if c > 0 { vlog(String(format: "other headphones: the %.0f ms of extra cushion stay behind", c)) }
    let m = d.object(forKey: "lastMode") as? Int ?? 1, l = late(m, k.holds)   // before a player opens the card: the delay it is about to have
    canTell = CA.canTell(card); if canTell, !raw, teller.start(card, l) { vlog(String(format: "players told: %.0f ms", l)); Thread.sleep(forTimeInterval: 0.15) }   // macOS makes the change before the sound starts
    Procs.again(); let gi = Gate(), go = Gate(); gIn?.open = false; gOut?.open = false; gIn = gi; gOut = go
    if !(raw && feed != nil && CardFeed.owner(card) == getpid()) { feed = CardFeed.can(card) ? CardFeed(card) : nil }; if CardFeed.can(card), feed == nil { vlog("the card would not hand over the sound"); status = "The sound card would not hand over the sound: quit and open VibeSurround again"; return false }
    let a = raw ? noErr : hear(&pIn, card, k, gi, feed); if raw { vlog("RECEIVER: undecoded Dolby, from the start") } else { feed?.rawBase = feed?.rawEnd ?? 0 }; vlog(feed == nil ? "listening to the card's input" : "the card hands us the sound: nothing is recorded")
    let mono = UnsafeMutablePointer<Float>.allocate(capacity: 8192)   // kept for the life of the app: a handful of restarts at most
    let b = AudioDeviceCreateIOProcIDWithBlock(&pOut, out, nil) { _, _, _, oo, _ in
      let l = UnsafeMutableAudioBufferListPointer(oo); for b in l { if let m = b.mData { memset(m, 0, Int(b.mDataByteSize)) } }
      guard go.open, let b = l.first, let m = b.mData?.assumingMemoryBound(to: Float.self) else { return }; let ch = Int(b.mNumberChannels), n = Int(b.mDataByteSize) / 4 / max(1, ch)
      if ch >= 2 { k.pull(m, m + 1, ch, n, rt) } else if l.count > 1, let r = l[1].mData?.assumingMemoryBound(to: Float.self) { k.pull(m, r, 1, n, rt) }
      else if n <= 8192 { k.pull(m, mono, 1, n, rt); for i in 0..<n { m[i] = 0.5 * (m[i] + mono[i]) } } }
    guard a == noErr, b == noErr, raw || AudioDeviceStart(card, pIn) == noErr, AudioDeviceStart(out, pOut) == noErr else { vlog("start failed \(a) \(b)"); stopIO(); status = "Could not open \(CA.name(out))"; return false }
    if raw, let f = feed { rx = Receiver(f, k) }
    io = .playing; held = false; loud = Date(); clock(); link.start(card, out, k); vlog("volume " + (link.linked ? "linked to the headphones" : "on the card") + (link.isWhole ? ", the card leaves the sound whole" : "")); if resume { resume = false; DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { guard self.io != .off, self.wear.worn != false, self.core.quiet >= 20 || self.io != .playing else { return }; vlog("back on and connected: playing again"); self.goOn() } }; return true }
  private var feed: CardFeed?
  private var gIn: Gate?, gOut: Gate?, resume = false, bad = 0, lastDry = 0, lastFed = 0, lastPulled = 0, checked = Date(), healed = Date.distantPast
  /** ★ 12-29 once a second: gaps that go on are never left to go on — the sound is started afresh, once a minute at most, and the log says what was wrong */
  private func health() { let dt = -checked.timeIntervalSinceNow; guard dt >= 0.95 else { return }; let dn = core.dry - lastDry, fi = Double(core.fed - lastFed) / dt, po = Double(core.pulled - lastPulled) / dt; lastDry = core.dry; lastFed = core.fed; lastPulled = core.pulled; checked = Date(); bad = dn >= 4 && dt < 3 ? bad + 1 : 0
    if bad >= 3, healed.timeIntervalSinceNow < -60 { bad = 0; healed = Date(); vlog(String(format: "BROKEN UP: %d gaps a second, %.0f frames a second in, %.0f out at %.0f: starting the sound afresh", dn, fi, po, rate)); stopIO(); later(0.5) } }
  private let link = VolumeLink()
  private func clock() { tm?.invalidate(); let t = Timer(timeInterval: open ? 0.1 : 1, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }; t.tolerance = open ? 0.02 : 0.3; RunLoop.main.add(t, forMode: .common); tm = t }
  func panel(_ v: Bool) { open = v; if io == .playing || io == .listening { clock() }; if v { say() } }
  private func stopIO() { link.stop(); tm?.invalidate(); tm = nil; rx?.stop(); rx = nil; if let f = feed { f.rawBase = f.rawEnd }
    stopOut(); if let p = pIn { if let e = Procs.end(card, p, gIn) { vlog("the card: " + e) }; pIn = nil }; io = .off; playing = false; bars.clear(); bars.cut = 0 }   // the bars fall with the sound (12-29: they stood as they were)
  private func stopOut() { if let p = pOut { stopped = Date(); if let e = Procs.end(out, p, gOut) { vlog("the headphones: " + e) }; pOut = nil } }
  /** ten quiet seconds: let the headphones (and the Mac) rest. A player holding the card open in silence: keep one ear on the card only */
  /** AirPods on a head and a card macOS takes for a TV: silence goes on playing, or macOS moves the Mac to them. Off the head they rest as before */
  private var mayRest: Bool { CA.get(card, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeVirtual || wear.worn == false || !CA.uid(out).hasSuffix(":output") }
  private func rest() { stopped = Date(); AudioDeviceStop(out, pOut); if pIn != nil { AudioDeviceStop(card, pIn) }; playing = false; bars.clear()
    defer { show() }; if rx != nil { io = .listening; say(); return }; if running(card) { AudioDeviceStart(card, pIn); io = .listening } else { io = .asleep; tm?.invalidate(); tm = nil }; say() }
  private func wake() { guard io == .asleep || io == .listening else { return }; if io == .asleep, pIn != nil { AudioDeviceStart(card, pIn) }; ask()
    if AudioDeviceStart(out, pOut) != noErr { stopIO(); later(0.5); return }; io = .playing; loud = Date(); clock(); say() }
  private let wear = Wear(); private var pausedAt: Date?, scripted = [String](), held = false
  private func goOn() { if let p = pausedAt, Date().timeIntervalSince(p) < 3600 { if scripted.isEmpty { _ = Player.command(true) } else { _ = Player.script(true, scripted) } }; pausedAt = nil }
  private func worn(_ v: Bool) { wore = Date(); if v, io == .off, pausedAt != nil { resume = true }   // ★ 12-29 they had gone altogether: on again once we are connected
    guard io != .off, CA.uid(CA.defOut) == LIVE_UID, CA.uid(out).hasSuffix(":output") else { return }
    if !v { guard io == .playing, core.quiet < 100 else { return }; pausedAt = Date(); scripted = []; _ = Player.command(false)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { guard self.wear.worn == false, self.io == .playing, self.core.quiet < 20 else { vlog("paused"); return }   // still playing: ask the players
        self.scripted = Player.script(false, ["com.apple.Music", "com.apple.TV", "com.spotify.client"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { guard self.wear.worn == false, self.io == .playing, self.core.quiet < 20 else { vlog("paused by asking the player"); return }
          vlog("could not pause it: silent until they are back on"); self.held = true; AudioDeviceStop(self.out, self.pOut); self.status = "Headphones off: muted" } } }
    else { if held { held = false; if io == .playing { AudioDeviceStart(out, pOut) }; say() }
      if core.quiet >= 20 || io != .playing { goOn() }; pausedAt = nil } }
  private var idle = 0, hadSound = false
  private var dryTold = 0, jumpTold = 0, flipTold = 0
  private func tick() { ticks += 1; let sound = core.quiet < 20; if sound, io == .playing, !hadSound || ticks % (open ? 10 : 4) == 0 { ask() }; hadSound = sound;   // 2.4 ms a look: as sound begins, then every 4 s if io == .playing { health(); if io == .off { return } }
    if core.dry != dryTold || core.jumps != jumpTold { if sound || core.jumps != jumpTold { vlog(String(format: "sound ran dry ×%d, jumped ×%d · cushion now +%.0f ms, %.0f ms held", core.dry - dryTold, core.jumps - jumpTold, core.extra / 48, core.fillMs)) }; dryTold = core.dry; jumpTold = core.jumps }
    if let t = core.surTake() { vlog("surround, 10 s from \(who.id): " + t + String(format: " · filled: sides %.1f rears %.1f heights %.1f", core.sideW, core.rearW, core.topW)) }
    if core.flips != flipTold { let f = core.flip, n = ["surround", "stereo upmixed", "stereo as it is"]; vlog(String(format: "%@ → %@ ×%d (fronts %.0f dB, the others %.0f dB)", n[f.from], n[f.to], core.flips - flipTold, 20 * log10(max(f.front, 1e-6)), 20 * log10(max(f.others, 1e-6)))); flipTold = core.flips }
    if let b = core.burst { core.burst = nil; vlog(String(format: "LOUDER: the source %.0f → %.0f dB, ours %.0f → %.0f dB · mode %d, volume put back ×%.2f", b.inWas, b.inDB, b.outWas, b.outDB, b.mode, b.gain)) }
    rxTick(); if open || ticks % 2 == 0 { show() }
    if io == .listening { if sound { wake() } else if rx == nil { idle += 1; if idle > (open ? 300 : 30) { idle = 0; AudioDeviceStop(card, pIn); if running(card) { AudioDeviceStart(card, pIn) } else { io = .asleep; tm?.invalidate(); tm = nil } } }; return }
    if sound { loud = Date(); if !playing { playing = true; say() } } else if Date().timeIntervalSince(loud) > 10 { if mayRest { rest(); return }; if playing { playing = false; say(); show() } }
    if !open || ticks % 10 == 0 { if !link.check() { vlog("the card had stopped leaving the sound whole: asked again") }; if feed != nil, CardFeed.owner(card) != getpid() { vlog("the card had stopped handing us the sound: starting afresh"); stopIO(); later(0.3); return }; tell(); if open { say() } }
    if open, (core.topW > 0) != saidUp { say() }   // the words change with the bars (Stuart 12-30: heights lit, "upmixed" a second later)
    if open { var r = bars.room; for c in 0..<LCH { r[c] = max(core.roomPk[c], r[c] * 0.8); core.roomPk[c] = 0 }
      let e = (0..<2).map { let p = core.outPk[$0]; core.outPk[$0] = 0; return max(p, bars.ears[$0] * 0.8) }; core.peakReset(); bars.set(r, e, core.over) } }
  /** how late the sound is heard, for players to hold the picture back (Live.tellDelay in Steer) */
  private func late(_ mode: Int, _ held: Double) -> Double { (core.path(mode) + (mode == 0 && solid && core.canSolid ? Double(Solid.late) : 0)) / 48 + held + Double(CA.late(out)) / max(1, rate) * 1000 + (rx == nil ? 0 : RX_LATE - core.lump / 48) }
  private func tell() { guard rate > 0, canTell, rx == nil else { return }; if core.quiet < 20, d.object(forKey: "lastMode") as? Int != core.mode { d.set(core.mode, forKey: "lastMode") }
    let was = teller.told, all = late(core.mode, core.holds); if teller.quiet(card, all, core.quiet) { vlog(String(format: "players told, in silence: %.0f ms (was %.0f)", all, was)) } }
  /** whose the delay is (Stuart 12-30: "172ms looks terrible for game mode can we show … VibeSurround + … Bluetooth"). The two add up to what players are told */
  var delay: String { guard io != .off, !held, playing, rate > 0 else { return "" }; return Self.split(late(core.mode, core.holds), Double(CA.own(out)) / rate * 1000, CA.link(out)) }
  nonisolated static func split(_ all: Double, _ own: Double, _ by: String) -> String { let t = all.rounded(), o = min(own.rounded(), t); return o < 1 ? String(format: "Delay: %.0f ms", t) : String(format: "Delay: %.0f ms VibeSurround + %.0f ms ", t - o, o) + by }
  private var saidUp = false
  private func say() { guard io != .off, !held else { return }; saidUp = core.topW > 0
    status = !playing ? "Ready: nothing playing" : (core.told == 1 ? "Atmos, in your room" : core.mode == 1 ? "Stereo, upmixed to 7.1.4" : core.mode == 2 ? "Stereo, passthrough" : core.topW > 0 ? "Surround, upmixed to 7.1.4" : "Surround, in your room") + (cut > 0.1 ? String(format: " · TOO LOUD: Trim down %.0f", cut.rounded(.up)) : "") }
  func quit() { for t in NSRunningApplication.runningApplications(withBundleIdentifier: TUNER) where t.bundleURL?.path.hasPrefix(Bundle.main.bundlePath) == true { t.terminate() }   // its settings window goes too
    stopIO(); if CA.uid(CA.defOut) == LIVE_UID, let a = CA.alive(out) ? out : CA.all().first(where: used) ?? speakers() { CA.leave(to: a); Thread.sleep(forTimeInterval: 0.1) }
    if CA.uid(CA.defOut) != LIVE_UID { CA.show(false) } }   // nobody plays the card without us: chosen, it would be silence
  /** ★ 12-27 the panel's sliders go INTO the settings window as it opens: it had its own, and closing it put them back over the panel's */
  func tune() { guard let u = Bundle.main.url(forResource: "VibeSurround Settings", withExtension: "app") else { return }
    if NSRunningApplication.runningApplications(withBundleIdentifier: TUNER).isEmpty, let t = UserDefaults(suiteName: TUNER) { t.set(game, forKey: "live.game"); t.set(true, forKey: "live.clear1"); t.set(true, forKey: "live.nolim"); t.set(vol, forKey: "live.vol2"); t.set(avol, forKey: "live.avol"); t.set(true, forKey: "live.big"); t.set(bass, forKey: "live.bass"); t.set(highs, forKey: "live.highs"); t.set(sbass, forKey: "live.sbass"); t.set(stereoUp, forKey: "live.stereoUp"); t.set(solid, forKey: "live.solid"); t.set(away, forKey: "live.away"); t.set(shighs, forKey: "live.shighs"); t.set(voices, forKey: "live.voices"); t.set(vroom, forKey: "live.vroom"); t.set(avoices, forKey: "live.avoices"); t.set(avroom, forKey: "live.avroom"); t.set(dlg, forKey: "live.dlg") }
    let c = NSWorkspace.OpenConfiguration(); c.arguments = ["--tune"]; NSWorkspace.shared.openApplication(at: u, configuration: c) }
  @Published var installing = false
  /** ★ 12-30 the main installer puts the card in; this is for a Mac that lost it. Its own signed installer opens, and we look for the card until it is there */
  func installer() { guard !installing, let u = CA.cardPkg else { return }; installing = true; status = "Follow the installer that opens"; NSWorkspace.shared.open(u); look(300) }
  private func look(_ n: Int) { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { let ok = CA.installed && { self.reconcile(); return self.hasCard && self.canTell && self.canWhole && self.canShare && self.canRaw }()
    if ok { self.installing = false; vlog("sound card ready"); self.reconcile() } else if CA.waiting { self.installing = false; self.status = "Restart your Mac to finish installing the sound card" } else if n > 0 { self.look(n - 1) } else { self.installing = false; self.reconcile() } } }
}

/** ★★ 12-30 THE INPUT DISPLAY (Stuart: "vibesurround will need a little input display like a real AV Receiver too"): what comes in, in the words a receiver uses, and which speakers the source itself has */
struct FrontPanel: View { let i: Input, lit: [Bool], from: String, playing: Bool, out: String, filled: Bool
  private let on = Color(red: 0.45, green: 0.93, blue: 1), dim = Color(red: 0.45, green: 0.93, blue: 1).opacity(0.17)
  private static let ROWS: [[(String, Int)]] = [[("TFL", 8), ("TFR", 9)], [("L", 0), ("C", 2), ("R", 1)], [("SL", 4), ("LFE", 3), ("SR", 5)], [("SBL", 6), ("SBR", 7)], [("TRL", 10), ("TRR", 11)]]
  private func box(_ t: String, _ v: Bool) -> some View { Text(t).font(.system(size: 9, weight: .semibold, design: .rounded)).frame(width: 27, height: 13).foregroundStyle(v ? Color.black : on.opacity(0.35)).background(RoundedRectangle(cornerRadius: 2).fill(v ? on : dim)) }
  private var dts: Bool { i.codec == "DTS" }
  private var title: String { dts ? "DTS" : !playing ? "NO SIGNAL" : i.name.isEmpty ? "…" : i.name == "PCM" ? (i.chans == 2 ? "PCM STEREO" : "PCM MULTICHANNEL") : i.kind == 1 ? "DOLBY ATMOS" : i.kind == 2 ? "\(i.name.uppercased()) \(i.layout)" : i.chans == 1 ? "\(i.name.uppercased()) MONO" : "\(i.name.uppercased()) STEREO" }
  private var how: String { dts ? "VibeSurround can't decode DTS. Turn passthrough off in \(from.isEmpty ? "the player" : from)" : i.raw ? "\(i.codec == "DD+" ? "Dolby Digital Plus" : "Dolby Digital"), undecoded" : i.name == "PCM" ? "48 kHz" : "PCM 48 kHz, decoded by \(from)" }
  private var figures: String { let k = i.kbps > 0 ? "\(i.kbps) kbps" : ""; if i.raw { return k + (k.isEmpty ? "" : "   ") + String(format: "%g kHz", Double(i.rate) / 1000) }; return i.name == "PCM" || k.isEmpty ? "" : "Source " + k }   // what comes down the cable, as a receiver shows it; a decoded song's own size is its source's
  var body: some View { HStack(alignment: .center, spacing: 8) {
    VStack(alignment: .leading, spacing: 3) { Text(title).font(.system(size: 16, weight: .semibold, design: .monospaced)).foregroundStyle(playing || dts ? on : on.opacity(0.4)).lineLimit(2).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
      if dts { Text(how).font(.system(size: 11, design: .monospaced)).fixedSize(horizontal: false, vertical: true) } else if playing { Text(from).font(.system(size: 12, design: .monospaced)); Text(how).font(.system(size: 11, design: .monospaced)).lineLimit(2).fixedSize(horizontal: false, vertical: true); if !figures.isEmpty { Text(figures).font(.system(size: 11, design: .monospaced)) }
        Text("OUT \(out)" + (i.kind == 1 ? "   PLACED" : out == "7.1.4" && i.chans <= 2 || filled ? "   UPMIX" : "")).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(.orange) } }.foregroundStyle(on.opacity(0.85)).frame(maxWidth: .infinity, alignment: .leading)
    VStack(spacing: 2) { ForEach(0..<5, id: \.self) { r in HStack(spacing: 2) { ForEach(Self.ROWS[r], id: \.1) { x in box(x.0, playing && lit[x.1]) } } } } }
    .padding(10).frame(minHeight: 92).background(RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.02, green: 0.05, blue: 0.07))).overlay(RoundedRectangle(cornerRadius: 6).stroke(.gray.opacity(0.4)))
    .accessibilityElement(children: .ignore).accessibilityLabel("Input: \(title), \(playing || dts ? how : "")").help("What comes in. The lit boxes are the speakers the source itself has") } }

/** ★★ 12-30 THE BARS ON THEIR OWN (Stuart: "peaking at 1w"): they were part of Surround, so ten times a second the whole menu was made again, sliders and all: 0.2 W became 0.9 W with it open.
 *  Now a moving bar redraws the bars and nothing else, and only when one has moved by half a point */
@MainActor final class Bars: ObservableObject { private(set) var room = [Float](repeating: 0, count: LCH), ears: [Float] = [0, 0]; var cut: Float = 0; @Published private(set) var seen = [Int](repeating: 0, count: LCH + 3)
  nonisolated static func tall(_ x: Float) -> Int { Int((88 * max(0, min(1, (20 * log10(max(x, 1e-6)) + 60) / 60))).rounded()) }   // in half points of 44
  func set(_ r: [Float], _ e: [Float], _ c: Float) { room = r; ears = e; cut = c; let n = (r + e).map(Self.tall) + [c > 0.1 ? 1 : 0]; if n != seen { seen = n } }
  func clear() { set(room.map { _ in 0 }, [0, 0], cut) } }
struct BarsView: View { @ObservedObject var b: Bars
  private struct Names: View, Equatable { var body: some View { HStack(alignment: .bottom, spacing: 3) { ForEach(0..<LCH, id: \.self) { c in Text(["L", "R", "C", "Sub", "Ls", "Rs", "Lb", "Rb", "Tf", "Tf", "Tr", "Tr"][c]).fixedSize().frame(width: 20) }; Spacer(minLength: 4); Text("Ears").fixedSize().frame(width: 35) }.font(.system(size: 11)).foregroundStyle(.secondary) } }
  var body: some View { let v = b.seen; VStack(spacing: 2) { Canvas { g, z in
      func one(_ x: CGFloat, _ h: Int, _ c: Color) { g.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 16, height: 44), cornerRadius: 2), with: .color(.gray.opacity(0.25))); let t = CGFloat(h) / 2; if t > 0 { g.fill(Path(roundedRect: CGRect(x: x, y: 44 - t, width: 16, height: t), cornerRadius: min(2, t / 2)), with: .color(c)) } }
      for c in 0..<LCH { one(CGFloat(c) * 23 + 2, v[c], c >= 8 ? .orange : c == 3 ? .purple : .green) }; for e in 0..<2 { one(z.width - 35 + CGFloat(e) * 19, v[LCH + e], v[LCH + 2] == 1 ? .red : .blue) } }.frame(height: 44)
    Names().equatable() } } }

/** ★ 12-30 the menu bar icon: a speaker wearing headphones (Stuart's idea, his pick "A"). Solid = on, outline = off. A template, so macOS colours it for the bar; holes by even-odd, never by erasing */
enum BarIcon {
  static let on = make(true), off = make(false)
  private static func make(_ full: Bool) -> NSImage { let m = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in NSColor.black.set()
      let band = NSBezierPath(); band.lineWidth = full ? 1.4 : 1.1; band.lineCapStyle = .round; band.move(to: NSPoint(x: 2.4, y: full ? 8.5 : 10)); band.line(to: NSPoint(x: 2.4, y: 10)); band.appendArc(withCenter: NSPoint(x: 9, y: 10), radius: 6.6, startAngle: 180, endAngle: 0, clockwise: true); band.line(to: NSPoint(x: 15.6, y: full ? 8.5 : 10)); band.stroke()
      func dot(_ y: CGFloat, _ d: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: 9 - d / 2, y: y - d / 2, width: d, height: d)) }
      let i: CGFloat = full ? 0 : 0.5, box = NSBezierPath(roundedRect: NSRect(x: 5, y: 1, width: 8, height: 12.5).insetBy(dx: i, dy: i), xRadius: 1.6 - i, yRadius: 1.6 - i), cups = [0.9, 14.1].map { NSBezierPath(roundedRect: NSRect(x: $0, y: 4.5, width: 3, height: 5.5).insetBy(dx: i, dy: i), xRadius: 1.5 - i, yRadius: 1.5 - i) }
      if full { box.append(dot(5.25, 5)); box.append(dot(5.25, 2.25)); box.append(dot(10.6, 2.2)); box.windingRule = .evenOdd; box.fill(); cups.forEach { $0.fill() } }
      else { for p in [box, dot(5.25, 4)] + cups { p.lineWidth = 1; p.stroke() }; dot(10.6, 1.8).fill() }
      return true }; m.isTemplate = true; m.accessibilityDescription = full ? "VibeSurround" : "VibeSurround, off"; return m }
  /** test: both, large and at menu bar size */
  static func picture(_ to: String) { let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 480, pixelsHigh: 240, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSColor(white: 0.93, alpha: 1).set(); NSRect(x: 0, y: 0, width: 480, height: 240).fill()
    for (k, m) in [on, off].enumerated() { let x = CGFloat(k * 240); m.draw(in: NSRect(x: x + 30, y: 50, width: 180, height: 180)); m.draw(in: NSRect(x: x + 102, y: 6, width: 36, height: 36)) }; try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: to)) }
}

/** ★ 12-30 the front panel's boxes for sound the player decoded, where nobody says which speakers it has (Stuart: "the channel lights still flicker": an LFE silent for 98 % of a scene). Heard once = there,
 *  until the sound stops, another app plays or it turns to stereo: a receiver shows what the soundtrack HAS; the bars show what sounds now */
struct Lights { private var on = [Bool](repeating: false, count: LCH), of = ""
  mutating func step(_ pk: [Float], _ who: String) -> [Bool] { if who != of { of = who; on = [Bool](repeating: false, count: LCH) }; for c in 0..<LCH where pk[c] > 1e-5 { on[c] = true }; return on } }

/** multichannel bass, treble, stereo bass, treble: his 12-29 lock for a pair not met before */
enum Tone { static let NEW = [0.0, 3, 3, 3]
  static func of(_ t: [String: [Double]], _ u: String) -> [Double] { guard let v = t[u], v.count == 4, v.allSatisfy({ $0.isFinite }) else { return NEW }; return v.map { min(8, max(0, $0)) } } }

struct Panel: View { @ObservedObject var s = Surround.shared; @ObservedObject var w = RoomWindow.shared; @State var login = SMAppService.mainApp.status == .enabled
  func slide(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ st: Double) -> some View { HStack { Text(t).frame(width: 84, alignment: .leading); Slider(value: v, in: r, step: st).labelsHidden(); Text(String(format: st < 1 ? "%+.1f" : "%+.0f dB", v.wrappedValue)).monospacedDigit().frame(width: 52, alignment: .trailing) } }
  func head(_ t: String) -> some View { Text(t).font(.headline) }
  /** ★ 12-29 HIS LIST (Stuart: "The menu should be a simple 7.1.4 Upmix/Passthrough, Bass/Treble, Volume Trim · Multichannel · App options"): all the rest is in Settings */
  @State private var sure = false
  private var whose: some View { Text("Bass and Treble: \(s.toneName)\nVolume Trim: \(s.playerName)").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).help("Each pair of headphones keeps its own Bass and Treble, and each app its own Volume Trim") }
  var body: some View { VStack(alignment: .leading, spacing: 10) {
    HStack { Text("VibeSurround").font(.title3).bold(); Spacer(); Toggle("VibeSurround", isOn: Binding(get: { s.live }, set: { s.on = $0 })).toggleStyle(.switch).labelsHidden().help("Off: your Mac's sound is untouched, and VibeSurround leaves the Sound menu") }
    VStack(alignment: .leading, spacing: 2) { Text(s.status).fixedSize(horizontal: false, vertical: true); if !s.outName.isEmpty { Text(s.outName).foregroundStyle(.secondary) }; if !s.delay.isEmpty { Text(s.delay).font(.caption).foregroundStyle(.secondary).help("How long after the picture the sound is heard. Video players are told, and wait for it") } }
    if s.live && s.hasCard { FrontPanel(i: s.input, lit: s.lit, from: s.playerName, playing: s.playing && !s.yielded, out: s.input.kind == 1 || s.input.chans > 2 || s.stereoUp ? "7.1.4" : "2.0", filled: s.input.kind != 1 && s.core.topW > 0) }
    if !s.hasCard || s.on && (!s.canTell || !s.canWhole || !s.canShare || !s.canRaw || s.oldName) { Button(s.hasCard ? "Update the sound card" : "Install the sound card") { s.installer() }.disabled(s.installing) }
    BarsView(b: s.bars)
    if s.roomNames.count > 0 || s.hasUnsaved { HStack { Text("Room").frame(width: 84, alignment: .leading); Picker("Room", selection: Binding(get: { s.roomName ?? Rooms.UNS }, set: { s.pick($0 == Rooms.UNS ? nil : $0) })) { Text(Rooms.DEF).tag(""); ForEach(s.roomNames, id: \.self) { Text($0).tag($0) }; if s.hasUnsaved || s.roomName == nil { Text(Rooms.UNS).tag(Rooms.UNS) } }.labelsHidden() }.disabled(s.yielded).help("Your own rooms. Make and save them in Settings") }
    Divider()
    if s.yielded { Text("Settings are open: move the sliders there").font(.callout).foregroundStyle(.orange) }
    Group { head("Stereo")
      Picker("Stereo", selection: $s.stereoUp) { Text("7.1.4 Upmix").tag(true); Text("Passthrough").tag(false) }.pickerStyle(.segmented).labelsHidden()
      if s.stereoUp { slide("Bass", $s.sbass, 0...8, 0.5); slide("Treble", $s.shighs, 0...8, 0.5); slide("Volume Trim", Binding(get: { s.vol - TRIM0 }, set: { s.vol = $0 + TRIM0 }), TRIMS, 1); whose } else { Text("The original, untouched").font(.callout).foregroundStyle(.secondary) }
      Divider()
      head("Multichannel").help("Atmos, 7.1 and 5.1: films and Atmos music"); slide("Bass", $s.bass, 0...8, 0.5); slide("Treble", $s.highs, 0...8, 0.5); slide("Dialogue", $s.dlg, -6...8, 0.5).help("The centre speaker, where most speech in a film is"); slide("Volume Trim", $s.avol, TRIMS, 1); HStack { whose; Spacer(); Button(sure ? "Reset them all?" : "Reset all trims") { if sure { s.resetTrims(); sure = false } else { sure = true; DispatchQueue.main.asyncAfter(deadline: .now() + 4) { sure = false } } }.controlSize(.small).tint(sure ? .red : nil).help("Every app's Volume Trim, stereo and multichannel, back to 0. Click twice") } }.disabled(s.yielded)
    Divider()
    head("App options")
    Toggle("Open at login", isOn: Binding(get: { login }, set: { v in try? v ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister(); login = SMAppService.mainApp.status == .enabled }))
    if s.current != 0 && CA.uid(s.current) != LIVE_UID { Toggle("Use with \(CA.name(s.current))", isOn: Binding(get: { s.used(s.current) }, set: { s.use($0) })).help("Headphones are used by themselves. Turn this on for anything else you want VibeSurround on, or off to leave these headphones alone") }
    // ★ 12-30 back in the menu (Stuart: "it was and should be in the menu bar"); Settings has the same switch, and the two follow each other
    Toggle("Game mode", isOn: Binding(get: { s.game }, set: { s.setGame($0) })).help("The sound arrives sooner, for games. It is more likely to skip, so leave it off for music and films. Bluetooth headphones add their own delay, which this cannot remove")
    HStack { Toggle("Room View", isOn: $w.shown).help("A small live window: where every sound is. Right-click it for its choices"); Spacer(); if w.shown { Toggle("On top", isOn: $w.onTop).help("Off: an ordinary window that others can cover. Opening this menu brings it back") } }
    HStack { Button("Settings…") { s.tune() }.disabled(!s.on || !s.hasCard).help(s.on ? "Speakers, AV receiver, room and upmix" : "Turn VibeSurround on first"); Spacer(); Menu("More") { Button("About VibeSurround") { Extras.about() }; Button("Welcome") { Extras.welcome() }; Button("See the latest version on GitHub") { NSWorkspace.shared.open(Extras.releases) }; Divider(); Button("Uninstall VibeSurround…") { DispatchQueue.main.async { Uninstall.ask() } } }.fixedSize(); Button("Quit") { NSApp.terminate(nil) } }
  }.padding(14).frame(width: 370).onAppear { s.listRooms(); s.panel(true); w.front(); login = SMAppService.mainApp.status == .enabled }.onDisappear { s.panel(false) } } }

/** test: a view as a picture, nothing on the screen */
@MainActor func snap(_ v: some View, _ w: CGFloat, _ path: String, dark: Bool = true) { let h = NSHostingView(rootView: v.background(Color(nsColor: .windowBackgroundColor)).environment(\.controlActiveState, .key)); h.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
  let n = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: w, height: 100), styleMask: [.borderless], backing: .buffered, defer: false); n.isReleasedWhenClosed = false; n.contentView = h; h.frame.size = h.fittingSize; n.setContentSize(h.fittingSize); h.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 0.5)
  if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)); print("picture", h.bounds.size) } }

var keepW: NSWindow?
final class Boss: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ n: Notification) { let e = ProcessInfo.processInfo.environment
    if let i = e["VS_IN"], let o = e["VS_OUT"], let r = e["VS_ROOM"] { MainActor.assumeIsolated { renderTest(i, o, r) }; exit(0) }
    if let h = e["VS_CLEAN"], let i = e["VS_IDS"] { MainActor.assumeIsolated { Uninstall.clean(URL(fileURLWithPath: h), keep: e["VS_KEEP"] != nil, ids: i.components(separatedBy: ",")) }; exit(0) }   // test: a made-up home folder
    if e["VS_LOGIC"] != nil { logicTest(); exit(0) }
    if e["VS_WHO"] != nil { let w = WhoPlays(""), c = CA.find(LIVE_UID) ?? 0, t = Date(); let a = w.look(c), t1 = Date(); for _ in 0..<100 { _ = w.look(c) }; print("card", c, "changed", a, "player", w.id, WhoPlays.name(w.id), String(format: "first %.1f ms, then %.2f ms each", t1.timeIntervalSince(t) * 1000, Date().timeIntervalSince(t1) * 10)); exit(0) }   // test: reads only
    if e["VS_RESET"] != nil, e["VS_ROOMS"] != nil { MainActor.assumeIsolated { let s = Surround.shared, d = UserDefaults.standard; s.avol = -5; s.vol = TRIM0 + 3; let a = d.dictionary(forKey: "trims") as? [String: Double] ?? [:], b = d.dictionary(forKey: "strims") as? [String: Double] ?? [:]; s.resetTrims()   // test, on a copy with its own settings
      print(a.values.contains(-5) && b.values.contains(3) ? "SAVED ok" : "SAVED BAD", a, b); print(s.avol == 0 && s.vol == TRIM0 && d.dictionary(forKey: "trims") as? [String: Double] == [WhoPlays.ALL: 0] && (d.dictionary(forKey: "strims") ?? [:]).isEmpty && d.double(forKey: "avol") == 0 && d.double(forKey: "vol") == TRIM0 ? "RESET ok" : "RESET BAD") }; exit(0) }
    if let p = e["VS_ICON"] { BarIcon.picture(p); exit(0) }   // test
    if e["VS_TONE"] != nil, e["VS_ROOMS"] != nil { MainActor.assumeIsolated { let s = Surround.shared; print(s.toneTest() ? "TONE ok" : "TONE BAD") }; exit(0) }   // test, on a copy with its own settings
    if e["VS_PICK"] != nil, e["VS_ROOMS"] != nil { MainActor.assumeIsolated { let s = Surround.shared; s.listRooms(); s.sbass = 5.5; s.vol = 7; s.stereoUp = false; for n in [""] + s.roomNames + [nil, ""] as [String?] { s.pick(n); let f = RoomFile.read(Rooms.now), w = Rooms.open(n)   // test: every room from the menu
      print(f?.sur.fir == w?.sur.fir && f?.st.fir == w?.st.fir && s.roomName == n && s.sbass == 5.5 && s.vol == 7 && !s.stereoUp && s.away == (w?.away ?? -1) && f?.head == w?.head ? "PICK ok  " : "PICK BAD ", n ?? Rooms.UNS, s.away, f?.head ?? "-") } }; exit(0) }
    if let o = e["VS_FRONT"] { MainActor.assumeIsolated { var a = Input(kind: 1, name: "Dolby Atmos", chans: 6, lfe: true, kbps: 768, rate: 48000, raw: true, codec: "DD+"), l = a.lit; for c in 8..<12 { l[c] = true }; var m = a; m.raw = false; let b = Input(kind: 2, name: "Dolby Digital", chans: 6, lfe: true, kbps: 448, rate: 48000, raw: false, codec: "ac-3"), p = Input(name: "PCM", chans: 2); a.kbps = 448; let z = [Bool](repeating: false, count: 12)
      snap(VStack { FrontPanel(i: a, lit: l, from: "TV", playing: true, out: "7.1.4", filled: false); FrontPanel(i: m, lit: l, from: "Music", playing: true, out: "7.1.4", filled: false); FrontPanel(i: b, lit: b.lit, from: "Music", playing: true, out: "7.1.4", filled: true); FrontPanel(i: p, lit: p.lit, from: "Safari", playing: true, out: "7.1.4", filled: false); FrontPanel(i: Input(), lit: z, from: "", playing: false, out: "7.1.4", filled: false); FrontPanel(i: Input(name: "DTS", raw: true, codec: "DTS"), lit: z, from: "VLC", playing: false, out: "7.1.4", filled: false) }.padding(14), 370, o) }; exit(0) }
    if let o = e["VS_SNAP"] { MainActor.assumeIsolated { snap(About(), 420, o + "-about.png"); snap(Welcome(done: {}), 440, o + "-welcome.png"); let s = Surround.shared; snap(Panel(), 370, o + "-on.png"); s.stereoUp = false; snap(Panel(), 370, o + "-pass.png", dark: false) }; exit(0) }
    if e["VS_PANEL"] != nil { MainActor.assumeIsolated { let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 370, height: 600), styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: Panel()); w.orderBack(nil); keepW = w; RoomWindow.shared.start()
      if let k = e["VS_MOVE"] { Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { let s = Surround.shared; s.bars.set((0..<LCH).map { _ in Float.random(in: 0.01...0.9) }, [0.5, Float.random(in: 0.1...0.9)], 0); if k == "all" { s.objectWillChange.send() } } } } }; return }   // test: the panel in a window, no sound card touched; VS_MOVE = the bars move, "all" = the whole menu made again each time, as before
    if let i = e["VS_ROOMPIC"], let r = e["VS_ROOM"], let o = e["VS_OUT"] { MainActor.assumeIsolated { roomTest(i, r, o) }; exit(0) }
    MainActor.assumeIsolated { Surround.shared.start(); RoomWindow.shared.start(); if !e.keys.contains(where: { $0.hasPrefix("VS_") }) { Extras.first() } } }
  func applicationWillTerminate(_ n: Notification) { if ProcessInfo.processInfo.environment["VS_PANEL"] == nil { MainActor.assumeIsolated { Surround.shared.quit() } } } }
/** test: a file through the room file and the engine → a WAV; the sliders as given (VS_SET bass,highs,stereo bass,volume,stereo highs) */
@MainActor func renderTest(_ i: String, _ o: String, _ room: String) { if ProcessInfo.processInfo.environment["VS_GAME"] != nil { LB = 128 }; VibeUpmix51.voicesDown = ProcessInfo.processInfo.environment["VS_VOICE"] != nil; let S = LB, R = LB * 15 / 16; guard let f = RoomFile.read(URL(fileURLWithPath: room)), let a = try? AVAudioFile(forReading: URL(fileURLWithPath: i)), let b = AVAudioPCMBuffer(pcmFormat: a.processingFormat, frameCapacity: AVAudioFrameCount(a.length)), (try? a.read(into: b)) != nil, let d = b.floatChannelData else { print("cannot read"); return }
  let v = (ProcessInfo.processInfo.environment["VS_SET"] ?? "0,0,0,0").split(separator: ",").compactMap { Double($0) }, k = LiveCore(), n = Int(b.frameLength), ch = Int(b.format.channelCount); f.statics(); k.foldC = f.foldC; k.stereoUp = ProcessInfo.processInfo.environment["VS_DRY"] == nil; k.level(v[3], surround: v.count > 5 ? v[5] : nil); k.still = true; k.solid = ProcessInfo.processInfo.environment["VS_SOLID"] != nil
  k.atmosApp = ProcessInfo.processInfo.environment["VS_MUSIC"] != nil; k.quick = ProcessInfo.processInfo.environment["VS_QUICK"] != nil; print(String(format: "engine: surround %.1f ms, stereo upmixed %.1f, as it is %.1f", k.path(0) / 48, k.path(1) / 48, k.path(2) / 48))
  let t0 = Date(); k.set(f.sur.spectra(v[0], v[1], clear: ProcessInfo.processInfo.environment["VS_OLD"] == nil, away: Double(ProcessInfo.processInfo.environment["VS_AWAY"] ?? "") ?? 0, voice: ProcessInfo.processInfo.environment["VS_AVOICE"] != nil, vroom: Double(ProcessInfo.processInfo.environment["VS_AROOM"] ?? "") ?? 1, dlg: Double(ProcessInfo.processInfo.environment["VS_DLG"] ?? "") ?? 0), f.st.spectra(v[2], v.count > 4 ? v[4] : 0, clear: false, up: true, voice: ProcessInfo.processInfo.environment["VS_VOICE"] != nil, vroom: Double(ProcessInfo.processInfo.environment["VS_VOICE"] ?? "") ?? 1), LiveUp(f.up)); print(String(format: "filters %.0f ms", Date().timeIntervalSince(t0) * 1000))
  let ob = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!, frameCapacity: AVAudioFrameCount(n + 48000))!, p = ob.floatChannelData!; var x = [Float](repeating: 0, count: S * ch), w = 0, due = 0, j = 0; let t1 = Date()
  defer { print(String(format: "highest peak %+.1f dB", 20 * log10(max(k.peak, 1e-6)))) }
  while j + S <= n { for q in 0..<S { for c in 0..<ch { x[q * ch + c] = d[c][j + q] } }; k.feed(x, ch, S); j += S; due += S; while due >= R { k.pull(p[0] + w, p[1] + w, 1, R, 48000); w += R; due -= R } }; print(String(format: "at the end: surround %.1f ms", k.path(0) / 48))
  ob.frameLength = AVAudioFrameCount(w); print(String(format: "%.2f %% of a core, gaps %d, jumps %d", Date().timeIntervalSince(t1) / (Double(n) / 48000) * 100, k.dry, k.jumps))
  if let g = try? AVAudioFile(forWriting: URL(fileURLWithPath: o), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true]) { try? g.write(from: ob) } }
func logicTest() {
  do { let k = LiveCore(); if let u = Bundle.main.url(forResource: "Room", withExtension: "vibesurround"), let b = try? Data(contentsOf: u), let f = try? PropertyListDecoder().decode(RoomFile.self, from: b) { k.set(f.sur.spectra(0, 3, clear: true)) } else { print("BAD  cushion: no room to test with") }; let h0 = k.holds, x = [Float](repeating: 0.1, count: 2 * LB); var l = [Float](repeating: 0, count: 480), r = l; _ = k.wears("AirPods")
    for _ in 0..<3 { for _ in 0..<(9600 / LB) { k.feed(x, 2, LB) }; for _ in 0..<40 { k.pull(&l, &r, 1, 480, 48000) } }   // runs dry
    let more = k.holds; _ = k.wears("AirPods"); let same = k.holds, gone = k.wears("Wired"), other = k.holds
    for (t, v) in [("cushion: a shortage adds to it", more > h0), ("cushion: the same pair again keeps it", same == more), ("cushion: other headphones start afresh", gone > 0 && other == h0), ("cushion: nothing to leave behind", k.wears("AirPods") == 0 && k.holds == h0)] { print(v ? "ok  " : "BAD ", t) } }
  do { var l = Lights(); func pk(_ on: [Int]) -> [Float] { (0..<LCH).map { on.contains($0) ? 0.1 : 0 } }; func n(_ b: [Bool]) -> [Int] { b.indices.filter { b[$0] } }
    let a = n(l.step(pk([0, 1, 2, 3]), "TV")), b = n(l.step(pk([0, 1]), "TV")), c = n(l.step(pk([]), "TV")), d = n(l.step(pk([4, 5]), "TV")), e = n(l.step(pk([0, 1]), "VLC")); l = Lights(); let f = n(l.step(pk([2]), "VLC"))
    for (t, v) in [("lights: as heard", a == [0, 1, 2, 3]), ("lights: a silent sub stays", b == [0, 1, 2, 3]), ("lights: a silent moment", c == [0, 1, 2, 3]), ("lights: more are added", d == [0, 1, 2, 3, 4, 5]), ("lights: another app starts afresh", e == [0, 1]), ("lights: after a stop", f == [2])] { print(v ? "ok  " : "BAD ", t) } }
  do { let t = ["jack": [0.0, 3, 3, 5], "bad": [1.0], "far": [99.0, -4, 3, 3]]; for (n, u, w) in [("tone: the pair he set", "jack", [0.0, 3, 3, 5]), ("tone: a pair not met", "airpods", Tone.NEW), ("tone: a broken entry", "bad", Tone.NEW), ("tone: kept in range", "far", [8.0, 0, 3, 3])] { print(Tone.of(t, u) == w ? "ok  " : "BAD ", n) } }
  for (n, i, w) in [("Music", "com.apple.Music", false), ("TV", "com.apple.TV", false), ("VLC", "org.videolan.vlc", false), ("Safari", "com.apple.Safari", false), ("a game", "com.capcom.re4", true), ("no name we know", "com.codeweavers.CrossOver", true)] { print(WhoPlays.game(i) == w ? "ok  " : "BAD ", "hurried:", n, w) }
  for (n, x, w) in [("bar: silence", Float(0), 0), ("bar: full", 1, 88), ("bar: over full", 2, 88), ("bar: -30 dB is half", 0.0316228, 44)] as [(String, Float, Int)] { print(Bars.tall(x) == w ? "ok  " : "BAD ", n) }
  do { let S = "|2026-12-30 09:03:57.011Z mus:CarwW4Vmb 47 x ", at = "activeFormat: tier: Spatial; bitrate: 768kbps; groupID: audio-atmos-2768; codec: ec+3; channels: 16; layout: 9.1.6; spatialized; multichannel", al = "activeFormat: tier: Lossless; groupID: audio-alac-stereo-44100-16; bitDepth: 16-bit; sampleRate: 44khz; codec: alac; channels: 2; layout: Stereo"   // Music's own lines, Protect Ya Neck
    let m = MusicSays(); func w(_ l: String...) { for x in l { m.line(S + x) } }; func ok(_ n: String, _ b: Bool) { print(b ? "ok  " : "BAD ", n) }
    w("ITEM BEGIN                 66805 66811"); ok("a song just begun: nothing known yet", m.now == nil); w("AUDIO CHANGE               66805 66811", at, "ITEM RESUME                66805 66811   0:00.00"); ok("Atmos", m.now?.kind == 1)
    w("AUDIO CHANGE               66812 66818", al); ok("the next song, loaded early, is stereo: still Atmos", m.now?.kind == 1); w("ITEM TICK                  66805 66811   0:10.00"); ok("ten seconds on: still Atmos", m.now?.kind == 1)
    w("ITEM END                   66805 66811", "ITEM BEGIN                 66812 66818"); ok("it runs into the stereo song", m.now?.kind == 3); w("AUDIO CHANGE               66812 66819", at); ok("Atmos waiting behind it: still stereo", m.now?.kind == 3); w("ITEM BEGIN                 66812 66819"); ok("then Atmos", m.now?.kind == 1)
    w("ITEM SECKEY BEGIN          skd://x/P000/s1/e1", "ITEM TICK somewhere"); ok("other lines change nothing", m.now?.kind == 1); w("AUDIO CHANGE               66812 66819", al); ok("a song that begins in stereo", m.now?.kind == 3); w("AUDIO CHANGE               66812 66819", at); ok("and turns to Atmos", m.now?.kind == 1); m.line("|x mus:Other 47 ITEM BEGIN 66812 66819"); ok("Music started again: asked anew", m.now == nil)
    let st = Input(kind: 3, name: "Lossless", chans: 2), a = Input(kind: 1), five = Input(kind: 2); ok("never says stereo while surround comes in", !st.fits(0) && st.fits(1) && st.fits(2)); ok("Atmos and 5.1 as before", a.fits(0) && a.fits(1) && five.fits(0) && !five.fits(1)) }
  func fill(_ f: inout LiveCore.Fill, _ s: Double, _ pk: Float = 0, more: Bool = false, silent: Bool = false) { for k in 0..<Int(s * 48000 / Double(LB)) { f.next(pk, more, true, !silent, silent && k >= 188) } }
  do { var f = LiveCore.Fill(), r = [(String, Bool)](); fill(&f, 7.5); r.append(("empty speakers wait 8 s", f.w == 0)); fill(&f, 3); r.append(("then are filled", f.w == 1)); fill(&f, 5, silent: true); r.append(("a pause leaves them filled", f.w == 1))
    fill(&f, 0.5, 0.1); r.append(("real sound there: ours leaves", f.w == 0)); fill(&f, 60); r.append(("and stays away", f.w == 0)); fill(&f, 3, silent: true); fill(&f, 11); r.append(("the next mix is asked again", f.w == 1))
    var g = LiveCore.Fill(); fill(&g, 30, more: true); r.append(("an Atmos mix's rears are left alone", g.w == 0)); f.next(0, false, false, true, false); r.append(("stereo: none", f.w == 0))
    var h = LiveCore.Fill(); for _ in 0..<(30 * 48000 / LB) { h.next(0, false, true, true, false, hold: true) }; r.append(("held: never filled", h.w == 0 && !h.own)); fill(&h, 11); r.append(("let go: filled", h.w == 1)); h.next(2e-6, false, true, true, false, lim: 1e-7); r.append(("a trace in the heights is Atmos", h.own)); var e = LiveCore.AtmosEar(); func hear(_ s: Double, _ t: Float, _ b: Float, _ m: Bool = true) -> Int { (0..<Int(s * 48000 / Double(LB))).reduce(0) { n, _ in n + (e.next(m, t, b, true, false) ? 1 : 0) } }
    r.append(("Apple Music, plain 5.1: may be filled", hear(20, 0, 0) == 0 && !e.held)); _ = hear(1, 0, 0.1); r.append(("sound in its rears: Atmos", e.held)); r.append(("20 s without: still", hear(20, 0, 0) == 0 && e.held)); r.append(("half a minute: asked again", hear(12, 0, 0) == 1 && !e.held)); _ = hear(1, 0, 0.1, false); r.append(("another app's rears: its own rule", !e.held)); for (n, ok) in r { print(ok ? "ok" : "BAD", n) } }
  for (n, a, o, b, w) in [("delay, AirPods Max", 172.0, 144.0, "Bluetooth", "Delay: 28 ms VibeSurround + 144 ms Bluetooth"), ("delay adds up when rounded", 171.6, 143.4, "Bluetooth", "Delay: 29 ms VibeSurround + 143 ms Bluetooth"), ("delay on a wire", 64.2, 1.6, "USB", "Delay: 62 ms VibeSurround + 2 ms USB"), ("delay, nothing of their own", 60, 0.3, "headphones", "Delay: 60 ms")] { let g = Surround.split(a, o, b); print(g == w ? "ok" : "BAD", n, g == w ? "" : g) }
  let W = { (d: [Float], was: Int) -> (String, Int) in RoomSense.tell(d.map { powf(10, $0 / 10) }, was) }   // fronts, centre, surrounds, heights, sub in dB
  for (n, d, was, w, r) in [("readout: usual", [50, 54, 46, 34, 60], 0, "dB against the fronts:  centre +4 · surrounds -4 · heights -16 · sub +10", 0), ("heights far over the fronts", [20, 24, 32, 47, 25], 0, "dB against the heights:  fronts -27 · centre -23 · surrounds -15 · sub -22", 3),
    ("only the heights", [-90, -90, -90, 47, -90], 0, "only the heights are playing", 3), ("a trace in the fronts", [7, -5, 3, 47, -9], 3, "only the heights are playing", 3), ("only a voice", [-90, 50, -90, -90, -90], 0, "only the centre is playing", 1),
    ("fronts at 17 under: stays on the heights", [33, 0, 0, 50, 0], 3, "dB against the heights:  fronts -17 · centre -50 · surrounds -50 · sub -50", 3), ("fronts at 17 under: stays on the fronts", [33, 0, 0, 50, 0], 0, "dB against the fronts:  centre -33 · surrounds -33 · heights +17 · sub -33", 0),
    ("fronts back", [40, 0, 0, 50, 0], 3, "dB against the fronts:  centre -40 · surrounds -40 · heights +10 · sub -40", 0), ("two alike: no swapping", [0, 0, 51, 50, 0], 3, "dB against the heights:  fronts -50 · centre -50 · surrounds +1 · sub -50", 3), ("only the sub", [-90, -90, -90, -90, 40], 0, "only the sub is playing", 0), ("silence", [-90, -90, -90, -90, -90], 3, "", 0),
    ("big sub alone does not move it", [40, 38, 30, 20, 75], 0, "dB against the fronts:  centre -2 · surrounds -10 · heights -20 · sub +35", 0)] as [(String, [Float], Int, String, Int)] { let g = W(d, was); print(g == (w, r) ? "ok" : "BAD", n, g == (w, r) ? "" : "\(g)") }
  let M = WhoPlays.MUSIC, T = "com.apple.TV"; for (n, a, w) in [("a film starts after Music", WhoPlays.choose([M, T], [M], M), T), ("both go on", WhoPlays.choose([M, T], [M, T], T), T), ("the film ends, Music is left", WhoPlays.choose([M], [M, T], T), M), ("nobody plays", WhoPlays.choose([], [M], M), M),
    ("Safari's helper", WhoPlays.face("com.apple.WebKit.GPU"), "com.apple.Safari"), ("Chrome's helper", WhoPlays.face("com.google.Chrome.helper"), "com.google.Chrome")] { print(a == w ? "ok  " : "BAD ", n, a) }
  for (n, a, w) in [("Music starts at 0", WhoPlays.trim([:], M), 0.0), ("a film app at -8", WhoPlays.trim([:], T), -8), ("its own once set", WhoPlays.trim([T: -6], T), -6), ("Music untouched by it", WhoPlays.trim([T: -6], M), 0), ("after a reset, a film app at 0", WhoPlays.trim([WhoPlays.ALL: 0], T), 0), ("after a reset, its own again once set", WhoPlays.trim([WhoPlays.ALL: 0, T: -7], T), -7), ("stereo starts at 0 everywhere", WhoPlays.stereo([:], T), 0), ("stereo, its own", WhoPlays.stereo(["vibe": 3], "vibe"), 3), ("stereo, the others untouched", WhoPlays.stereo(["vibe": 3], M), 0)] { print(a == w ? "ok  " : "BAD ", n, a) }
  for (n, v, w) in [("he picks them", picked(running: true, defIsOut: true, sinceTook: 60, sinceWear: 60), true), ("we just took over", picked(running: true, defIsOut: true, sinceTook: 0.2, sinceWear: 60), false), ("just put on", picked(running: true, defIsOut: true, sinceTook: 60, sinceWear: 1), false), ("another output", picked(running: true, defIsOut: false, sinceTook: 60, sinceWear: 60), false), ("they just connected", picked(running: false, defIsOut: true, sinceTook: 60, sinceWear: 60), false)] { print(v == w ? "ok  " : "BAD ", "pick:", n) }
  func t(_ n: String, _ a: Act, _ w: Act) { print(a == w ? "ok  " : "BAD ", n, a) }
  func D(on: Bool = true, y: Bool = false, card: Bool = true, dc: Bool, du: Bool = false, dcall: Bool = false, oa: Bool = true, ou: Bool = true, oc: Bool = false) -> Act { decide(on: on, yielded: y, card: card, defIsCard: dc, defUsed: du, defCall: dcall, outAlive: oa, outUsed: ou, outCall: oc) }
  t("AirPods connect", D(dc: false, du: true), .play); t("running", D(dc: true), .play); t("he picks the speakers", D(dc: false), .aside); t("AirPods taken off / away", D(dc: true, oa: false), .lost)
  t("call starts while playing", D(dc: true, oc: true), .handBack); t("… then the headphones are the output, call on", D(dc: false, du: true, dcall: true), .aside); t("call over", D(dc: false, du: true), .play)
  t("switched off while playing", D(on: false, dc: true), .handBack); t("off, headphones", D(on: false, dc: false, du: true), .aside); t("no card", D(card: false, dc: false, du: true), .nothing)
  t("tuner has the card", D(y: true, dc: true), .aside); t("switched off with settings open", D(on: false, y: true, dc: true), .handBack); t("unticked while playing", D(dc: true, ou: false), .handBack) }

@main struct VibeSurroundApp: App { @NSApplicationDelegateAdaptor(Boss.self) var boss; @ObservedObject var s = Surround.shared
  var body: some Scene { MenuBarExtra { Panel() } label: { Image(nsImage: s.live ? BarIcon.on : BarIcon.off) }.menuBarExtraStyle(.window) } }
