import Foundation

// Local, bounded outcome estimates. A match contributes at most once per context.
struct PushPlan {
    static let key = "royale.results.1"
    var weights = UserDefaults.standard.dictionary(forKey:key) as? [String:Int] ?? [:]
    var towers = TowerState()
    var decisions = Set<String>()
    var pushUntil = Date.distantPast
    var supportCount = 0
    var pumpLane = 0
    var pumpUntil = Date.distantPast
    // Require downward displacement on the same path. Stationary tower
    // trim and the deployment overlay can resemble an isolated red canopy.
    private var canopy = (x:0,y:0,time:Date.distantPast)
    private var balloonUntil = Date.distantPast
    private(set) var balloonLane = 0
    private(set) var balloonAim = (x:0.0,y:0.0)
    mutating func trackBalloon(_ raw:Int, visible:Int, at time:Date) {
        let x = raw >> 12, y = raw & 4095
        let side = x < 256 ? 1 : 2
        let dt = time.timeIntervalSince(canopy.time)
        if time >= balloonUntil || visible & balloonLane == 0 { balloonLane = 0 }
        guard solo, raw != 0, visible & side != 0 else {
            if !solo { balloonLane = 0 }
            return
        }
        let travel = y-canopy.y
        if dt <= 0 || dt > 1.6 || abs(x-canopy.x)>24 || travel < -8 || travel > 54 {
            canopy = (x,y,time)
            balloonLane = 0
            return
        }
        guard travel >= 12 && dt >= 0.12 && Double(travel)/dt < 95 else { return }
        canopy = (x,y,time)
        balloonLane = side
        balloonUntil = time.addingTimeInterval(0.55)
        // Aim ahead of the envelope at the projected ground shadow.
        balloonAim = (Double(x)/512, min(0.61,Double(y+115)/1108))
    }
    var danger = 0
    var far = 0
    private var highSince: Date?
    private var highLast = Date.distantPast
    private var fullSince: Date?
    var stalledAtTen: Bool {
        guard let start = fullSince else { return false }
        return highLast.timeIntervalSince(start) >= 2
    }
    var nearCap: Bool {
        guard let start = highSince else { return false }
        return highLast.timeIntervalSince(start) >= 1.2
    }
    mutating func meter(_ value:Int, at time:Date) {
        if value != 10 { fullSince = nil }
        else if fullSince == nil || time.timeIntervalSince(highLast) > 1 { fullSince = time }
        if value < 9 { highSince = nil }
        else if highSince == nil || time.timeIntervalSince(highLast) > 2.0 { highSince = time }
        highLast = time
    }
    var health = [-1,-1]
    var rushing = 0
    private var heights = [0,0]

