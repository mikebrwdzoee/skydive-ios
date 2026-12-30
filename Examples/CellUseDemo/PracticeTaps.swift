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
    private var tracker = PlayTracker()
    private var protectedMonk = Date.distantPast
    private var selectedAt:Date?
    private var cancelledCard:UUID?
    private var retryAfter = Date.distantPast
    private var attempted:(String,Int,String)?
    private var next = Date.distantPast
    private(set) var armed = false
    var confirmed: (String,Int,String)?
    private var token = UUID()

    func disarm() {
        armed = false
        token = UUID()
    }
    private var processed = Date.distantPast
    func freshFeed(_ model:ProbeModel) -> Bool {
        if let frame = model.latestFrame {
            let stamp = frame.metadata.receivedAt
            let age = Date().timeIntervalSince(stamp)
            if frame.metadata.orientation != .portrait { diagnostic = "Hold phone upright" }
            else if stamp <= processed { diagnostic = "Waiting for a new frame" }
            else if !(0...0.35).contains(age) { diagnostic = "Frame age " + String(Int(age * 1000)) + " ms" }
            else { return true }
        } else { diagnostic = "No screen frame" }
        return false
    }
    func arm() {
        tracker = PlayTracker()
        selectedAt = nil
        cancelledCard = nil
        attempted = nil
        confirmed = nil
        placementMS = 0
        processed = Date()
        disarm()
        armed = true
        profile = -1
        diagnostic = "Checking layout"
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
        return (names.indices.contains(i) ? names[i] : "Other") + (i >= 2 ? " · review only" : (code % 2 == 1 ? " · card selected" : " · ready"))
    }
    func step(_ model:ProbeModel, coach:RoyaleCoach, cancelled: @MainActor () -> Bool = { false }) async -> String? {
        guard armed, let device = model.session, let frame = model.latestFrame, model.inputReady,
              frame.metadata.generation.rawValue == device.id.rawValue, model.backgrounded else {
            diagnostic = "Waiting for phone control"
            return nil
        }
        let sessionToken = token
        let stamp = coach.lastFrame
        let w = frame.image.width, h = frame.image.height
        func valid() -> Bool {
            !Task.isCancelled && !cancelled() && self.armed && self.token == sessionToken &&
            model.backgrounded && model.session?.id == device.id && model.inputReady &&
            model.latestFrame?.metadata.orientation == .portrait &&
            (0...0.35).contains(-stamp.timeIntervalSinceNow)
        }
        guard stamp > processed else { return nil }
        guard valid() else {
            diagnostic = "Scan expired · " + String(Int(-stamp.timeIntervalSinceNow * 1000)) + " ms"
            return nil
        }
        processed = stamp
        let code = coach.layout
        guard (0..<4).contains(code), profile < 0 || profile == Int(code)/2 else {
            diagnostic = "Waiting for the same arena"
            return nil
        }
        profile = Int(code)/2
        guard let read = coach.cachedRead, read.elixir >= 0 else {
            diagnostic = "Checking elixir"
            return nil
        }
        let deck = coach.deck
        let raised = coach.selectedSlot
        let boundary = code % 2 == 1
        func tap(_ x:Double,_ y:Double) async throws {
            try await PhoneInputDelivery.deliver(.tap(x:x,y:y),contextIsValid:{ valid() },send:{ event in
                try await device.command(CellUseRuntime.nativeCommand(event,width:w,height:h))
            })
        }
        func calibrated(_ slot:Int) -> Bool {
            guard (0..<4).contains(slot), deck.points.indices.contains(slot) else { return false }
            let point = deck.points[slot]
            return abs(Double(point.x)-Double(PracticeDeck.calibratedPoints[slot].x)) < 0.03 &&
                (0.85...0.91).contains(Double(point.y))
        }
        if tracker.cardID == nil {
            guard stamp >= next else { return nil }
            // An explicit takeover may start on a card already lifted.
            if let slot = raised, calibrated(slot), let card = read.hand[slot] {
                tracker.start(slot:slot,card:card,amount:read.elixir,at:stamp)
                diagnostic = "Found selected " + card.name
                return nil
            }
            guard !boundary && raised == nil else {
                diagnostic = "Checking raised portrait"
                return nil
            }
            // One attempt per confirmed deployment. Never interrupt a
            // selected card, a timed pull or an immediate tower finish.
            if code == 0 && read.monkReady && coach.plan.shouldProtect(at:stamp) && read.elixir >= 1 &&
                coach.plan.monkDeployed > protectedMonk && coach.plan.towers.rocketFinish == 0 &&
                coach.plan.towerRoll == 0 && (coach.plan.danger != 3 || coach.plan.towers.kingAtRisk || coach.plan.deep == 3) &&
                deck.cards.contains(where: { PushPlan.baseName($0.name) == "monk" }) {
                let deployment = coach.plan.monkDeployed
                diagnostic = "Monk protection against ranged attack"
                next = stamp.addingTimeInterval(0.45)
                do {
                    try await tap(635.0/709,1196.0/1536)
                    protectedMonk = deployment
                }
                catch { if valid() { diagnostic = "Monk protection unconfirmed" } }
                return nil
            }
            let cue = coach.cue
            let slot = cue.slot - 1
            guard calibrated(slot), let card = read.hand[slot],
                  card.name == cue.name, read.playable(slot) else {
                diagnostic = String(read.elixir) + " elixir · " + String(read.hand.compactMap { $0 }.count) +
                    "/4 cards · " + (coach.plan.danger != 0 ? "defending" : "watching")
                return nil
            }
            if cancelledCard == card.id && stamp < retryAfter {
                diagnostic = "Waiting after cancelled " + card.name
                return nil
            }
            let point = deck.points[slot]
            tracker.start(slot:slot,card:card,amount:read.elixir,at:stamp,cue:cue,danger:coach.plan.danger)
            selectedAt = Date()
            diagnostic = "Selecting " + card.name
            do { try await tap(Double(point.x),Double(point.y)) }
            catch { if valid() { diagnostic = "Checking selection" } }
            return nil
        }

        let slot = tracker.slot
        guard calibrated(slot) else { return nil }
        let current = read.hand[slot]
        let target = tracker.placement(coach.previousCue,at:stamp,plan:coach.plan,amount:read.elixir)
        let lane = target.x < 0.5 ? 1 : 2
        let name = PushPlan.baseName(current?.name ?? "")
        let spell = ["barbarian barrel","tornado","the log","log","arrows","zap","giant snowball",
                     "fireball","poison","royal delivery"].contains(name)
        let pressure = target.location == "Tower pressure" && target == coach.previousCue &&
            coach.plan.permitsTowerPressure(name,x:target.x,y:target.y)
        // Validate the live aim independently of the selected portrait.
        let towerRocket = name == "rocket" && coach.plan.solo && target.location.hasPrefix("Rocket ") &&
            (0.15...0.28).contains(target.y) && (coach.plan.danger == 0 ||
             (target.location == "Rocket low tower" && coach.plan.deep == 0 && coach.plan.trackedHog == 0 &&
              coach.plan.towerRoll == 0 && !coach.plan.towers.kingAtRisk) ||
             (target.location == "Rocket tower and support" && coach.plan.clearWitchShot)) &&
            (target.location == "Rocket low tower" ?
                coach.plan.towers.rocketFinish == (target.y < 0.2 ? 3 : lane) :
                coach.plan.rocketLane == lane)
        let aim = coach.plan.siegeAim(lane)
        let siegeRocket = name == "rocket" && target.location == "Rocket bridge X-Bow" &&
            aim?.x == target.x && aim?.y == target.y
        let balloonRocket = name == "rocket" && target.location == "Rocket incoming Balloon" &&
            coach.plan.solo && coach.plan.balloonLane == lane && coach.visibleLanes & lane != 0 &&
            target.x == coach.plan.balloonAim.x && target.y == coach.plan.balloonAim.y &&
            (0.43...0.61).contains(target.y)
        let rocket = towerRocket || siegeRocket || balloonRocket
        let wanted = target.slot == slot+1 && current?.name == target.name &&
            (0.1...0.9).contains(target.x) &&
            (pressure || rocket || (name != "rocket" && (0.48...0.74).contains(target.y) &&
                        (spell ? coach.visibleLanes & lane != 0 : boundary)))
        let towerRoll = target.answersBarrel(coach.plan.towerRoll)
        if wanted && towerRoll && coach.plan.impact.timeIntervalSinceNow > (name == "tornado" ? 0.10 : 0.38) {
            diagnostic = "Barrel ready · waiting for landing"
            return nil
        }
        let staging = name == "tornado" && !towerRoll && coach.plan.towers.kingSwarm == 0 &&
            coach.plan.preparingPull & lane != 0
        let replacement = target.slot - 1
        let newDefense = coach.plan.danger & lane != 0 &&
            (coach.plan.close & lane != 0 || coach.plan.trackedHog & lane != 0)
        let witchShot = target.name == "Rocket" && target.location == "Rocket tower and support" &&
            coach.plan.clearWitchShot && coach.plan.rocketLane == lane && (0.15...0.28).contains(target.y)
        let cappedCover = read.elixir == 10 && (coach.plan.stalledAtTen || coach.plan.danger & lane != 0) &&
            ["archers","lumberjack","monk","electro dragon"].contains(PushPlan.baseName(target.name))
        // A sustained full hand can leave a cancelled troop raised for
        // many seconds. Switch to the live rear play, then verify it anew.
        let rearSwitch = coach.plan.stalledAtTen && read.elixir == 10 &&
            coach.plan.danger == 0 && coach.plan.towerRoll == 0 &&
            target.y > 0.69 && ["Golem","Elixir Collector"].contains(target.name)
        let switchReady = raised == slot && replacement != slot && calibrated(replacement) &&
            read.playable(replacement) && read.hand[replacement]?.name == target.name &&
            target == coach.cue && (0.1...0.9).contains(target.x) &&
            (witchShot || balloonRocket || ((newDefense || towerRoll || cappedCover || rearSwitch) && (0.48...0.74).contains(target.y)))
        let action = tracker.observe(at:stamp,raised:raised,boundary:boundary,current:current?.id,
                                     amount:read.elixir,stillWanted:wanted,fresh:valid(),
                                     staging:staging,replacementReady:switchReady)
        switch action {
        case .wait:
            if staging && wanted {
                diagnostic = "Tornado ready · tracking Hog Rider"
                return nil
            }
            if tracker.released {
                diagnostic = "Waiting for selection to clear"
                return nil
            }
            diagnostic = raised != nil ? "Checking selected card" : "Checking hand change"
        case .confirmed:
            confirmed = attempted
            tracker = PlayTracker()
            attempted = nil
            diagnostic = "Placement confirmed"
        case .reassess:
            tracker = PlayTracker()
            attempted = nil
            next = stamp.addingTimeInterval(0.18)
            diagnostic = "Reading new hand"
        case .release, .replace:
            cancelledCard = tracker.cardID
            retryAfter = stamp.addingTimeInterval(2)
            // Switch once instead of trying to deselect an obsolete push.
            // The new tracker must still verify the lifted card on later frames.
            if switchReady, let unit = read.hand[replacement], valid() {
                let point = deck.points[replacement]
                attempted = nil
                tracker.start(slot:replacement,card:unit,amount:read.elixir,at:stamp,
                              cue:target,danger:coach.plan.danger)
                selectedAt = Date()
                diagnostic = "Switching to " + unit.name
                do { try await tap(Double(point.x),Double(point.y)) }
                catch { if valid() { diagnostic = "Checking defender selection" } }
                return nil
            }
            guard action == .release else { return nil }
            selectedAt = nil
            let point = deck.points[slot]
            diagnostic = "Target changed · clearing selection"
            do { try await tap(Double(point.x),Double(point.y)) }
            catch { if valid() { diagnostic = "Checking hand again" } }
        case .place:
            let defending = towerRoll || coach.plan.lane != 0 || coach.plan.danger != 0
            attempted = (target.name,lane,coach.plan.context(target.name,defending,towerRoll ? 12 : coach.threat))
            diagnostic = "Placing " + target.name
            do {
                try await tap(target.x,target.y)
                guard token == sessionToken else { return nil }
                if let start = selectedAt { placementMS = Int(Date().timeIntervalSince(start)*1000) }
                selectedAt = nil
                next = Date().addingTimeInterval(0.35)
            } catch { if valid() { diagnostic = "Checking placement" } }
        }
        return nil
    }
}
