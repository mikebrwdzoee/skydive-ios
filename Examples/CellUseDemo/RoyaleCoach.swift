import DeviceHubMedia
import DeviceHubCore
import DeviceHubClient
import Foundation
import CoreVideo
import SwiftUI

struct RivalSample: Codable, Equatable, Sendable, Identifiable {
    var name: String
    var feature: [UInt8]
    var variant: String?
    var id: String { name.lowercased() + (variant.map { "#" + $0 } ?? "") }
    static let capacity = Int(ROYALE_MAX_RIVALS)
    static let key = "royale.rivals.v1"
    static func load() -> [Self] {
        var result = saved()
        guard let url = Bundle.main.url(forResource:"ArenaRivals",withExtension:"json"),
              let data = try? Data(contentsOf:url),
              let defaults = try? JSONDecoder().decode([Self].self,from:data) else { return result }
        let hidden = UserDefaults.standard.stringArray(forKey:key + ".hidden") ?? []
        for item in defaults where item.feature.count == 144 && result.count < capacity {
            if !hidden.contains(item.name.lowercased()) && !hidden.contains(item.id) && !result.contains(where: { $0.id == item.id }) { result.append(item) }
        }
        return result
    }
    private static func saved() -> [Self] {
        guard let data = UserDefaults.standard.data(forKey:key),
              let items = try? JSONDecoder().decode([Self].self,from:data),
              items.count <= capacity, items.allSatisfy({ $0.feature.count == 144 && !$0.name.isEmpty }) else { return [] }
        return items
    }