    // 23-17-35 and 23-19-39. Score current crossings independently of a
    // queued push. The deepest badge is in thousandths of screen height.
    func crossingToCover() -> Int {
        guard solo, towerRoll == 0, trackedHog == 0, preparingPull == 0 else { return 0 }
        var best = 0, bestScore = 0
        for i in 0..<2 {
            let bit = 1 << i
            guard close & bit != 0, covered[i] <= Date(),
                  ![Self.spell,Self.building,Self.collector,Self.tesla,Self.xbow,5].contains(types[i]) else { continue }
            let count = badgeCounts[i]
            let depth = heights[i]
            guard count >= 3, depth >= 480 || (count >= 5 && depth >= 450) else { continue }
            if count <= 3 && [Self.skeletons,Self.iceGolem,Self.spirit].contains(types[i]) { continue }
            let score = min(count,8) + (depth >= 580 ? 4 : 0) + (towers.lostFriendly(bit) ? 2 : 0)
            if score > bestScore { bestScore = score; best = bit }
        }
        return best
    }
    func crossingDepth(_ side:Int) -> Int { heights[side-1] }
    private var pairY = [0,0]
    private var pairAt = [Date.distantPast,Date.distantPast]
    private var pairUntil = [Date.distantPast,Date.distantPast]
    private(set) var crossingPair = 0
    private var observation = Date.distantPast
    private(set) var advancing = 0
    private var lastHealthy = [Date.distantPast,Date.distantPast]
    private var lastHealthyY = [0,0]
    private var advancingUntil = [Date.distantPast,Date.distantPast]
    private var speedY = [0,0]
    private var speedAt = [Date.distantPast,Date.distantPast]
    private var rushUntil = [Date.distantPast,Date.distantPast]
    mutating func track(_ details:[Int32],at time:Date) {
        guard details.count == 4 else { return }
        hasTracking = true
        let dt = time.timeIntervalSince(observation)
        rushing = 0
        advancing = 0
        crossingPair = 0
        for i in 0..<2 {
            let y = Int(details[i])
            let spanPair = time.timeIntervalSince(pairAt[i])
            let distance = y-pairY[i]
            if badgeCounts[i] < 2 || y < 330 || dt > 0.6 || distance < -10 {
                pairAt[i] = time
                pairY[i] = y
                pairUntil[i] = .distantPast
            } else {
                if spanPair >= 0.55 && spanPair < 1.3 && (12...60).contains(distance) && pairY[i] >= 330 {
                    pairUntil[i] = time.addingTimeInterval(0.7)
                }
                if spanPair >= 0.85 { pairAt[i] = time; pairY[i] = y }
                if time < pairUntil[i] { crossingPair |= 1 << i }
            }
            // Slow troops missed the sprint threshold. Track two health bars
            // advancing together in one lane independently of charge speed.
            if y >= 350 && details[i+2] > 24 {
                let elapsed = time.timeIntervalSince(lastHealthy[i])
                let travel = y-lastHealthyY[i]
                if elapsed > 0 && elapsed <= 0.8 && (5...42).contains(travel) {
                    advancingUntil[i] = time.addingTimeInterval(0.6)
                }
                if elapsed > 0.8 || abs(travel) >= 5 {
                    lastHealthy[i] = time
                    lastHealthyY[i] = y
                }
                if time < advancingUntil[i] { advancing |= 1 << i }
            }
            if dt <= 0 || dt > 0.8 || abs(y-anchorHeight[i]) > 3 {
                stationarySince[i] = time
                anchorHeight[i] = y
            }
            // Accumulate motion across frames. A fast feed rarely sees
            // ten thousandths of screen travel in a single frame.
            let span = time.timeIntervalSince(speedAt[i])
            let travel = y-speedY[i]
            if speedY[i] > 0 && y >= 260 && span > 0 && span <= 0.8 && travel >= 10 {
                let speed = Double(travel)/span
                if speed > 42 && speed < 160 { rushUntil[i] = time.addingTimeInterval(1.4) }
            }
            if span <= 0 || span >= 0.65 || speedY[i] == 0 || y == 0 || travel >= 10 || travel < -4 {
                speedY[i] = y
                speedAt[i] = time
            }
            if y == 0 || travel < -20 { rushUntil[i] = .distantPast }
            if y > 0 && time < rushUntil[i] { rushing |= 1 << i }
            heights[i] = y
            health[i] = Int(details[i+2])
        }
        observation = time
    }
    private(set) var monkDeployed = Date.distantPast
    private var monkLane = 0
    private var readyAt = Date.distantPast
    private var readySince = Date.distantPast
    private(set) var protect = false
    func shouldProtect(at stamp:Date) -> Bool { protect && readyAt == stamp }
    mutating func protection(ready:Bool, threats:Int, elixir:Int, at time:Date) {
        let age = time.timeIntervalSince(monkDeployed)
        let gap = time.timeIntervalSince(readyAt)
        // Require two fresh observations, but allow a slower capture cadence.
        let continuous = gap > 0 && gap <= 0.85
        if ready && !continuous { readySince = time }
        let held = time.timeIntervalSince(readySince)
        let i = monkLane == 2 ? 1 : 0
        let identified = threats & monkLane != 0
        // At spawn the defender may still be walking up from behind the
        // tower. Wait for contact unless a projectile source is confirmed.
        let group = held >= 1 && badgeCounts[i] >= 2 &&
            heights[i] >= (held >= 4.5 ? 355 : 475) &&
            ![Self.skeletons,Self.spirit,Self.iceGolem,Self.building,Self.spell,Self.collector].contains(types[i])
        let reserve = expectBait && !towers.kingAtRisk && !towers.lostFriendly(i+1) ? 4 : 1
        protect = solo && ready && continuous && (0...19).contains(age) &&
            (1...2).contains(monkLane) && (identified || group) && close & monkLane != 0 &&
            towerRoll == 0 && freshHog == 0 && trackedHog == 0 && elixir >= reserve
        readyAt = ready ? time : .distantPast
    }
    var freshHog = 0
    private(set) var trackedHog = 0
    private(set) var preparingPull = 0
    private(set) var passive = 0
    private var riderSeen = [Date.distantPast,Date.distantPast]
    private var riderY = [0,0]
    private var riderWide = [false,false]
    private var riderSpeed = [0.0,0.0]

