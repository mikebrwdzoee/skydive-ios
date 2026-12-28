import CoreVideo
import Foundation

struct PracticeCard: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var cost: Int
    var role: Int
    var feature: [UInt8]
    var alternate: [UInt8]?
    var dimmed: [UInt8]?
    var ground: [UInt8]?
    var dimmedForms: [[UInt8]]?
}

struct PracticeDeck: Codable, Equatable, Sendable {
    static func permits(_ type: String?) -> Bool {
        switch type {
        case "computer.inspect", "computer.wait", "computer.sleep", "computer.ink",
             "computer.annotations.clear", "computer.confirm", "computer.hangup": return true
        default: return false
        }
    }

    // Base costs for the teaching menu. Variable forms remain editable.
    static let cardGroups: [[String]] = [
        "Electro Spirit|Fire Spirit|Heal Spirit|Ice Spirit|Skeletons",
        "Barbarian Barrel|Bats|Berserker|Bomber|Giant Snowball|Goblin Curse|Goblins|Ice Golem|Rage|Spear Goblins|Suspicious Bush|The Log|Wall Breakers|Zap",
        "Archers|Arrows|Bandit|Cannon|Clone|Dart Goblin|Earthquake|Elixir Golem|Firecracker|Fisherman|Goblin Barrel|Goblin Gang|Guards|Ice Wizard|Knight|Little Prince|Mega Minion|Miner|Minions|Princess|Royal Delivery|Royal Ghost|Skeleton Army|Skeleton Barrel|Tombstone|Tornado|Vines",
        "Baby Dragon|Battle Healer|Battle Ram|Bomb Tower|Dark Prince|Electro Wizard|Fireball|Flying Machine|Freeze|Furnace|Goblin Cage|Goblin Demolisher|Goblin Drill|Goblin Hut|Golden Knight|Hog Rider|Hunter|Inferno Dragon|Lumberjack|Magic Archer|Mighty Miner|Mini P.E.K.K.A|Minion Giant|Mortar|Mother Witch|Musketeer|Night Witch|Phoenix|Poison|Rune Giant|Skeleton Dragons|Skeleton King|Tesla|Valkyrie|Zappies",
        "Archer Queen|Balloon|Barbarians|Bowler|Cannon Cart|Electro Dragon|Executioner|Giant|Goblin Machine|Goblinstein|Graveyard|Inferno Tower|Minion Horde|Monk|Prince|Ram Rider|Rascals|Ronin|Royal Hogs|Void|Witch|Wizard",
        "Barbarian Hut|Boss Bandit|Elite Barbarians|Elixir Collector|Giant Skeleton|Goblin Giant|Lightning|Rocket|Royal Giant|Sparky|Spirit Empress|X-Bow",
        "Barbarian King|Electro Giant|Lava Hound|Mega Knight|P.E.K.K.A|Royal Recruits",
        "Golem",
        "Three Musketeers",
    ].map { $0.components(separatedBy:"|") }
    static let key = "practice.deck.v1"
    static let roles = ["Flexible", "Defense", "Pressure", "Cycle"]
    var fast = true
    var reserve = 3
    var intent = 1
    var points = [0.30, 0.48, 0.66, 0.84].map { CGPoint(x:$0, y:0.85) }
        + [CGPoint(x:0.22,y:0.94), CGPoint(x:0.95,y:0.94)]
    var cards = [PracticeCard]()