    private static let tornadoPreview: [UInt8] = {
        guard let file = Bundle.main.url(forResource:"ArenaNext",withExtension:"bin"),
              let bytes = try? Data(contentsOf:file), bytes.count == 144 else { return [] }
        return Array(bytes)
    }()
    static func preview(_ screen: PreparedScreen, deck:PracticeDeck, hand:[PracticeCard?]) -> String? {
        let pixel = screen.buffer
        guard !deck.cards.isEmpty, CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixel,.readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixel,.readOnly) }
        guard let data = CVPixelBufferGetBaseAddress(pixel)?.assumingMemoryBound(to:UInt8.self) else { return nil }
        var bytes = [UInt8](repeating:0,count:144)
        guard royale_sample(data,Int32(CVPixelBufferGetWidth(pixel)),Int32(CVPixelBufferGetHeight(pixel)),
            Int32(CVPixelBufferGetBytesPerRow(pixel)),66.0/709,1450.0/1536,0.05,&bytes) else { return nil }
        let index = Int(royale_match(bytes,deck.cards.flatMap(\.feature),Int32(deck.cards.count)))
        let next:String
        if deck.cards.indices.contains(index) { next = deck.cards[index].name }
        else if !tornadoPreview.isEmpty && royale_match(bytes,tornadoPreview,1) == 0 &&
            deck.cards.contains(where:{ $0.name.lowercased() == "tornado" }) { next = "Tornado" }
        else { return nil }
        return hand.contains(where:{ $0?.name == next }) ? nil : next
    }
    struct Bank {
        let pixels:[UInt8]
        let families:[UInt8]
        init(_ samples:[RivalSample]) {
            pixels = samples.flatMap(\.feature)
            families = samples.map { sample -> UInt8 in
                switch PushPlan.baseName(sample.name) {
                case "hog rider","hog","hogrider": return UInt8(ROYALE_RIDER)
                case "ice golem": return UInt8(ROYALE_ICE_GOLEM)
                case "musketeer": return UInt8(ROYALE_MUSKETEER)
                case "witch": return UInt8(ROYALE_WITCH)
                default: return PushPlan.baseName(sample.name).withCString { royale_unit_family($0) }
                }
            }
        }
    }
    static func balloon(_ screen:PreparedScreen) -> Int {
        let p = screen.buffer
        guard CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(p,.readOnly) == kCVReturnSuccess else { return 0 }
        defer { CVPixelBufferUnlockBaseAddress(p,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to:UInt8.self) else { return 0 }
        return Int(royale_balloon(base,Int32(CVPixelBufferGetWidth(p)),
                                  Int32(CVPixelBufferGetHeight(p)),Int32(CVPixelBufferGetBytesPerRow(p))))
    }
    static func inspect(_ screen:PreparedScreen, samples:[Self], center:CGPoint? = nil, cached:Bank? = nil) -> (Int,[UInt8],[Int32],[Int32],[UInt8],Int,[Int32],Int) {
        let p = screen.buffer
        guard CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(p,.readOnly) == kCVReturnSuccess else { return (0,[],[0,0],[],[],0,[],0) }
        defer { CVPixelBufferUnlockBaseAddress(p,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to:UInt8.self) else { return (0,[],[0,0],[],[],0,[],0) }
        let w = Int32(CVPixelBufferGetWidth(p)), h = Int32(CVPixelBufferGetHeight(p))
        let s = Int32(CVPixelBufferGetBytesPerRow(p))
        if let center {
            var feature = [UInt8](repeating:0,count:144)
            let ok = royale_sample(base,w,h,s,Double(center.x),Double(center.y),0.08,&feature)
            return (0,ok ? feature : [],[0,0],[],[],0,[],0)
        }
        var sides: [Int32] = [0,0]
        var details:[Int32] = [0,0,-1,-1]
        var matches = [UInt8](repeating:0,count:samples.count)
        var positions = matches
        var rider: [Int32] = [0,0,0,0]
        let bank = cached ?? Bank(samples)
        guard bank.families.count == samples.count, bank.pixels.count == samples.count * 144 else {
            return (0,[],[0,0],[],[],0,[],0)
        }
        let raw = royale_scan_lanes(base,w,h,s,bank.pixels,Int32(samples.count),
                                    &sides,&details,&matches,&positions,bank.families,&rider)
        var bridge = 0
        for i in samples.indices where positions[i] != 0 && ["x-bow","xbow"].contains(PushPlan.baseName(samples[i].name)) {
            bridge |= Int(positions[i])
        }
        // Rear buildings overlap tower labels, where the badge detector
        // deliberately skips pixels. Look for the cylinder itself instead.
        var rear: [UInt8] = []
        if let i = samples.firstIndex(where: { $0.name == "Elixir Collector" && $0.variant == "rear" }) {
            matches[i] = 0
            let ref = samples[i].feature
            var patch = [UInt8](repeating:0,count:144)
            var best = 19 * 144
            for edge in stride(from:78,through:228,by:3) {
                for x in [edge,709-edge] {
                    for y in stride(from:207,through:297,by:3) {
                        let offset = (y+6)*Int(h)/1536*Int(s) + x*Int(w)/709*4
                        let green = Int(base[offset+1])
                        guard Int(base[offset]) > green+32, Int(base[offset+2]) > green+32,
                              royale_sample(base,w,h,s,Double(x)/709,Double(y)/1536,0.08,&patch)
                        else { continue }
                        var score = 0
                        for k in patch.indices {
                            score += abs(Int(patch[k])-Int(ref[k]))
                            if score >= best { break }
                        }
                        if score < best {
                            best = score
                            rear = [UInt8(x/4),UInt8(y/4)]
                        }
                    }
                }
            }
        }
        return (Int(raw),rear,sides,details,matches,bridge,rider,Int(royale_pack(base,w,h,s)))
    }
}

struct RivalEditor: View {
    let frame: PreparedScreen?
    @Binding var point: CGPoint?
    @State private var samples = RivalSample.load()
    @State private var name = ""
    private var clean: String { String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(24)) }
    var body: some View {
        Section("Enemy examples · \(samples.count)/\(RivalSample.capacity)") {
            if let frame {
                if let point {
                    Text("Tap the center of an enemy troop just below its red health bar on the image above.")
                    TextField("Enemy card name",text:$name)
                    let feature = RivalSample.inspect(frame,samples:[],center:point).1
                    Button("Save enemy example") {
                        samples.removeAll { $0.id == clean.lowercased() }
                        samples.append(RivalSample(name:clean,feature:feature))
                        self.point = nil
                        name = ""
                    }.disabled(feature.isEmpty || clean.isEmpty || (samples.count >= RivalSample.capacity && !samples.contains { $0.id == clean.lowercased() }))
                    Button("Cancel example") { self.point = nil }
                } else {
                    Button("Mark enemy on image") { point = CGPoint(x:0.5,y:0.36) }
                    let (mask,_,_,_,matches,_,_,_) = RivalSample.inspect(frame,samples:samples)
                    Text(RoyaleCoach.lanes(mask))
                    ForEach(samples.indices,id:\.self) { i in
                        if matches.indices.contains(i) && matches[i] != 0 { Text("Possible " + samples[i].name) }
                    }
                }
            }
            ForEach(samples) { item in Text(item.name + (item.variant.map { " · " + $0 } ?? "")) }.onDelete { indices in
                let key = RivalSample.key + ".hidden"
                let hidden = UserDefaults.standard.stringArray(forKey:key) ?? []
                UserDefaults.standard.set(hidden + indices.map { samples[$0].id },forKey:key)
                samples.remove(atOffsets:indices)
            }
            Text("Use upright replay frames. Only trained troop appearances can match. Spells and missed plays make the cycle incomplete. Say Phone enemy followed by a name to log a missed play.")
                .font(.footnote).foregroundStyle(.secondary)
        }.onChange(of:samples) { _,items in
            if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data,forKey:RivalSample.key) }
        }
    }
}