    // Track the rider itself, even when an Ice Golem leads the lane.
    // A brief occlusion may retain a selection, never authorize a cast.
    private mutating func followRider(_ marks:[Int32], at time:Date) {
        freshHog = 0
        guard solo, marks.count == 4 else {
            riderSeen = [.distantPast,.distantPast]
            return
        }
        for i in 0..<2 {
            let bit = 1 << i
            let y = Int(marks[i]), x = Int(marks[i+2])
            let edge = i == 0 ? x : 1000-x
            let age = time.timeIntervalSince(riderSeen[i])
            let continuous = age > 0 && age <= 0.95
            if y == 0 {
                if continuous && close & bit != 0 && riderY[i] >= 330 {
                    trackedHog |= bit
                    preparingPull |= bit
                }
                continue
            }
            guard (295...565).contains(y), (70...330).contains(edge) else { continue }
            let dy = y-riderY[i]
            let same = continuous && dy >= -12 && Double(dy) <= 20 + 145*age
            if !same {
                riderSpeed[i] = 0
                riderWide[i] = false
            } else if dy > 0 {
                let v = min(70,Double(dy)/age)
                riderSpeed[i] = 0.6*riderSpeed[i] + 0.4*v
            }
            riderSeen[i] = time
            riderY[i] = y
            if edge < (i == 0 ? 170 : 190) && y < 485 { riderWide[i] = true }
            guard y >= 330 else { continue }
            trackedHog |= bit
            outside &= ~bit
            if riderWide[i] { outside |= bit }
            // Lead by part of the observed stride. Outside jumps need
            // more travel before entering the deeper pull radius.
            let lead = min(22,Int(0.4*riderSpeed[i]))
            let threshold = riderWide[i] && !towers.kingActive ? 501 : 480
            if same && y+lead >= threshold && edge >= 110 {
                freshHog |= bit
                towerApproach |= bit
            } else {
                preparingPull |= bit
            }
        }
    }
    // Two sightings in a single lane, with a short allowance for a
    // skeleton obscuring the Witch while the Rocket portrait is lifted.
    private var witchMark = [Date.distantPast,Date.distantPast]
    private var lockedWitch = 0
    mutating func witchWindow(_ mask:Int, moved:Int, at time:Date) -> Int {
        for i in 0..<2 {
            let bit = 1 << i
            let age = time.timeIntervalSince(witchMark[i])
            if age < 0 || age > 0.32 { lockedWitch &= ~bit }
            if mask & bit != 0 {
                if age > 0 && age <= 0.48 { lockedWitch |= bit }
                witchMark[i] = time
            } else if moved & bit != 0 {
                witchMark[i] = .distantPast
                lockedWitch &= ~bit
            }
        }
        return lockedWitch
    }
    var clearWitchShot:Bool {
        guard solo, witchAtTower, (1...2).contains(rocketLane), lane == 0,
              towerRoll == 0, close == 0, deep == 0, trackedHog == 0,
              rushing & (3-rocketLane) == 0 else { return false }
        let opposite = 3-rocketLane
        if danger & opposite != 0 {
            // A vanished, unidentified badge above the river can linger
            // in danger for 850 ms. Preserve every live or known threat.
            let i = opposite-1
            guard heights[i] == 0, types[i] == 0, badgeCounts[i] == 0,
                  seenUntil[i].timeIntervalSince(observation) <= 0.45 else { return false }
        }
        // Her spawned Skeletons can register before they reach the bridge.
        return heights[rocketLane-1] < 355 && !mixed[rocketLane-1]
    }
    var rocketLane = 0
    var witchAtTower = false
    var sparkyAtTower = false
    var towerTarget = ""
    var rearPump: (x:Int,y:Int)?
    // Value only durable, identifiable support in the tower overlap.
    // An evolution changes priority, never the actual elixir cost.
    static func rocketValue(_ name:String) -> Int {
        switch baseName(name) {
        case "sparky","elixir collector","pump","x-bow","xbow": return 6
        case "witch","wizard","archer queen","executioner","cannon cart","electro dragon","balloon","minion horde": return 5
        case "musketeer","magic archer","mother witch","night witch","hunter","flying machine","electro wizard","zappies": return 4
        default: return 0
        }
    }
    func distantOnly(_ lane:Int) -> Bool {
        (1...2).contains(lane) && heights[lane-1] < 295 && types[lane-1] == 0 &&
            badgeCounts[lane-1] == 0 && rushing & lane == 0
    }
    private var stationarySince = [Date.distantPast,Date.distantPast]
    private var anchorHeight = [0,0]
    var bridgeSiege = 0
    func siegeAim(_ lane:Int) -> (x:Double,y:Double)? {
        guard solo, (1...2).contains(lane), danger == lane, types[lane-1] == Self.xbow,
              deep == 0, towerRoll == 0, !mixed[lane-1], covered[lane-1] <= Date() else { return nil }
        // Only a single stable location in the threatened lane is valid.
        switch (lane,bridgeSiege) {
        case (1,1): return (153.0/709,593.0/1536)
        case (2,2): return (556.0/709,593.0/1536)
        case (1,4): return (112.0/709,593.0/1536)
        case (2,8): return (597.0/709,593.0/1536)
        case (1,16): return (299.0/709,621.0/1536)
        default: return nil
        }
    }
    var close = 0
    var deep = 0
    var groups = 0
    var badgeCounts = [0,0]
    static let witch:Int32 = 6
    static let skeletons:Int32 = 7
    static let xbow:Int32 = 8
    static let evoSkeletons:Int32 = 9
    static let tesla:Int32 = 10
    static let ranged:Int32 = 11
    static let goblins:Int32 = 13
    static let spirit:Int32 = 14
    static let spell:Int32 = 15
    static let building:Int32 = 16
    static let collector:Int32 = 17
    static let iceGolem:Int32 = 18
    static func baseName(_ name:String) -> String {
        let form = ["evo","evolved","evolution","hero","gold","golden-form"]
        return name.lowercased().split(separator:" ").filter { !form.contains(String($0)) }.joined(separator:" ")
    }
    func permitsTowerPressure(_ name:String, x:Double, y:Double) -> Bool {
        guard solo, towerRoll == 0, danger == 0, lane == 0,
              ["miner","goblin barrel","goblin drill"].contains(Self.baseName(name)),
              abs(y - 383.0/1536) < 0.001 else { return false }
        let side = x < 0.5 ? 1 : 2
        let center: Double = side == 1 ? 150 : 559
        return abs(x - center/709) < 0.001 && towers.visibleEnemy(side)
    }
    static func classify(_ name:String) -> Int32 {
        let n = baseName(name)
        if ["skeletons","skeleton"].contains(n) && name.lowercased().contains("evo") { return evoSkeletons }
        switch n {
        case "rocket","fireball","lightning","poison","earthquake","the log","log","arrows","zap",
             "freeze","giant snowball","tornado","mirror","clone","vines","rage","void",
             "goblin curse","barbarian barrel","royal delivery": return spell
        case "cannon","inferno tower","bomb tower","goblin hut","tombstone","barbarian hut","goblin cage": return building
        case "elixir collector","pump": return collector
        case "ice golem": return iceGolem
        case "musketeer","ice wizard","electro wizard","firecracker": return ranged
        case "guardian": return 4
        case "graveyard","suspicious bush": return 3
        case "mortar": return xbow
        case "royal ghost","battle healer","ronin","barbarian king","goblin machine","boss bandit","night witch": return 4
        case "zappies","goblin demolisher","mother witch","furnace","magic archer","three musketeers": return ranged
        case "mega minion","minion giant","minion horde","minions","lava pups","skeleton dragons pair": return 1
        case "goblin giant","ram rider","rune giant","battle ram","giant skeleton","skeleton king": return 2
        default: break
        }
        if n == "goblin drill" || n == "miner" || n == "mighty miner" { return 4 }
        if n == "wall breakers" || n == "wall breaker" { return 4 }
        if ["skeleton army","guards"].contains(n) { return 3 }
        if ["ice spirit","fire spirit","electro spirit","heal spirit"].contains(n) { return spirit }
        if n == "bat" { return 1 }
        if n == "witch" { return PushPlan.witch }
        let key = n.filter { $0.isLetter }
        if ["xbow","expo","crossbow"].contains(key) { return PushPlan.xbow }
        if key == "goblins" || key == "goblinbarrel" { return PushPlan.goblins }
        if key == "tesla" { return PushPlan.tesla }
        if key == "rangedattacker" || key == "archerqueen" { return PushPlan.ranged }
        if ["skeleton","skeletons","normalskeletons"].contains(key) { return PushPlan.skeletons }
        if key == "evoskeletons" || key == "evoskeleton" { return PushPlan.evoSkeletons }
        if ["hog","hog rider","hogrider"].contains(n) { return 5 }
        if ["skeleton barrel","balloon","dragon","minion","hound","bats","phoenix","flying","mega minion","lavahound","skeleton dragons"].contains(where:{n.contains($0)}) { return 1 }
        if ["ranged support","ranged group","princess","little prince","dart goblin","goblinstein","spirit empress","witch"].contains(n) { return 4 }
        if ["giant","golem","inferno","sparky","pekka","p.e.k.k.a","ram","royal giant","electro giant","mega knight","prince","cannon cart","royal recruits"].contains(where:{n.contains($0)}) { return 2 }
        if ["army","gang","goblin","skeleton","guards","spirit","barbarians","royal hogs","rascals","pigs","witch"].contains(where:{n.contains($0)}) { return 3 }
        if ["hog","knight","prince","bandit","valkyrie","musketeer","wizard","archer","executioner","hunter","bowler","monk","miner","fisherman","lumberjack","princess","firecracker","dart goblin","bomber","giant skeleton","berserker","queen","empress","little prince"].contains(where:{n.contains($0)}) { return 4 }
        return 0
    }

