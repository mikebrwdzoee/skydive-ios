import Foundation
import CoreVideo
import CellUse
import CellUseRuntime
import DeviceHubClient
import DeviceHubCore
import DeviceHubMedia

// Paired phone input only. Recheck a newer selected-card frame before placement.
@MainActor final class PracticeTaps {
    static let anchors: [UInt8] = {
        guard let url = Bundle.main.url(forResource:"ArenaHUD",withExtension:"bin"),
              let data = try? Data(contentsOf:url), data.count >= 432, data.count % 432 == 0 else { return [] }
        return Array(data)
    }()
    private(set) var diagnostic = "Waiting for a battle"
    private var profile = -1
    private(set) var placementMS = 0
    private var verifyBy = Date.distantPast
    private var next = Date.distantPast
    private(set) var armed = false
    private var previous = ArenaCue.waiting
    private var spent: UUID?
    private var pendingPlay: (String,Int,String,Int,Int)?
    // A missed action earns one new decision, never a replay of either tap.
    private var retryUsed = false
    private var recovery: (slot:Int,card:PracticeCard)?
    private var neutralFrames = 0
    private var selectedSince: Date?
    private var settledOtherFrames = 0
    // A missing portrait must not block three readable alternatives forever.
    // Never infer a successful play from this fallback or retry a stale tap.
    private func otherSlotsReady(_ read:PracticeReading, slot:Int) -> Bool {
        let clear = processed >= verifyBy && read.hand[slot] == nil &&
            read.hand.compactMap { $0 }.count == 3 && read.elixir >= 9
        settledOtherFrames = clear ? settledOtherFrames + 1 : 0
        return settledOtherFrames >= 3
    }
    var confirmed: (String,Int,String)?
    private var invalid = 0
    private var token = UUID()