    private var validDeck: Bool {
        points.count == 6 && cards.count <= 8 &&
        points.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) } &&
        cards.allSatisfy { $0.feature.count == 144 && (1...10).contains($0.cost) &&
            Self.roles.indices.contains($0.role) && !$0.name.isEmpty && $0.name.count <= 24 } &&
        (0...10).contains(reserve) && (1...3).contains(intent)
    }

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey:key),
              let deck = try? JSONDecoder().decode(Self.self,from:data),
              deck.validDeck else { return Self.preset() }
        if deck.cards.isEmpty && deck.points == Self().points { return Self.preset() }
        return deck.updatingPortraits(from: Self.preset().cards)
    }

    var completeLineup: Bool {
        validDeck && cards.count == 8 && Set(cards.map { $0.name.lowercased() }).count == 8 &&
        Set(cards.map { $0.id }).count == 8 && Set(cards.map { $0.feature }).count == 8
    }

    private static let lineupKey = "practice.lineups.v1"
    static func savedLineups() -> [String:PracticeDeck] {
        guard let data = UserDefaults.standard.data(forKey:lineupKey),
              let decks = try? JSONDecoder().decode([String:PracticeDeck].self,from:data) else { return [:] }
        return decks.filter { !$0.key.isEmpty && $0.value.completeLineup }
    }

    static func storeLineups(_ decks:[String:PracticeDeck]) -> Bool {
        guard decks.count <= 12, decks.allSatisfy({ !$0.key.isEmpty && $0.key.count <= 32 && $0.value.completeLineup }),
              let data = try? JSONEncoder().encode(decks) else { return false }
        UserDefaults.standard.set(data,forKey:lineupKey)
        return true
    }

    static func dimPortrait(_ feature:[UInt8]) -> Bool {
        guard feature.count == 144 else { return true }
        return stride(from:0,to:144,by:3).reduce(0) {
            $0 + abs(Int(feature[$1])-Int(feature[$1+2]))
        } <= 480
    }

    // Teach the same card in color, evolved or dimmed without changing its
    // identity. A gray example cannot establish an actionable primary portrait.
    mutating func teach(_ card:PracticeCard) -> Bool {
        guard card.feature.count == 144, !card.name.isEmpty, card.name.count <= 24,
              Self.roles.indices.contains(card.role), (1...10).contains(card.cost),
              !cards.contains(where:{ $0.name.lowercased() != card.name.lowercased() &&
                  ($0.feature == card.feature || $0.alternate == card.feature || $0.dimmed == card.feature) })
        else { return false }
        let gray = Self.dimPortrait(card.feature)
        guard let i = cards.firstIndex(where:{ $0.name.lowercased() == card.name.lowercased() }) else {
            guard cards.count < 8, !gray else { return false }
            cards.append(card)
            return true
        }
        var unit = cards[i]
        if gray {
            var forms = unit.dimmedForms ?? []
            if let old = unit.dimmed, old != card.feature { forms.insert(old,at:0) }
            forms.removeAll { $0 == card.feature }
            unit.dimmedForms = Array(forms.prefix(4))
            unit.dimmed = card.feature
        } else {
            if unit.feature != card.feature {
                if Self.dimPortrait(unit.feature) { unit.dimmed = unit.feature }
                else { unit.alternate = unit.feature }
                unit.feature = card.feature
            }
            unit.role = card.role
            unit.cost = card.cost
        }
        cards[i] = unit
        return true
    }

    func updatingPortraits(from defaults: [PracticeCard]) -> Self {
        var merged = self
        // Only upgrade the original bundled lineup. Leave custom decks intact.
        let replacements = ["4692d5ee-6d21-5bba-b743-c38205b32e5d":"Monk",
                            "1998e4d4-2655-4d9d-b04b-652038af1c68":"Rocket"]
        let oldIDs = Set(cards.map { $0.id.uuidString.lowercased() })
        let shared = Set(defaults.filter { !replacements.values.contains($0.name) }.map { $0.id.uuidString.lowercased() })
        if shared.count == 6 && oldIDs == shared.union(replacements.keys) {
            merged.cards = cards.map { card in
                guard let name = replacements[card.id.uuidString.lowercased()] else { return card }
                return defaults.first { $0.name == name } ?? card
            }
        }
        for (i,card) in merged.cards.enumerated() {
            if let sample = defaults.first(where: { $0.name.lowercased() == merged.cards[i].name.lowercased() }) {
                if card.alternate == nil { merged.cards[i].alternate = sample.alternate }
                if card.dimmed == nil { merged.cards[i].dimmed = sample.dimmed }
                if card.ground == nil { merged.cards[i].ground = sample.ground }
                if let bundled = sample.dimmedForms {
                    // Presets with four variants need replacement to get corrections.
                    // Keep learned portraits and custom IDs on the append-only path.
                    if card.id == sample.id && card.feature == sample.feature && card.dimmed == sample.dimmed {
                        merged.cards[i].dimmedForms = bundled
                        continue
                    }
                    var forms = card.dimmedForms ?? []
                    for ref in bundled where forms.count < 4 && !forms.contains(ref) { forms.append(ref) }
                    merged.cards[i].dimmedForms = forms
                }
            }
        }
        return merged
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data,forKey:Self.key) }
    }

    // The screenshot picker and live stream use the same BGRA conversion.
    // Sample only the four hand positions and one strip across the meter.
    func read(_ frame: PreparedScreen) -> PracticeReading? {
        let pixel = frame.buffer
        guard CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixel,.readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixel,.readOnly) }
        guard let data = CVPixelBufferGetBaseAddress(pixel)?.assumingMemoryBound(to:UInt8.self) else { return nil }
        let w = Int32(CVPixelBufferGetWidth(pixel)), h = Int32(CVPixelBufferGetHeight(pixel))
        let stride = Int32(CVPixelBufferGetBytesPerRow(pixel))
        let bank = cards.flatMap(\.feature)
        var dim = [UInt8]()
        var alternate = [UInt8]()
        for card in cards {
            var portraits = (card.dimmedForms ?? []).filter { $0.count == 144 }
            // Older presets stored some gray portraits as alternates.
            // Include them in the same competition as the other gray cards.
            var color = card.feature
            if let ref = card.alternate, ref.count == 144 {
                let chroma = Swift.stride(from:0,to:144,by:3).reduce(0) {
                    $0 + abs(Int(ref[$1])-Int(ref[$1+2]))
                }
                if chroma <= 480 { portraits.append(ref) }
                else { color = ref }
            }
            alternate.append(contentsOf:color)
            if let primary = card.dimmed, primary.count == 144 { portraits.insert(primary,at:0) }
            dim.append(contentsOf:portraits.prefix(5).flatMap { $0 })
            dim.append(contentsOf:repeatElement(UInt8(0),count:144*max(0,5-portraits.count)))
        }
        var features = [[UInt8]](), hand = [PracticeCard?]()
        for point in points.prefix(4) {
            var bytes = [UInt8](repeating:0,count:144)
            let ok = royale_sample(data,w,h,stride,Double(point.x),Double(point.y),0.10,&bytes)
            features.append(ok ? bytes : [])
            // A shifted crop can look flat between details. Try its neighbors
            // for recognition while keeping a weak center ineligible for teaching.
            if !ok { bytes = [UInt8](repeating:0,count:144) }
            var match = Int(royale_recognize(data,w,h,stride,Double(point.x),Double(point.y),
                                                   bytes,bank,Int32(cards.count)))
            if match < 0 && alternate != bank {
                match = Int(royale_recognize(data,w,h,stride,Double(point.x),Double(point.y),
                                              bytes,alternate,Int32(cards.count)))
            }
            if match < 0 && ok && !dim.isEmpty {
                match = Int(royale_dimmed(data,w,h,stride,Double(point.x),Double(point.y),dim,Int32(cards.count)))
            }
            // The Empress changes cost and targets with her portrait.
            // Keep the same deck ID so a form change is not a confirmed play.
            if match < 0 && ok, var unit = cards.first(where: { $0.ground?.count == 144 }),
               let ground = unit.ground, royale_match(bytes,ground,1) == 0 {
                unit.name = "Spirit Empress"
                unit.cost = 3
                unit.feature = ground
                unit.alternate = nil
                hand.append(unit)
            } else {
                hand.append(cards.indices.contains(match) ? cards[match] : nil)
            }
        }
        // Avoid reporting the same reference twice when portraits are ambiguous.
        let ids = hand.compactMap { $0?.id }
        for i in hand.indices {
            if let id = hand[i]?.id, ids.filter({ $0 == id }).count > 1 { hand[i] = nil }
        }
        let a = points[4], b = points[5]
        let amount = abs(a.y-b.y) < 0.025
            ? royale_meter(data,w,h,stride,Double(a.x),Double(b.x),Double((a.y+b.y)/2)) : -1
        let pick = Int(royale_choice(hand.map { Int32($0?.cost ?? 0) },
                                     hand.map { Int32($0?.role ?? 0) },
                                     amount,Int32(reserve),Int32(intent)))
        var tip: String?
        if amount >= 0 && hand.contains(where:{ $0 != nil }) {
            if hand.indices.contains(pick), let card = hand[pick] {
                tip = "♦\(amount) · \(card.name) · \(Self.roles[intent]) · \(Int(amount)-card.cost) left"
            } else {
                let candidates = hand.compactMap { $0 }.filter { card in
                    intent == 3 ? card.cost <= 3 : (card.role == intent || card.role == 0)
                }
                if let next = candidates.min(by:{ $0.cost < $1.cost }) {
                    let target = next.cost + reserve
                    if target <= 10 {
                        tip = "♦\(amount) · Wait for \(target) · \(next.name) leaves \(reserve)"
                    } else {
                        tip = "♦\(amount) · \(next.name) needs a reserve of \(10-next.cost) or less"
                    }
                } else {
                    tip = "♦\(amount) · Hold · No \(Self.roles[intent].lowercased()) option recognized"
                }
            }
        }
        var result = PracticeReading(features:features,hand:hand,elixir:Int(amount),tip:tip)
        result.monkReady = royale_monk_ready(data,w,h,stride)
        for i in hand.indices where hand[i] != nil {
            let trim = royale_trim(data,w,h,stride,Int32(i))
            if trim == 2 { result.evolved |= 1 << i }
            if trim == 1 { result.gold |= 1 << i }
        }
        return result
    }
}