    // Visual observations can include spawned units. Treat them as risks,
    // never as proof that all eight enemy deck slots have been revealed.
    private(set) var observed = Set<String>()
    private(set) var variants = Set<String>()
    mutating func remember(_ name:String) {
        let base = Self.baseName(name)
        guard !base.isEmpty, !base.hasPrefix("ranged "), !["skeleton","skeletons","goblins"].contains(base) ||
            Self.classify(name) == Self.evoSkeletons else { return }
        observed.insert(base)
        if name.lowercased() != base { variants.insert(name.lowercased()) }
    }
    var expectAir:Bool { !observed.isDisjoint(with:["balloon","skeleton barrel","lava hound","minion horde"]) }
    var expectSiege:Bool { observed.contains { Self.classify($0) == Self.xbow } }
    var expectBait:Bool { observed.contains("goblin barrel") || impact != .distantPast }
    var punishPump:Bool { !observed.isDisjoint(with:["rocket","poison","earthquake","lightning"]) }
    var mixed = [false,false]
    mutating func assess(_ contacts:[Int32],lane:Int) -> Int32 {
        let live = Set(contacts).subtracting([0,Self.skeletons,Self.tesla,Self.spell,Self.building,Self.collector])
        mixed[lane] = live.count > 1
        // Independent of the order in which templates were stored.
        let priority:[Int32] = [Self.xbow,1,5,Self.witch,Self.evoSkeletons,2,Self.ranged,4,Self.goblins,3,Self.iceGolem,Self.spirit,Self.skeletons,Self.tesla,Self.building,Self.collector,Self.spell]
        return priority.first(where: { contacts.contains($0) }) ?? 0
    }