    func disarm() {
        armed = false
        previous = .waiting
        token = UUID()
    }
    private var processed = Date.distantPast
    private var waitingSince: Date?
    private(set) var ready = false
    func checkFeed(_ model:ProbeModel) -> String? {
        ready = false
        let now = Date()
        if let frame = model.latestFrame {
            let stamp = frame.metadata.receivedAt
            let age = now.timeIntervalSince(stamp)
            if frame.metadata.orientation != .portrait { diagnostic = "Hold phone upright" }
            else if stamp <= processed { diagnostic = "Waiting for a new frame" }
            else if !(0...0.35).contains(age) { diagnostic = "Frame age " + String(Int(age * 1000)) + " ms" }
            else { waitingSince = nil; ready = true; return nil }
        } else { diagnostic = "No screen frame" }
        if waitingSince == nil { waitingSince = now }
        if let start = waitingSince {
            if now.timeIntervalSince(start) > 0.75 { previous = .waiting }
            if now.timeIntervalSince(start) >= 12 { disarm(); return diagnostic + ". Taps off." }
        }
        return nil
    }
    func arm() {
        pendingPlay = nil
        recovery = nil
        settledOtherFrames = 0
        retryUsed = false
        neutralFrames = 0
        selectedSince = nil
        confirmed = nil
        placementMS = 0
        processed = Date()
        waitingSince = nil
        disarm()
        armed = true
        profile = -1
        diagnostic = "Checking layout"
        spent = nil
        invalid = 0
        next = Date()
    }
    static func surface(_ screen:PreparedScreen, reading:PracticeReading? = nil) -> Int32 {
        let p = screen.buffer
        guard CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(p,.readOnly) == kCVReturnSuccess else { return -1 }
        defer { CVPixelBufferUnlockBaseAddress(p,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to:UInt8.self) else { return -1 }
        let w = Int32(CVPixelBufferGetWidth(p)), h = Int32(CVPixelBufferGetHeight(p))
        let stride = Int32(CVPixelBufferGetBytesPerRow(p))
        for i in 0..<(anchors.count / 432) {
            let result = anchors.withUnsafeBufferPointer { buffer in
                royale_surface(base,w,h,stride,buffer.baseAddress?.advanced(by:i*432),432)
            }
            if result >= 0 { return Int32(i*2) + result }
        }
        if anchors.count >= 432, let reading, reading.elixir >= 0,
           reading.hand.compactMap({ $0 }).count >= 2 {
            return royale_solo_hud(base,w,h,stride,anchors,432)
        }
        return -1
    }
    static func label(_ code:Int32) -> String {
        guard code >= 0 else { return anchors.isEmpty ? "Missing profile data" : "Unrecognized layout" }
        let names = ["Solo","Two kings","Winter","Ice","Pink"]
        let i = Int(code)/2
        return (names.indices.contains(i) ? names[i] : "Other") + (i >= 2 ? " · review only" : (code % 2 == 1 ? " · deselect card" : " · ready"))
    }
    private func pause(_ reason:String) -> String? {
        diagnostic = reason
        previous = .waiting
        invalid += 1
        if invalid < 6 { return nil }
        disarm()
        return reason + ". Taps off."
    }
    private func recheck(_ slot:Int, _ card:PracticeCard, cancelledPlay:Bool = false) -> String? {
        if !cancelledPlay && retryUsed {
            disarm()
            return "Repeated missed play. Check selection. Taps off."
        }
        if !cancelledPlay { retryUsed = true }
        settledOtherFrames = 0
        recovery = (slot,card)
        neutralFrames = 0
        previous = .waiting
        spent = nil
        pendingPlay = nil
        processed = Date()
        verifyBy = processed.addingTimeInterval(2)
        diagnostic = cancelledPlay ? "Threat appeared · checking hand" : "Checking missed play"
        return nil
    }
    func step(_ model:ProbeModel, coach:RoyaleCoach, cancelled: @MainActor () -> Bool = { false }) async -> String? {
        guard armed else { return nil }
        let sessionToken = token
        guard let device = model.session, model.backgrounded, model.inputReady,
              let renderer = coach.renderer, !UserDefaults.standard.bool(forKey:"practice.enabled") else {
            disarm()
            return "Taps off."
        }
        let cue = coach.cue
        let deck = coach.deck
        func valid(_ stamp:Date) -> Bool {
            !Task.isCancelled && !cancelled() && self.armed && self.token == sessionToken && model.backgrounded &&
            model.session?.id == device.id && model.inputReady && model.latestFrame?.metadata.orientation == .portrait &&
            (0...0.35).contains(-stamp.timeIntervalSinceNow) && !UserDefaults.standard.bool(forKey:"practice.enabled")
        }
        guard let frame = model.latestFrame, frame.metadata.generation.rawValue == device.id.rawValue, valid(frame.metadata.receivedAt) else { return nil }
        guard frame.metadata.receivedAt > processed else { return nil }
        processed = frame.metadata.receivedAt
        waitingSince = nil
        let same = processed == coach.lastFrame
        let prepared: PreparedScreen?
        if same { prepared = coach.cachedScreen }
        else { prepared = await renderer.prepare(frame.image,time:processed,compareWith:nil) }
        guard valid(frame.metadata.receivedAt) else { return nil }
        guard let screen = prepared else { return pause("Frame processing failed") }
        let observed = same ? coach.cachedRead : deck.read(screen)
        let code = same ? coach.layout : Self.surface(screen,reading:observed)
        diagnostic = Self.label(code)
        guard code >= 0 && code < 4 else { return pause(diagnostic) }
        guard profile < 0 || profile == Int(code)/2 else {
            disarm()
            return "Arena changed. Taps off."
        }
        profile = Int(code)/2
        if code % 2 == 1 {
            previous = .waiting
            neutralFrames = 0
            if selectedSince == nil { selectedSince = processed }
            if let since = selectedSince, processed.timeIntervalSince(since) >= 2 {
                disarm()
                return "Deselect the card. Taps off."
            }
            return nil
        }
        selectedSince = nil
        guard let read = observed, read.elixir >= 0 else {
            previous = .waiting
            neutralFrames = 0
            diagnostic = "Waiting for elixir"
            return nil
        }
        if cue.slot == 0 {
            let known = read.hand.compactMap { $0 }.count
            diagnostic += " · " + String(read.elixir) + " elixir · " + String(known) + "/4 cards"
            diagnostic += coach.plan.danger != 0 ? " · defending" : (coach.plan.far != 0 ? " · distant threat" : " · waiting")
        }
        invalid = 0
        if let check = recovery {
            diagnostic = "Checking hand after missed play"
            let neutral = read.hand[check.slot] != nil &&
                !deck.hasRaisedCard(screen,slot:check.slot,card:check.card)
            neutralFrames = neutral ? neutralFrames + 1 : 0
            if neutralFrames >= 2 || otherSlotsReady(read,slot:check.slot) {
                recovery = nil
                settledOtherFrames = 0
            }
            else if !neutral && Date() >= verifyBy {
                diagnostic = "Waiting for slot " + String(check.slot+1) + " to settle"
            }
            return nil
        }
        if let spent, let play = pendingPlay {
            let oldCard = read.hand[play.3]
            diagnostic = "Checking " + play.0 + " placement"
            if !read.hand.contains(where:{ $0?.id == spent }) &&
                (oldCard != nil || read.elixir <= play.4) {
                confirmed = (play.0,play.1,play.2)
                pendingPlay = nil
                self.spent = nil
                retryUsed = false
            } else if Date() >= verifyBy {
                // A rotating slot can be blank until its replacement arrives.
                guard let card = oldCard else {
                    if otherSlotsReady(read,slot:play.3) {
                        pendingPlay = nil
                        self.spent = nil
                        settledOtherFrames = 0
                        previous = .waiting
                        diagnostic = "Slot unreadable · reassessing hand"
                    }
                    return nil
                }
                guard card.id == spent, read.elixir > play.4 else {
                    disarm()
                    return "Play unverified. Taps off."
                }
                return recheck(play.3,card)
            }
            return nil
        }
        let stable = same || previous == cue
        previous = cue
        guard stable, cue.slot > 0, read.hand.indices.contains(cue.slot-1), Date() >= next,
              let card = read.hand[cue.slot-1], card.name == cue.name, read.elixir >= card.cost else { return nil }
        func incoming(_ image:PreparedScreen) -> Int {
            let raw = RivalSample.inspect(image,samples:[]).0
            return (raw & 3) | ((raw >> 10) & 3)
        }
        let visible = incoming(screen)
        let lanes = coach.plan.danger | visible
        let defending = coach.plan.lane != 0 || lanes != 0
        guard deck.cue(read,lanes:lanes,threat:coach.threat,anticipated:coach.anticipated,plan:coach.plan) == cue else { return nil }
        let name = card.name.lowercased()
        let spell = name.contains("tornado") || name.contains("barbarian barrel")
        let lane = cue.x < 0.5 ? 1 : 2
        if spell && (visible & lane == 0 || deck.hasRaisedCard(screen,slot:cue.slot-1,card:card)) { return nil }
        let point = deck.points[cue.slot-1]
        guard abs(Double(point.x)-Double(PracticeDeck.calibratedPoints[cue.slot-1].x)) < 0.03,
              (0.85...0.91).contains(Double(point.y)), (0.48...0.74).contains(cue.y) else { return nil }
        let w = frame.image.width, h = frame.image.height
        func tap(_ x:Double,_ y:Double,_ stamp:Date) async throws {
            try await PhoneInputDelivery.deliver(.tap(x:x,y:y),contextIsValid:{ valid(stamp) },send:{ event in
                try await device.command(CellUseRuntime.nativeCommand(event,width:w,height:h))
            })
        }
        do {
            // The boundary alone cannot tell which card is selected. Match the
            // raised portrait in the intended slot, not a resting neighbor.
            var lifted = deck
            lifted.points[cue.slot-1].y -= 20.0/1536.0
            let sent = Date()
            try await tap(Double(point.x),Double(point.y),frame.metadata.receivedAt)
            // A frame can arrive before the input transport acknowledges the tap.
            var inspected = sent
            var lastDanger = 0
            var spellFrames = 0
            var sawSelection = false
            while Date().timeIntervalSince(sent) < 1.35 {
                guard armed, token == sessionToken, !Task.isCancelled else { return nil }
                if cancelled() { break }
                guard let after = model.latestFrame,
                      after.metadata.generation.rawValue == device.id.rawValue,
                      after.image.width == w, after.image.height == h else { break }
                guard valid(after.metadata.receivedAt), after.metadata.receivedAt > inspected else {
                    try await Task.sleep(for:.milliseconds(12))
                    continue
                }
                inspected = after.metadata.receivedAt
                guard let check = await renderer.prepare(after.image,time:after.metadata.receivedAt,compareWith:nil) else { break }
                let raised = lifted.read(check)
                let phase = Self.surface(check,reading:raised)
                guard valid(inspected) else { break }
                if phase < 0 { spellFrames = 0; lastDanger = 0; continue }
                guard phase == code || phase == code + 1 else { break }
                let selected = spell ? (phase == code && deck.hasRaisedCard(check,slot:cue.slot-1,card:card)) : phase == code + 1
                guard selected else { spellFrames = 0; lastDanger = 0; continue }
                sawSelection = true
                guard let current = raised, current.elixir >= card.cost,
                      current.hand[cue.slot-1]?.id == card.id else {
                    spellFrames = 0
                    lastDanger = 0
                    continue
                }
                let now = incoming(check)
                if spell {
                    // A spell has no troop boundary. Both raised portrait and
                    // target lane must persist on two different fresh frames.
                    guard now & lane != 0 else { spellFrames = 0; continue }
                    if cue.location.contains("King pull") {
                        let board = RivalSample.inspect(check,samples:[]).0
                        let wide = ((board >> 20) & lane) != 0
                        guard ((board >> 18) & lane) != 0, ((board >> 16) & lane) == 0,
                              wide == cue.location.contains("outside") else {
                            try await tap(Double(point.x),Double(point.y),inspected)
                            return recheck(cue.slot-1,card,cancelledPlay:true)
                        }
                    }
                    spellFrames += 1
                    if spellFrames < 2 { continue }
                } else if !defending && now != 0 {
                    // A second sighting can interrupt a push before spending.
                    if lastDanger & now == 0 { lastDanger = now; continue }
                    guard deck.hasRaisedCard(check,slot:cue.slot-1,card:card) else { continue }
                    try await tap(Double(point.x),Double(point.y),inspected)
                    guard armed, token == sessionToken else { return nil }
                    return recheck(cue.slot-1,card,cancelledPlay:true)
                }
                try await tap(cue.x,cue.y,after.metadata.receivedAt)
                guard armed, token == sessionToken else { return nil }
                processed = Date()
                placementMS = Int(processed.timeIntervalSince(sent)*1000)
                verifyBy = processed.addingTimeInterval(1.5)
                previous = .waiting
                settledOtherFrames = 0
                spent = card.id
                pendingPlay = (card.name,lane,coach.plan.context(card.name,defending,coach.threat),cue.slot-1,read.elixir-card.cost+1)
                next = processed.addingTimeInterval(0.48)
                return nil
            }
            if sawSelection && valid(inspected), let last = model.latestFrame,
               last.metadata.receivedAt == inspected,
               let check = await renderer.prepare(last.image,time:inspected,compareWith:nil),
               valid(inspected), Self.surface(check,reading:deck.read(check)) == code,
               !deck.hasRaisedCard(check,slot:cue.slot-1,card:card) {
                return recheck(cue.slot-1,card)
            }
            if !sawSelection && valid(inspected) && inspected > sent {
                return recheck(cue.slot-1,card)
            }
        } catch { }
        guard armed, token == sessionToken else { return nil }
        disarm()
        return "Selection unverified. Taps off."
    }
}