struct PracticeReading {
    let features: [[UInt8]]
    let hand: [PracticeCard?]
    let elixir: Int
    let tip: String?
    var evolved = 0
    var gold = 0
    var monkReady = false
    // A gray portrait can inform strategy. Never select it on meter
    // evidence alone during a transition or a mistaken identification.
    func playable(_ slot:Int) -> Bool {
        guard hand.indices.contains(slot), let card = hand[slot], card.cost <= elixir,
              features.indices.contains(slot), features[slot].count == 144 else { return false }
        return !PracticeDeck.dimPortrait(features[slot])
    }
    var labels:String {
        hand.indices.map { i -> String in
            guard let card = hand[i] else { return "?" }
            let mark = (evolved & (1 << i)) != 0 ? "♦ " : ((gold & (1 << i)) != 0 ? "★ " : "")
            let need = card.cost - elixir
            return mark + card.name + (elixir >= 0 && need > 0 ? " (+\(need))" : "")
        }.joined(separator:" · ")
    }
}

// Require two fresh, consistent observations. Never queue up old frames.
struct PracticeCoach {
    private var sampled = Date.distantPast
    private var published = Date.distantPast
    private var previous: String?
    private var boundary: UUID?

    mutating func observe(_ frame: PreparedScreen, at time: Date, boundary current: UUID,
                          deck: PracticeDeck) -> String? {
        guard time.timeIntervalSince(sampled) >= (deck.fast ? 0.2 : 0.4),
              -time.timeIntervalSinceNow < 0.45 else { return nil }
        if current != boundary || time.timeIntervalSince(sampled) > 1.2 { previous = nil }
        boundary = current
        sampled = time
        let reading = deck.read(frame)
        let hint = (reading?.hand.compactMap { $0 }.count ?? 0) >= 2 ? reading?.tip : nil
        defer { previous = hint }
        guard let hint, hint == previous, time.timeIntervalSince(published) >= 2 else { return nil }
        published = time
        return hint
    }
}