struct RoyaleCoach {
    let deck = PracticeDeck.load()
    let samples = RivalSample.load()
    private lazy var bank = RivalSample.Bank(samples)
    var plan = PushPlan()
    var recent = [String]()
    var threat: Int32 = 0
    var anticipated: Int32 = 0
    private var contact = Date.distantPast
    var history = [String]()
    var summary = "Waiting for a readable elixir meter."
    var cue = ArenaCue.waiting
    var previousCue = ArenaCue.waiting
    private var priorBridge = 0
    var previous:[UInt8] = []
    private var rearReading:[UInt8] = []
    var seen = [String:Date]()
    var lastTime = Date.distantPast
    var lastTip = ""
    private var motion = [Int32](repeating:0,count:Int(ROYALE_FLIGHT_WORDS))
    private var motionStamp = Date.distantPast

    private mutating func watchThrow(_ screen:PreparedScreen) {
        let pixel = screen.buffer
        guard CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixel,.readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(pixel,.readOnly) }
        guard let p = CVPixelBufferGetBaseAddress(pixel)?.assumingMemoryBound(to:UInt8.self) else { return }
        let dt = lastFrame.timeIntervalSince(motionStamp)
        motionStamp = lastFrame
        let side = royale_flight(p,Int32(CVPixelBufferGetWidth(pixel)),Int32(CVPixelBufferGetHeight(pixel)),
                                 Int32(CVPixelBufferGetBytesPerRow(pixel)),&motion,Int32(min(1000,max(0,dt*1000))))
        if side != 0 {
            let base = motion.count - 15
            plan.incomingBarrel(side:Int(side),x:Int(motion[base+8]),y:Int(motion[base+9]),
                                eta:Int(motion[base+5]),at:lastFrame)
        }
    }
    var lastFrame = Date.distantPast
    var lastLane = 0
    var renderer: SkydiveRenderer?
    var cachedScreen: PreparedScreen?
    var cachedRead: PracticeReading?
    var selectedSlot: Int?
    var visibleLanes = 0
    var layout: Int32 = -1
    var renderHeight = 0
    var pendingAmount: Int?
    static func lanes(_ mask:Int) -> String {
        switch mask & 3 {
        case 1: return "Possible push left"
        case 2: return "Possible push right"
        case 3: return "Possible push both lanes"
        default: return "No clear push detected"
        }
    }
    var cycle: String {
        if recent.isEmpty { return "No enemy plays recorded." }
        return "Estimated last plays, oldest first. " + recent.joined(separator:", ")
    }
    mutating func log(_ name:String) -> String {
        let key = name.lowercased()
        seen[key] = Date()
        contact = Date()
        plan.remember(name)
        threat = PushPlan.classify(name)
        recent.removeAll { $0.lowercased() == key }
        recent.append(name)
        var note = name
        if recent.count > 4 { note += ". " + recent.removeFirst() + " may be back" }
        history = Array((history + [name]).suffix(32))
        anticipated = 0
        if history.count >= 5 {
            let possible = history[history.count-5]
            if !recent.contains(where:{ $0.lowercased() == possible.lowercased() }) {
                anticipated = PushPlan.classify(possible)
            }
        }
        return note
    }

    @MainActor mutating func scan(_ model:ProbeModel, announce:Bool = true) async -> String? {
        cue = .waiting
        guard model.backgrounded, let f = model.latestFrame, f.metadata.orientation == .portrait,
              f.metadata.generation.rawValue == model.session?.id.rawValue,
              f.metadata.receivedAt > lastFrame, -f.metadata.receivedAt.timeIntervalSinceNow < 1 else { return nil }
        // After any interruption require a second matching decision before input.
        if f.metadata.receivedAt.timeIntervalSince(lastFrame) > 0.9 {
            previousCue = .waiting
            previous = []
            priorBridge = 0
        }
        lastFrame = f.metadata.receivedAt
        let image = f.image
        let height = 2 * Int((360 * Double(image.height) / Double(image.width)).rounded())
        if renderer == nil || renderHeight != height {
            renderer = SkydiveRenderer(width:720,height:height)
            renderHeight = height
        }
        cachedScreen = await renderer?.prepare(image,time:lastFrame,compareWith:nil)
        cachedRead = nil
        selectedSlot = nil
        visibleLanes = 0
        layout = -1
        if let screen = cachedScreen {
            cachedRead = deck.read(screen)
            layout = PracticeTaps.surface(screen,reading:cachedRead)
            if (0..<4).contains(layout), let reading = cachedRead,
               let (slot, corrected) = deck.selectedHand(screen,normal:reading) {
                selectedSlot = slot
                cachedRead = corrected
            }
            plan.towers.update(screen,code:layout,time:lastFrame)
        }
        guard let screen = cachedScreen, let reading = cachedRead,
              reading.elixir >= 0 || (0..<4).contains(layout) else {
            previousCue = .waiting
            previous = []
            priorBridge = 0
            pendingAmount = nil
            summary = "Meter unclear. Check your markers."
            return nil
        }
        let (mask,rear,sides,details,matches,bridge,rider,pack) = RivalSample.inspect(screen,samples:samples,cached:bank)
        guard matches.count == samples.count && details.count == 4 else {
            previousCue = .waiting
            previous = []
            priorBridge = 0
            return nil
        }
        visibleLanes = (mask & 3) | ((mask >> 10) & 3)
        var kinds: [Int32] = [0,0]
        var goblins = [false,false]
        var projectiles = 0
        plan.bridgeSiege = priorBridge == bridge ? bridge : 0
        priorBridge = bridge
        plan.rocketLane = 0
        plan.towerTarget = ""
        plan.rearPump = nil
        if !previous.isEmpty && rear.count == 2 && rearReading.count == 2 &&
            abs(Int(rear[0])-Int(rearReading[0])) <= 2 && abs(Int(rear[1])-Int(rearReading[1])) <= 2 {
            let x = Int(rear[0])*4
            plan.rocketLane = x < 354 ? 1 : 2
            plan.rearPump = (x,Int(rear[1])*4)
            plan.towerTarget = "Elixir Collector"
        }
        rearReading = rear
        plan.witchAtTower = false
        plan.sparkyAtTower = false
        for side in 0..<2 {
            plan.badgeCounts[side] = (Int(sides[side]) >> 10) & 63
            let contacts = samples.indices.compactMap { i -> Int32? in
                guard matches[i] & (1 << side) != 0 else { return nil }
                let kind = PushPlan.classify(samples[i].name)
                if kind == PushPlan.goblins && matches[i] & (4 << side) != 0 { goblins[side] = true }
                if previous.indices.contains(i) && previous[i] & matches[i] & (1 << side) != 0 &&
                    ["x-bow","xbow","musketeer","firecracker","archer queen","princess","dart goblin","witch","wizard","ice wizard","executioner","magic archer","archers","bomber","bowler","sparky","cannon cart"].contains(PushPlan.baseName(samples[i].name)) {
                    projectiles |= 1 << side
                }
                // Require the same valuable target in the narrow tower zone
                // across frames. A moving troop outside it invalidates the cue.
                if previous.indices.contains(i) && previous[i] & matches[i] & (16 << side) != 0 &&
                    PushPlan.rocketValue(samples[i].name) > 0 &&
                    PushPlan.rocketValue(samples[i].name) > PushPlan.rocketValue(plan.towerTarget) {
                    plan.towerTarget = samples[i].name
                    plan.rearPump = nil
                    plan.rocketLane = side+1
                    plan.sparkyAtTower = PushPlan.baseName(samples[i].name) == "sparky"
                    plan.witchAtTower = PushPlan.baseName(samples[i].name) == "witch"
                }
                return kind
            }
            kinds[side] = plan.assess(contacts, lane:side)
        }
        plan.solo = layout == 0 || layout == 1
        plan.nextCard = RivalSample.preview(screen,deck:deck,hand:reading.hand)
        // Track the flight even while Barrel is out of hand or temporarily unreadable.
        // The cue still requires the actual card and enough elixir.
        if plan.solo {
            watchThrow(screen)
        } else {
            motionStamp = .distantPast
            plan.barrelSide = 0
        }
        visibleLanes |= plan.towerRoll | plan.towers.kingSwarm
        plan.evolved = reading.evolved
        plan.meter(reading.elixir,at:lastFrame)
        plan.track(details,at:lastFrame)
        // Late recovery if the throw was obscured: require actual Goblins
        // at tower depth, never an anonymous cluster of red labels.
        if plan.solo && plan.towerRoll == 0 && lastFrame >= plan.barrelCooldown {
            for i in 0..<2 where goblins[i] && plan.badgeCounts[i] >= 2 {
                plan.impact = lastFrame
                plan.landingX = 0
                plan.landingY = 130
                plan.barrelSide = i+1
                visibleLanes |= i+1
                break
            }
        }
        var nearWitch = plan.solo ? pack : 0, movingWitch = 0
        for i in matches.indices where matches[i] != 0 && PushPlan.classify(samples[i].name) == PushPlan.witch {
            nearWitch |= (Int(matches[i]) >> 4) & 3
            movingWitch |= Int(matches[i]) & 3
        }
        let locked = plan.witchWindow(nearWitch,moved:movingWitch,at:lastFrame)
        if (1...2).contains(locked), plan.rocketLane == 0 || (pack == locked && plan.rearPump == nil) {
            plan.sparkyAtTower = false
            plan.rocketLane = locked
            plan.witchAtTower = true
            plan.towerTarget = "Witch"
        }
        let canopy = plan.solo && visibleLanes != 0 ? RivalSample.balloon(screen) : 0
        plan.trackBalloon(canopy,visible:visibleLanes,at:lastFrame)
        if plan.balloonLane != 0 { kinds[plan.balloonLane-1] = 1 }
        plan.observe(mask,kinds:kinds,at:lastFrame,rider:rider)
        plan.protection(ready:reading.monkReady && selectedSlot == nil && layout == 0,
                        threats:projectiles,elixir:reading.elixir,at:lastFrame)
        let prior = previous
        previous = matches
        var enemy = ""
        for i in samples.indices where prior.indices.contains(i) && (matches[i] & prior[i]) != 0 {
            let name = samples[i].name
            let key = name.lowercased()
            let gap = -(seen[key] ?? Date.distantPast).timeIntervalSinceNow
            seen[key] = Date()
            if gap > 6 { enemy += " Possible " + log(name) + "." }
        }
        // Enemy tracking still advances between plays at zero elixir.
        guard reading.elixir >= 0 else {
            previousCue = .waiting
            pendingAmount = nil
            summary = "Tracking board · waiting for meter"
            return nil
        }
        let amount = reading.elixir
        let lanes = plan.danger
        if -contact.timeIntervalSinceNow > 6 { threat = 0 }
        let side = plan.defenseSide(lanes)
        if side > 0 { threat = plan.types[side-1] }
        let target = deck.cue(reading,lanes:lanes,threat:threat,anticipated:(-contact.timeIntervalSinceNow < 12 ? anticipated : 0),plan:plan)
        if layout == 0 || layout == 2 || selectedSlot != nil {
            let intercept = target.answersBarrel(plan.towerRoll)
            let rush = threat == 5 && plan.trackedHog & side != 0
            let towerShot = target.name == "Rocket" && plan.clearWitchShot
            let flank = plan.towers.kingSwarm != 0 && target.location == "Clear King flank"
            if target == previousCue || (plan.balloonLane != 0 && target.location == "Rocket incoming Balloon") || flank || intercept || rush || towerShot { cue = target }
            previousCue = target
        } else { previousCue = .waiting }
        let defending = lanes != 0
        var tip = defending ? Self.lanes(lanes) + ". " : ""
        if plan.far != 0 && lanes == 0 { tip += Self.lanes(plan.far) + " forming. " }
        if cue.slot > 0 {
            tip += cue.name + ". " + cue.location + "."
        } else if defending { tip += "Check defense." }
        else if plan.far == 0 && amount >= 9 { tip = "Near full. Check your hand." }
        let after: String
        if cue.slot > 0, let card = reading.hand[cue.slot-1] {
            after = " · " + String(amount-card.cost) + " left"
        } else { after = "" }
        let uncertain = (0..<2).contains { plan.badgeCounts[$0] > 0 && kinds[$0] == 0 }
        summary = "\(amount) elixir. " + tip + after + plan.towers.note + (uncertain ? " · Unknown contact" : "")
        defer { pendingAmount = amount }
        let urgent = defending && lastLane != lanes
        if !defending { lastLane = 0 }
        guard announce else { return nil }
        if !enemy.isEmpty { return enemy + (urgent ? " " + tip : "") }
        guard !tip.isEmpty, pendingAmount == amount || urgent,
              urgent || (-lastTime.timeIntervalSinceNow >= 6 && (tip != lastTip || -lastTime.timeIntervalSinceNow >= 20)) else { return nil }
        lastTime = Date()
        lastLane = lanes
        lastTip = tip
        return summary
    }
}
