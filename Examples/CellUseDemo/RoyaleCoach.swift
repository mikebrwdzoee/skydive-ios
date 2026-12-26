import DeviceHubMedia
import DeviceHubCore
import DeviceHubClient
import Foundation
import CoreVideo
import SwiftUI

struct RivalSample: Codable, Equatable, Sendable, Identifiable {
    var name: String
    var feature: [UInt8]
    var id: String { name.lowercased() }
    static let capacity = Int(ROYALE_MAX_RIVALS)
    static let key = "royale.rivals.v1"
    static func load() -> [Self] {
        var result = saved()
        guard let url = Bundle.main.url(forResource:"ArenaRivals",withExtension:"json"),
              let data = try? Data(contentsOf:url),
              let defaults = try? JSONDecoder().decode([Self].self,from:data) else { return result }
        let hidden = UserDefaults.standard.stringArray(forKey:key + ".hidden") ?? []
        for item in defaults where item.feature.count == 144 && result.count < capacity {
            if !hidden.contains(item.id) && !result.contains(where: { $0.id == item.id }) { result.append(item) }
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
    static func inspect(_ screen:PreparedScreen, samples:[Self], center:CGPoint? = nil) -> (Int,[UInt8],[Int32],[Int32],[UInt8]) {
        let p = screen.buffer
        guard CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(p,.readOnly) == kCVReturnSuccess else { return (0,[],[0,0],[],[]) }
        defer { CVPixelBufferUnlockBaseAddress(p,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to:UInt8.self) else { return (0,[],[0,0],[],[]) }
        let w = Int32(CVPixelBufferGetWidth(p)), h = Int32(CVPixelBufferGetHeight(p))
        let s = Int32(CVPixelBufferGetBytesPerRow(p))
        if let center {
            var feature = [UInt8](repeating:0,count:144)
            let ok = royale_sample(base,w,h,s,Double(center.x),Double(center.y),0.08,&feature)
            return (0,ok ? feature : [],[0,0],[],[])
        }
        var sides: [Int32] = [0,0]
        var details:[Int32] = [0,0,-1,-1]
        var matches = [UInt8](repeating:0,count:samples.count)
        let raw = royale_scan(base,w,h,s,samples.flatMap(\.feature),Int32(samples.count),&sides,&details,&matches)
        return (Int(raw),[],sides,details,matches)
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
                    let (mask,_,_,_,matches) = RivalSample.inspect(frame,samples:samples)
                    Text(RoyaleCoach.lanes(mask))
                    ForEach(samples.indices,id:\.self) { i in
                        if matches.indices.contains(i) && matches[i] != 0 { Text("Possible " + samples[i].name) }
                    }
                }
            }
            ForEach(samples) { item in Text(item.name) }.onDelete { indices in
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
    var plan = PushPlan()
    var recent = [String]()
    var threat: Int32 = 0
    var anticipated: Int32 = 0
    private var contact = Date.distantPast
    private static func classify(_ name:String) -> Int32 {
        let n = name.lowercased()
        if n == "witch" { return PushPlan.witch }
        let key = n.filter { $0.isLetter }
        if ["xbow","expo","crossbow"].contains(key) { return PushPlan.xbow }
        if key == "goblins" || key == "goblinbarrel" { return PushPlan.goblins }
        if key == "tesla" { return PushPlan.tesla }
        if key == "rangedattacker" || key == "archerqueen" { return PushPlan.ranged }
        if ["skeleton","skeletons","normalskeletons"].contains(key) { return PushPlan.skeletons }
        if key.contains("evo") && key.contains("skeleton") && !key.contains("barrel") && !key.contains("dragon") && !key.contains("army") { return PushPlan.evoSkeletons }
        if ["hog","hog rider","hogrider"].contains(n) { return 5 }
        if ["skeleton barrel","balloon","dragon","minion","hound","bats","phoenix","flying","mega minion","lavahound","skeleton dragons"].contains(where:{n.contains($0)}) { return 1 }
        if ["ranged support","ranged group","princess","little prince","dart goblin","goblinstein","spirit empress","witch"].contains(n) { return 4 }
        if ["giant","golem","inferno","sparky","pekka","p.e.k.k.a","ram","royal giant","electro giant","mega knight","prince","cannon cart","royal recruits"].contains(where:{n.contains($0)}) { return 2 }
        if ["army","gang","goblin","skeleton","guards","spirit","barbarians","royal hogs","rascals","pigs","witch"].contains(where:{n.contains($0)}) { return 3 }
        if ["hog","knight","prince","bandit","valkyrie","musketeer","wizard","archer","executioner","hunter","bowler","monk","miner","fisherman","lumberjack","princess","firecracker","dart goblin","bomber","giant skeleton","berserker","queen","empress","little prince"].contains(where:{n.contains($0)}) { return 4 }
        return 0
    }
    var history = [String]()
    var summary = "Waiting for a readable elixir meter."
    var cue = ArenaCue.waiting
    var previousCue = ArenaCue.waiting
    var previous:[UInt8] = []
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
        if side != 0 && lastFrame >= plan.barrelCooldown &&
            (plan.towerRoll == 0 || (plan.barrelSide == Int(side) && plan.impact > lastFrame)) {
            plan.barrelSide = Int(side)
            let base = motion.count - 15
            plan.landingX = Int(motion[base+8])
            plan.landingY = Int(motion[base+9])
            plan.impact = lastFrame.addingTimeInterval(Double(motion[base+5])/1000)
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
        threat = Self.classify(name)
        recent.removeAll { $0.lowercased() == key }
        recent.append(name)
        var note = name
        if recent.count > 4 { note += ". " + recent.removeFirst() + " may be back" }
        history = Array((history + [name]).suffix(32))
        anticipated = 0
        if history.count >= 5 {
            let possible = history[history.count-5]
            if !recent.contains(where:{ $0.lowercased() == possible.lowercased() }) {
                anticipated = Self.classify(possible)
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
        if f.metadata.receivedAt.timeIntervalSince(lastFrame) > 2.0 {
            previousCue = .waiting
            previous = []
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
        guard let screen = cachedScreen, let reading = cachedRead, reading.elixir >= 0 else {
            previousCue = .waiting
            previous = []
            pendingAmount = nil
            summary = "Meter unclear. Check your markers."
            return nil
        }
        let (mask,_,sides,details,matches) = RivalSample.inspect(screen,samples:samples)
        guard matches.count == samples.count && details.count == 4 else {
            previousCue = .waiting
            previous = []
            return nil
        }
        visibleLanes = (mask & 3) | ((mask >> 10) & 3)
        var kinds: [Int32] = [0,0]
        for side in 0..<2 {
            plan.badgeCounts[side] = (Int(sides[side]) >> 10) & 63
            for i in samples.indices where matches[i] & (1 << side) != 0 {
                let kind = Self.classify(samples[i].name)
                if kind == PushPlan.xbow { kinds[side] = kind; break }
                if kind == PushPlan.tesla && kinds[side] != 0 { continue }
                if kinds[side] == PushPlan.tesla && kind != 0 { kinds[side] = kind }
                if kind == 1 || (kinds[side] != 1 && (kind == 5 ||
                    (kind == PushPlan.witch && kinds[side] != 5) ||
                    kinds[side] == 0 || kinds[side] == PushPlan.skeletons)) { kinds[side] = kind }
            }
        }
        plan.solo = layout == 0 || layout == 1
        plan.nextCard = RivalSample.preview(screen,deck:deck,hand:reading.hand)
        if plan.solo && reading.hand.contains(where: { $0?.name.lowercased() == "barbarian barrel" }) {
            watchThrow(screen)
        } else {
            motionStamp = .distantPast
            plan.barrelSide = 0
        }
        visibleLanes |= plan.towerRoll
        plan.evolved = reading.evolved
        plan.meter(reading.elixir,at:lastFrame)
        plan.track(details,at:lastFrame)
        // Late recovery if the throw was obscured: require actual Goblins
        // at tower depth, never an anonymous cluster of red labels.
        if plan.solo && plan.towerRoll == 0 && lastFrame >= plan.barrelCooldown {
            for i in 0..<2 where kinds[i] == PushPlan.goblins && plan.badgeCounts[i] >= 2 &&
                details.count == 4 && (565...665).contains(details[i]) {
                plan.impact = lastFrame
                plan.landingX = 0
                plan.landingY = min(144,Int(details[i])*208/1000+4)
                plan.barrelSide = i+1
                visibleLanes |= i+1
                break
            }
        }
        plan.observe(mask,kinds:kinds,at:lastFrame)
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
        let amount = reading.elixir
        let lanes = plan.danger
        if -contact.timeIntervalSinceNow > 6 { threat = 0 }
        let side = plan.defenseSide(lanes)
        if side > 0 { threat = plan.types[side-1] }
        let target = deck.cue(reading,lanes:lanes,threat:threat,anticipated:(-contact.timeIntervalSinceNow < 12 ? anticipated : 0),plan:plan)
        if layout == 0 || layout == 2 || selectedSlot != nil {
            if target == previousCue || (plan.towerRoll != 0 && target.name.lowercased() == "barbarian barrel") { cue = target }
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
        summary = "\(amount) elixir. " + tip + after + plan.towers.note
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