// Accumulate only distances for the current marker, never a log of touch positions.
struct PracticeAim {
    private(set) var count = 0
    private(set) var best = Double.infinity
    private var sum = 0.0
    var mean: Double { count == 0 ? 0 : sum/Double(count) }

    mutating func record(_ tap: CGPoint, target: CGPoint, pixels: CGSize) {
        let distance = hypot(Double((tap.x-target.x)*pixels.width),Double((tap.y-target.y)*pixels.height))
        guard distance.isFinite && pixels.width > 0 && pixels.height > 0 else { return }
        count += 1
        sum += distance
        best = min(best,distance)
    }
}

extension PracticeDeck {
    static let calibratedPoints: [CGPoint] = [220.0,354,487,620].map { CGPoint(x:$0/709,y:1357.0/1536) }
        + [CGPoint(x:190.0/709,y:1471.0/1536),CGPoint(x:685.0/709,y:1471.0/1536)]
    static func preset() -> PracticeDeck {
        var result = PracticeDeck()
        result.points = calibratedPoints
        if let url = Bundle.main.url(forResource:"ArenaSamples",withExtension:"json"),
           let bytes = try? Data(contentsOf:url),
           let cards = try? JSONDecoder().decode([PracticeCard].self,from:bytes),
           cards.count <= 8, cards.allSatisfy({ $0.feature.count == 144 && (1...10).contains($0.cost) && (0...3).contains($0.role) }) {
            result.cards = cards
            result.reserve = 2
            result.intent = 2
        }
        return result
    }
}