    var calledKind:Int32 = 5
    private var siegeCovered = [false,false]
    private var siegeUntil = [Date.distantPast,Date.distantPast]
    private var hasTracking = false

    // Keep unknown small contacts out of the spending queue. A badge count
    // alone is not evidence of an Evolution, even beside a tower.
    func ignoreContact(_ i:Int) -> Bool {
        if [Self.spell,Self.building,Self.collector].contains(types[i]) { return true }
        if types[i] == Self.iceGolem { return true }
        if types[i] == Self.spirit && badgeCounts[i] <= 1 { return true }
        if types[i] == Self.skeletons || types[i] == Self.tesla { return true }
        return hasTracking && types[i] == 0 && badgeCounts[i] <= 3 &&
            health[i] < 0 && rushing & (1 << i) == 0
    }
    // Retain the summoner through brief occlusion by spawned units.
    private var witchUntil = [Date.distantPast,Date.distantPast]
    var electroUntil = [Date.distantPast,Date.distantPast]
    var clearSince: Date?
    var startTime: Date?
    var late: Bool { (startTime?.timeIntervalSinceNow ?? 0) < -120 }
    var quiet: Bool { (clearSince?.timeIntervalSinceNow ?? 0) < -1.5 }
    var towerApproach = 0
    var outside = 0
    var solo = false
    var barrelSide = 0
    var landingX = 0
    var landingY = 130
    var rollPosition:(Double,Double) {
        let center = barrelSide == 1 ? 20 : 76
        let x = abs(landingX-center) <= 3 || landingX == 0 ? center : landingX
        // Start roughly two tiles behind the estimated impact so the
        // 4.5-tile roll sweeps through the landing and the approach.
        let y = abs(landingY-130) <= 5 ? 130 : landingY
        return (min(0.9,max(0.1,Double(x)/96)),min(0.74,Double(y+12)/208))
    }
    var impact = Date.distantPast
    var barrelCooldown = Date.distantPast
    mutating func incomingBarrel(side:Int,x:Int,y:Int,eta:Int,at time:Date) {
        guard (1...2).contains(side), time >= barrelCooldown else { return }
        // A second sample of the same flight can move the estimated landing
        // by a few pixels. Average nearby estimates without merging two lanes.
        let remaining = impact.timeIntervalSince(time)
        let updating = barrelSide != 0 && (-0.45...0.8).contains(remaining)
        if updating {
            guard barrelSide == side && remaining > 0 else { return }
            landingX = abs(x-landingX) <= 4 ? (x+landingX)/2 : x
            landingY = abs(y-landingY) <= 6 ? (y+landingY)/2 : y
        } else {
            landingX = x
            landingY = y
        }
        remember("Goblin Barrel")
        barrelSide = side
        // Don't keep postponing the tap as the landing is obscured.
        let predicted = time.addingTimeInterval(Double(eta)/1000)
        impact = updating ? min(impact,predicted) : predicted
    }
    var centeredThrow:Bool {
        let center = barrelSide == 1 ? 20 : 76
        return landingX != 0 && abs(landingX-center) <= 4 && abs(landingY-130) <= 9
    }
    var towerRoll:Int {
        guard barrelCooldown <= Date(), (-0.45...0.8).contains(impact.timeIntervalSinceNow) else { return 0 }
        return barrelSide
    }
    var nextCard:String?
    var evolved = 0
    var calledLane = 0
    var callUntil = Date.distantPast
    var types: [Int32] = [0,0]
    private var seenUntil = [Date.distantPast,Date.distantPast]
    private var knownUntil = [Date.distantPast,Date.distantPast]
    private var farUntil = [Date.distantPast,Date.distantPast]
    var covered = [Date.distantPast,Date.distantPast]
    var frontLane = 0
    var frontSince = Date.distantPast
    var frontAge: Double { -frontSince.timeIntervalSinceNow }
    var hasFront: Bool { frontLane != 0 && frontAge < (supporting ? 24 : 7) }
    mutating func observe(_ raw:Int, kinds observedKinds:[Int32], at time:Date, rider:[Int32]? = nil) {
        var kinds = observedKinds
        if startTime == nil { startTime = time }
        let near = raw & 3
        let incoming = near | ((raw >> 10) & 3) | (rushing & (raw >> 14))
        freshHog = (kinds[0] == 5 ? 1 : 0) | (kinds[1] == 5 ? 2 : 0)
        close = near
        deep = (raw >> 12) & 3
        groups = (raw >> 16) & 3
        towerApproach = (raw >> 18) & 3
        outside = (raw >> 20) & 3
        trackedHog = 0
        preparingPull = 0
        passive = 0
        if let rider {
            followRider(rider,at:time)
            for i in 0..<2 where trackedHog & (1 << i) != 0 { kinds[i] = 5 }
        }
        far = 0
        danger = 0
        for i in 0..<2 {
            let bit = 1 << i
            if (raw >> 14) & bit != 0 { farUntil[i] = time.addingTimeInterval(1.1) }
            // A stationary Tesla above the river was refreshing danger forever.
            // Never suppress a crossing, a second badge or a recognized attacker.
            let stationary = solo && stalledAtTen && (295...325).contains(heights[i]) &&
                time.timeIntervalSince(stationarySince[i]) >= 1.5 && badgeCounts[i] <= 1 &&
                near & bit == 0 && rushing & bit == 0 && groups & bit == 0 &&
                (kinds[i] == Self.tesla || kinds[i] == 0) &&
                (types[i] == Self.tesla || types[i] == 0)
            if stationary { seenUntil[i] = .distantPast }
            else if incoming & bit != 0 { seenUntil[i] = time.addingTimeInterval(0.85) }
            if time < farUntil[i] { far |= bit }
            if time < seenUntil[i] { danger |= bit }
            // A stationary Cannon cannot replace a moving attacker in the
            // same lane when its portrait disappears for a few frames.
            if kinds[i] == Self.building && time < knownUntil[i] &&
                types[i] != Self.building && (near & bit != 0 || badgeCounts[i] > 1) {
                kinds[i] = 0
            }
            if kinds[i] == Self.witch { witchUntil[i] = time.addingTimeInterval(1.6) }
            // A confirmed replacement must survive the next missed frame.
            if kinds[i] != 0 && kinds[i] != Self.witch && kinds[i] != Self.skeletons {
                witchUntil[i] = .distantPast
            }
            if time < witchUntil[i] && (kinds[i] == Self.skeletons || kinds[i] == 0) {
                types[i] = Self.witch
                knownUntil[i] = witchUntil[i]
            } else if kinds[i] != 0 {
                types[i] = kinds[i]
                let swarm = kinds[i] == 3 || kinds[i] == Self.goblins || kinds[i] == Self.evoSkeletons
                let lifetime = kinds[i] == 5 ? 1.15 : (kinds[i] == Self.iceGolem ? 1.6 : 3.0)
                knownUntil[i] = time.addingTimeInterval(swarm ? 0.35 : (kinds[i] == Self.witch ? 1.6 : lifetime))
            } else if time >= knownUntil[i] { types[i] = 0 }
            if kinds[i] == Self.xbow && incoming & bit != 0 {
                // A previous answer to another threat does not cover a new X-Bow.
                if time >= siegeUntil[i] && !siegeCovered[i] { covered[i] = .distantPast }
                siegeUntil[i] = time.addingTimeInterval(1.6)
                knownUntil[i] = siegeUntil[i]
            }
            if time < siegeUntil[i] && (kinds[i] == 0 || kinds[i] == Self.tesla || kinds[i] == Self.skeletons) {
                danger |= bit
                types[i] = Self.xbow
                knownUntil[i] = siegeUntil[i]
            }
            if bit == calledLane && time < callUntil && types[i] != 1 {
                types[i] = calledKind
                if calledKind == Self.xbow { danger |= bit }
            }
            // A building or passive tank may share the motion history of
            // the approaching pair. Do not turn those tracks into a blind
            // interception when a third badge first appears.
            if types[i] == Self.building || types[i] == Self.iceGolem {
                pairAt[i] = time
                pairY[i] = heights[i]
                pairUntil[i] = .distantPast
                crossingPair &= ~bit
            }
            if types[i] == Self.iceGolem {
                // Watch the escort. A recognized attacker wins in assess(),
                // and a second fast or crowded contact restores defense.
                if badgeCounts[i] >= 3 || (badgeCounts[i] >= 2 && rushing & bit != 0) {
                    types[i] = 0
                    knownUntil[i] = .distantPast
                } else {
                    danger &= ~bit
                    seenUntil[i] = .distantPast
                    if incoming & bit != 0 || far & bit != 0 { passive |= bit }
                }
            }
        }
        if solo {
            danger |= towers.kingSwarm
            deep |= towers.kingSwarm
            close |= towers.kingSwarm
        }
        if danger != 0 || passive != 0 || far != 0 { clearSince = nil }
        else if clearSince == nil { clearSince = time }
    }
    private(set) var defender = ""
    var defenseUntil = Date.distantPast
    var laneUntil = Date.distantPast
    var directedLane = 0
    var lastLane = 0
    var lane:Int { laneUntil > Date() ? directedLane : 0 }
    var supporting:Bool { pushUntil > Date() }
    var counter:Bool { defenseUntil > Date() }
    // When both lanes are under pressure cover the second lane before stacking.
    func defenseSide(_ mask:Int) -> Int {
        if solo && towers.kingSwarm != 0 { return towers.kingSwarm }
        if lane != 0 { return lane }
        if mask == 3 {
            let now = Date()
            if ignoreContact(0) != ignoreContact(1) { return ignoreContact(0) ? 2 : 1 }
            if (covered[0] > now) != (covered[1] > now) { return covered[0] > now ? 2 : 1 }
            if trackedHog == 1 || trackedHog == 2 { return trackedHog }
            if types[0] == Self.xbow && types[1] != Self.xbow { return 1 }
            if types[1] == Self.xbow && types[0] != Self.xbow { return 2 }
            for i in 0..<2 where types[i] == Self.witch {
                let other = 1-i
                if types[other] == Self.skeletons && badgeCounts[other] <= 3 { return i+1 }
                if types[other] == 0 && badgeCounts[other] <= 3 && deep & (1 << other) == 0 { return i+1 }
            }
            if deep == 1 || deep == 2 { return deep }
            if close == 1 || close == 2 { return close }
            if rushing == 1 || rushing == 2 { return rushing }
            if health[0] >= 0 && health[1] >= 0 && abs(health[0]-health[1]) > 45 {
                return health[0] > health[1] ? 1 : 2
            }
            if types[0] == 1 && types[1] != 1 { return 1 }
            if types[1] == 1 && types[0] != 1 { return 2 }
        }
        return towers.priority(mask)
    }
    // Smoothed choice rates from the eight demonstrations. Apply only to
    // legal candidates after tactical vetoes. Order: Archers, Monk, Electro
    // Dragon, Lumberjack, Golem, Collector. See Tests/CrownPlays.json.
    func playPreference(_ name:String, defending:Bool, crowd:Bool) -> Int32 {
        guard solo, startTime != nil else { return 0 }
        let index:Int
        switch name {
        case "archers": index = 0
        case "monk": index = 1
        case "electro dragon": index = 2
        case "lumberjack": index = 3
        case "golem": index = 4
        case "elixir collector": index = 5
        default: return 0
        }
        let scores:[Int32]
        if defending { scores = crowd ? [8,7,3,7,1,-1] : [3,-1,6,1,6,1] }
        else if supporting { scores = [4,0,2,4,0,-1] }
        else { scores = [2,2,3,2,0,2] }
        return scores[index]
    }