extension PracticeDeck {
    // A selected portrait moves upward, including the Barbarian Barrel
    // when the game also draws a red deployment boundary.
    func selectedHand(_ screen:PreparedScreen, normal:PracticeReading) -> (Int,PracticeReading)? {
        var lifted = self
        for i in 0..<4 { lifted.points[i].y -= 20.0/1536.0 }
        guard let high = lifted.read(screen) else { return nil }
        let candidates = high.hand.indices.filter { i in
            guard let card = high.hand[i] else { return false }
            return raised(normal,high,slot:i,card:card)
        }
        guard candidates.count == 1, let slot = candidates.first, let card = high.hand[slot],
              !normal.hand.indices.contains(where:{ $0 != slot && normal.hand[$0]?.id == card.id }) else { return nil }
        var hand = normal.hand
        hand[slot] = card
        return (slot,PracticeReading(features:normal.features,hand:hand,elixir:normal.elixir,tip:nil,evolved:normal.evolved,gold:normal.gold,monkReady:normal.monkReady))
    }
    private func raised(_ normal:PracticeReading,_ high:PracticeReading,slot:Int,card:PracticeCard) -> Bool {
        let h = high.features[slot], n = normal.features[slot]
        guard h.count == 144 && n.count == 144 else { return false }
        func error(_ bytes:[UInt8]) -> Int {
            func distance(_ ref:[UInt8]) -> Int {
                zip(bytes,ref).reduce(0) { total, pair in total + abs(Int(pair.0)-Int(pair.1)) }
            }
            let main = distance(card.feature)
            guard let alternate = card.alternate, alternate.count == 144 else { return main }
            return min(main,distance(alternate))
        }
        return error(h) + 144*4 < error(n)
    }
}

extension PracticeDeck {
    // Preserve the user's battle samples. Deck portraits are used only to
    // identify cards, never as replacements for dimmed hand portraits.
    func inspectMenu(_ screen:PreparedScreen) -> (Int32,[PracticeCard]) {
        let pixel = screen.buffer
        guard CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixel,.readOnly) == kCVReturnSuccess else { return (0,[]) }
        defer { CVPixelBufferUnlockBaseAddress(pixel,.readOnly) }
        guard let data = CVPixelBufferGetBaseAddress(pixel)?.assumingMemoryBound(to:UInt8.self) else { return (0,[]) }
        let w = Int32(CVPixelBufferGetWidth(pixel)), h = Int32(CVPixelBufferGetHeight(pixel))
        let stride = Int32(CVPixelBufferGetBytesPerRow(pixel))
        let code = royale_menu(data,w,h,stride)
        guard code == 2 else { return (code,[]) }
        var known = cards
        for card in Self.preset().cards where !known.contains(where: {
            $0.id == card.id || $0.name.lowercased() == card.name.lowercased()
        }) { known.append(card) }
        guard (8...16).contains(known.count), known.allSatisfy({ $0.feature.count == 144 }) else { return (code,[]) }
        var bank = [UInt8]()
        for card in known {
            bank += card.feature
            if let alt = card.alternate, alt.count == 144 { bank += alt }
            else { bank += card.feature }
        }
        var slots = [Int32](repeating:-1,count:8)
        guard royale_deck(data,w,h,stride,bank,Int32(known.count),&slots) == 8 else { return (code,[]) }
        let result = slots.map { known[Int($0)] }
        guard Set(result.map { $0.name.lowercased() }).count == 8 else { return (code,[]) }
        return (code,result)
    }
}