    var games:Int { weights["matches"] ?? 0 }
    func context(_ name:String,_ defending:Bool,_ threat:Int32) -> String {
        let phase = defending ? "defense-\(threat)" : (supporting ? "support" : (counter ? "counter" : "open"))
        return phase + "-" + name.lowercased()
    }
    func bonus(_ name:String,_ defending:Bool,_ threat:Int32) -> Int32 {
        let k = context(name,defending,threat)
        let wins = weights[k+"+"] ?? 0, losses = weights[k+"-"] ?? 0
        return Int32(12*(wins-losses)/(wins+losses+4))
    }
    mutating func played(_ name:String, lane:Int, context:String) {
        highSince = nil
        fullSince = nil
        decisions.insert(context)
        let now = Date()
        let card = Self.baseName(name)
        // Once a deployment is confirmed against a deep opposite push,
        // the old rear tank no longer owns the next support decision.
        if solo && supporting && context.hasPrefix("defense-") && lane != frontLane &&
            deep & lane != 0 && ["monk","lumberjack","archers","electro dragon"].contains(card) {
            pushUntil = .distantPast
            frontLane = 0
            supportCount = 0
        }
        if card == "monk" {
            monkLane = lane
            monkDeployed = now
            readyAt = .distantPast
            protect = false
        }
        if card.contains("electro dragon") { electroUntil[lane-1] = now.addingTimeInterval(6) }
        if card.contains("collector") || card.contains("pump") {
            pumpLane = lane
            pumpUntil = now.addingTimeInterval(60)
        }
        // Exact names keep Giant Snowball out of troop tracking and
        // distinguish a two-elixir Ice Golem from a full rear push.
        let heavy = ["golem","giant","goblin giant","electro giant","royal giant","rune giant",
                     "lava hound","pekka","p.e.k.k.a","mega knight","giant skeleton","elixir golem"].contains(card)
        if heavy || (!supporting && ["ice golem","valkyrie","battle ram","ram rider","hog rider","prince","dark prince"].contains(card)) ||
            (!supporting && (card == "monk" || card.contains("lumber") || card.contains("knight") || card.contains("barbarian barrel"))) {
            frontSince = now
            frontLane = lane
        }
        if heavy && !context.hasPrefix("defense-") {
            pushUntil = now.addingTimeInterval(card == "golem" || card == "lava hound" ? 23 : 14)
            lastLane = lane
            supportCount = 0
        } else if context.hasPrefix("support-") {
            supportCount += 1
        }
        // Live context includes the card name, e.g. defense-8-rocket.
        let phase = context.split(separator:"-",maxSplits:2)
        let defended = phase.count >= 2 && phase[0] == "defense" ? Int32(phase[1]) : nil
        if card == "barbarian barrel" || (card == "tornado" && defended == 12) {
            barrelCooldown = now.addingTimeInterval(3)
            barrelSide = 0
        }
        if context.hasPrefix("defense-") {
            if card == "archers" && danger == 3 && close == 0 && solo && !hasFront { covered[2-lane] = now.addingTimeInterval(2.4) }
            let delay = defended == Self.xbow ? 5.0 : (deep & lane != 0 ? 1.25 : 2.4)
            siegeCovered[lane-1] = defended == Self.xbow
            // A stun buys time but leaves the ground path open.
            let needsBlock = card == "electro dragon" && (defended == 2 || badgeCounts[lane-1] >= 4)
            covered[lane-1] = now.addingTimeInterval(needsBlock ? 0.45 : delay)
            defender = card
            defenseUntil = now.addingTimeInterval(8)
            if !supporting { lastLane = lane }
        } else {
            // One follow-up per defense. A single red marker must not drain the hand.
            defender = ""
            defenseUntil = .distantPast
        }
    }
    mutating func finish(_ won:Bool) -> String {
        guard !decisions.isEmpty else { return "No confirmed card changes to learn from." }
        for k in decisions { weights[k+(won ? "+" : "-"),default:0] += 1 }
        weights["matches",default:0] += 1
        UserDefaults.standard.set(weights,forKey:Self.key)
        let count = games
        self = PushPlan()
        return "Saved result. \(count) matches learned."
    }
}
