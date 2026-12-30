import Foundation
import CoreVideo

// Compiled with the production Swift sources on macOS, without any account or device.
@main enum PracticeChecks {
    // Percent fills in order friendly left/right, enemy left/right. Negative means occluded.
    static func arena(_ hp: [Int], duo: Bool = false, kingSide:Int = 0) -> PreparedScreen {
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,709,1536,kCVPixelFormatType_32BGRA,nil,&buffer) == kCVReturnSuccess)
        let pixel = buffer!
        precondition(CVPixelBufferLockBaseAddress(pixel,[]) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixel,[]) }
        let stride = CVPixelBufferGetBytesPerRow(pixel)
        let bytes = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to:UInt8.self)
        memset(bytes,0,stride*1536)
        let x = duo ? [125,514,125,514] : [116,527,116,527]
        let y = duo ? [972,972,360,335] : [965,965,315,315]
        let width = duo ? 89 : 90
        for i in 0..<4 where hp[i] >= 0 {
            let full: (UInt8,UInt8,UInt8) = i < 2 ? (40,190,250) : (240,44,96)
            let empty: (UInt8,UInt8,UInt8) = i < 2 ? (60,80,110) : (85,40,69)
            for row in (y[i]-3)...(y[i]+3) {
                for dx in -18..<width {
                    let (r,g,b): (UInt8,UInt8,UInt8) = dx < 0 ? (240,190,30) : (dx < hp[i]*width/100 ? full : empty)
                    let p = row*stride + (x[i]+dx)*4
                    bytes[p] = b
                    bytes[p+1] = g
                    bytes[p+2] = r
                    bytes[p+3] = 255
                }
            }
        }
        if kingSide != 0 {
            for y in 1160...1166 {
                for x in 280..<426 {
                    let p = y*stride+x*4
                    bytes[p] = x < 313 ? 30 : 250
                    bytes[p+1] = 190
                    bytes[p+2] = x < 313 ? 240 : 40
                }
            }
            for n in 0..<4 {
                let cx = (kingSide == 1 ? 258 : 418) + 32*(n%2)
                let cy = 1040 + 32*(n/2)
                for dy in -10...10 {
                    for dx in -10...10 {
                        let white = abs(dy) <= 6 && (2...6).contains(abs(dx))
                        let p = (cy+dy)*stride+(cx+dx)*4
                        bytes[p] = white ? 255 : 62
                        bytes[p+1] = white ? 255 : 20
                        bytes[p+2] = white ? 255 : 143
                    }
                }
            }
        }
        return PreparedScreen(buffer:pixel,duplicate:false)
    }

    static func checkTowers() {
        var state = TowerState()
        let t = Date(timeIntervalSince1970:100)
        let visible = arena([20,90,80,40])
        let hidden = arena([-1,90,80,40])
        let covered = arena([-1,-1,-1,-1])
        func observe(_ frame:PreparedScreen, _ tick:Int, code:Int32 = 0) {
            state.update(frame,code:code,time:t.addingTimeInterval(Double(tick)*0.25))
        }
        observe(visible,0)
        precondition(!state.canPump)
        observe(visible,1)
        precondition(state.canPump && state.safeSide == 2 && state.pressure == 2)
        precondition(state.priority(3) == 1 && state.priority(2) == 2)
        // A blackout, a brief obstruction and a capture stall must not imply loss.
        for tick in 2...14 { observe(covered,tick) }
        for tick in 15...18 { observe(hidden,tick) }
        observe(hidden,30)
        precondition(!state.behind && state.note.isEmpty)
        for tick in 31...36 { observe(hidden,tick) }
        precondition(state.behind && state.note.contains("Our left") && state.priority(3) == 2)
        observe(visible,37)
        precondition(state.behind)
        observe(visible,38)
        precondition(!state.behind && state.note.isEmpty)
        let equalized = arena([-1,90,80,-1])
        for tick in 39...51 { observe(equalized,tick) }
        precondition(!state.behind && state.pressure == 1 && state.note.contains("Enemy right"))
        state = TowerState()
        let almostGone = arena([100,0,0,100])
        observe(almostGone,52)
        observe(almostGone,53)
        precondition(state.critical && !state.canPump && state.rocketFinish == 0)
        observe(almostGone,54)
        precondition(state.rocketFinish == 1 && !state.behind)
        observe(covered,55)
        precondition(state.rocketFinish == 0)
        state = TowerState()
        let duo = arena([90,20,10,90],duo:true)
        observe(duo,52,code:2)
        observe(duo,53,code:2)
        precondition(!state.canPump && state.priority(3) == 2 && state.pressure == 1)
        print("PASS: tower confidence, occlusions, capture stalls, lane choices, recovery and 2v2")
    }

    static func checkPortraitLearning() {
        func portrait(_ name:String, _ blue:UInt8) -> PracticeCard {
            let pixels: [UInt8] = (0..<144).map { $0 % 3 == 0 ? blue : 30 }
            return PracticeCard(name:name,cost:3,role:1,feature:pixels)
        }
        var deck = PracticeDeck()
        let gray = portrait("Knight",30), primary = portrait("Knight",90)
        let evolved = portrait("KNIGHT",200)
        precondition(!deck.teach(gray))
        precondition(deck.teach(primary))
        precondition(deck.teach(gray))
        precondition(deck.teach(evolved))
        precondition(deck.cards.count == 1 && deck.cards[0].id == primary.id)
        let learned = deck.cards[0]
        precondition(learned.dimmed == gray.feature && learned.alternate == primary.feature)
        precondition(learned.feature == evolved.feature && !deck.completeLineup)
        for duplicate in [gray,primary,evolved] {
            precondition(!deck.teach(portrait("Cannon",duplicate.feature[0])))
        }
        for i in 1...7 {
            precondition(deck.teach(portrait("Card \(i)",UInt8(100+i))))
        }
        precondition(deck.completeLineup)
        precondition(!deck.teach(portrait("Ninth",160)))
        print("PASS: custom portraits, stable identity, gray forms and lineup limits")
    }

    // Exercise the planner after changing all eight cards. Recognition is
    // intentionally separate here: these fixtures supply known hand identities.
    static func checkAlternateDecks() {
        func make(_ lineup: [(String,Int)]) -> PracticeDeck {
            var deck = PracticeDeck()
            deck.cards = lineup.map { PracticeCard(name:$0.0,cost:$0.1,role:0,feature:[]) }
            return deck
        }
        let cycle = make([("Hog Rider",4),("Cannon",3),("Musketeer",4),("The Log",2),
                          ("Fireball",4),("Ice Golem",2),("Ice Spirit",1),("Skeletons",1)])
        let giant = make([("Giant",5),("Mini P.E.K.K.A",4),("Arrows",3),("Bomber",2),
                          ("Mega Minion",3),("Prince",5),("Zap",2),("Dark Prince",4)])
        let bait = make([("Goblin Barrel",3),("Princess",3),("Knight",3),("Goblin Gang",3),
                         ("Inferno Tower",5),("Ice Spirit",1),("Rocket",6),("The Log",2)])
        let now = Date()
        var tracking = PushPlan()
        tracking.solo = true
        tracking.played("Giant Snowball",lane:1,context:"open-snowball")
        precondition(!tracking.hasFront && !tracking.supporting)
        tracking.played("Ice Golem",lane:2,context:"open-ice golem")
        precondition(tracking.hasFront && tracking.frontLane == 2 && !tracking.supporting)
        tracking.played("Lava Hound",lane:1,context:"open-lava hound")
        precondition(tracking.supporting && tracking.frontLane == 1)
        let targetX = 150.0/709, targetY = 383.0/1536
        precondition(!tracking.permitsTowerPressure("Miner",x:targetX,y:targetY))
        let towers = arena([100,100,76,90])
        tracking.towers.update(towers,code:0,time:now.addingTimeInterval(-0.3))
        tracking.towers.update(towers,code:0,time:now)
        precondition(tracking.permitsTowerPressure("Miner",x:targetX,y:targetY))
        precondition(!tracking.permitsTowerPressure("Knight",x:targetX,y:targetY))
        precondition(!tracking.permitsTowerPressure("Miner",x:0.5,y:targetY))
        tracking.observe(2,kinds:[0,2],at:now)
        precondition(!tracking.permitsTowerPressure("Miner",x:targetX,y:targetY))
        func scenario(_ deck:PracticeDeck, _ slots:[Int], _ amount:Int,
                      lane:Int = 0, enemy:Int32 = 0, crowd:Bool = false) -> ArenaCue {
            var state = PushPlan()
            state.solo = true
            state.weights = [:]
            for tick in 0...6 {
                let stamp = now.addingTimeInterval(Double(tick-6)*0.4)
                state.observe(0,kinds:[0,0],at:stamp)
                state.meter(amount,at:stamp)
            }
            if lane != 0 {
                state.badgeCounts[lane-1] = crowd ? 4 : 1
                let kinds: [Int32] = lane == 1 ? [enemy,0] : [0,enemy]
                state.observe(lane | (crowd ? lane << 16 : 0),kinds:kinds,at:now)
            }
            let hand: [PracticeCard?] = slots.map { deck.cards[$0] }
            let read = PracticeReading(features:[],hand:hand,elixir:amount,tip:nil)
            let move = deck.cue(read,lanes:lane,threat:enemy,plan:state)
            if move != .waiting {
                precondition((1...4).contains(move.slot))
                let card = deck.cards[slots[move.slot-1]]
                precondition(card.name == move.name && card.cost <= amount)
                precondition((0.1...0.9).contains(move.x) && (0.15...0.74).contains(move.y))
            }
            return move
        }
        let rush = scenario(cycle,[4,1,0,2],10)
        let push = scenario(giant,[2,0,1,3],10)
        precondition(rush.name == "Hog Rider" && push.name == "Giant" && rush.y < push.y)
        for side in [1,2] {
            let block = scenario(cycle,[2,0,1,4],3,lane:side,enemy:5)
            let cover = scenario(cycle,[1,0,3,2],4,lane:side,enemy:1)
            let arrows = scenario(giant,[1,2,0,7],3,lane:side,enemy:1,crowd:true)
            let log = scenario(bait,[7,4,3,1],2,lane:side,enemy:3,crowd:true)
            precondition(block.name == "Cannon" && cover.name == "Musketeer")
            precondition(arrows.name == "Arrows" && log.name == "The Log")
            for decision in [block,cover,arrows,log] {
                precondition((decision.x < 0.5) == (side == 1))
            }
            precondition(scenario(bait,[7,4,3,1],2,lane:side,enemy:1,crowd:true) == .waiting)
            precondition(scenario(cycle,[2,0,1,4],2,lane:side,enemy:5) == .waiting)
        }
        var checked = 0
        for deck in [cycle,giant,bait] {
            for mask in 0..<256 where mask.nonzeroBitCount == 4 {
                let slots = deck.cards.indices.filter { mask & (1 << $0) != 0 }
                for amount in [0,3,6,10] {
                    _ = scenario(deck,slots,amount)
                    _ = scenario(deck,slots,amount,lane:1,enemy:1)
                    _ = scenario(deck,slots,amount,lane:2,enemy:2)
                    checked += 3
                }
            }
        }
        precondition(checked == 2520)
        print("PASS: custom deck decisions, mirrored counters and 2520 budget/slot checks")
    }

    static func checkBridgeTrace() throws {
        // Scanner output from four windows of the failed 154.5 s match.
        // Tenths, elixir, mask, lead y and HP, counts, kinds, rider y and x.
        // Simulate selection acknowledgement on the following scan. This
        // exercises decision timing, not device latency or the match outcome.
        let data = try Data(contentsOf:URL(fileURLWithPath:"Tests/BridgeTrace.json"))
        let rows = try JSONDecoder().decode([[Int]].self,from:data)
        let deck = PracticeDeck()
        let cards = try JSONDecoder().decode([PracticeCard].self,from:
            Data(contentsOf:URL(fileURLWithPath:"Config/Arena/ArenaSamples.json")))
        let now = Date()
        precondition(PushPlan.classify("Ice Golem") == PushPlan.iceGolem)
        precondition(PushPlan.classify("Golem") == 2)
        precondition(PushPlan.classify("Musketeer") == PushPlan.ranged)
        for phase in 0...2 {
            var plan = PushPlan()
            var hand = [PracticeCard?]()
            var tracker = PlayTracker()
            var last = -100
            var ready = 0, cast = 0, left = 0, right = 0, monk = 0
            for r in rows where phase == 0 || r[0] % 2 == phase-1 {
                let t = r[0]
                if t-last > 5 {
                    plan = PushPlan()
                    plan.solo = true
                    plan.weights = [:]
                    let ids = t < 800 ? [0,3,2,6] : (t < 1000 ? [7,4,2,6] : (t < 1250 ? [1,4,2,6] : [0,4,2,6]))
                    hand = ids.map { cards[$0] }
                }
                last = t
                let stamp = now.addingTimeInterval(Double(t)/10)
                plan.meter(r[1],at:stamp)
                plan.badgeCounts = [r[7],r[8]]
                plan.track(r[3...6].map { Int32($0) },at:stamp)
                plan.observe(r[2],kinds:[Int32(r[9]),Int32(r[10])],at:stamp,
                             rider:r[11...14].map { Int32($0) })
                let lane = plan.defenseSide(plan.danger)
                let kind: Int32 = lane == 0 ? 0 : plan.types[lane-1]
                let view = PracticeReading(features:[],hand:hand,elixir:r[1],tip:nil)
                let cue = deck.cue(view,lanes:plan.danger,threat:kind,plan:plan)
                if t < 554 { precondition(cue.name != "Lumberjack" && cue.name != "Electro Dragon") }
                if t < 600 && left == 0 && cue.name == "Lumberjack" && cue.x < 0.5 { left = t }
                if (860..<920).contains(t) && cast == 0 {
                    if ready == 0 && cue.name == "Tornado" {
                        precondition(plan.preparingPull == 1)
                        tracker.start(slot:0,card:cards[7],amount:r[1],at:stamp,cue:cue,danger:1)
                        ready = t
                    } else if ready > 0 {
                        let action = tracker.observe(at:stamp,raised:0,boundary:false,current:cards[7].id,
                            amount:r[1],stillWanted:cue.name == "Tornado",fresh:true,staging:plan.preparingPull == 1)
                        if action == .place {
                            precondition(plan.freshHog == 1 && r[11] > 0 && cue.x == 299.0/709 && cue.y == 1010.0/1536)
                            cast = t
                        } else { precondition(action == .wait) }
                    }
                }
                if (1120..<1217).contains(t) && cue.name == "Monk" {
                    precondition(cue.x > 0.5)
                    if monk == 0 { monk = t }
                }
                if t >= 1260 && right == 0 && cue.name == "Lumberjack" && cue.x > 0.5 { right = t }
            }
            print("Replay tenths, phase",phase,"left",left,"prepare",ready,"cast",cast,"right Monk",monk,"right",right)
            precondition((554...578).contains(left) && (873...891).contains(ready))
            precondition((901...911).contains(cast) && (1120...1175).contains(monk) && (1263...1292).contains(right))
        }
        for side in 1...2 {
            var state = PushPlan()
            state.solo = true
            let crowded = arena([-1,-1,100,100],kingSide:side)
            state.towers.update(crowded,code:0,time:now.addingTimeInterval(-0.4))
            precondition(state.towers.kingSwarm == 0)
            state.towers.update(crowded,code:0,time:now.addingTimeInterval(-0.2))
            state.towers.update(crowded,code:0,time:now)
            state.observe(3-side,kinds:[0,0],at:now)
            precondition(state.towers.kingSwarm == side && state.defenseSide(3) == side)
            for amount in [2,3,5] {
                let hand:[PracticeCard?] = [cards[7],cards[4],cards[2],cards[6]]
                let read = PracticeReading(features:[],hand:hand,elixir:amount,tip:nil)
                let reply = deck.cue(read,lanes:state.danger,plan:state)
                if amount == 2 { precondition(reply == .waiting) }
                else {
                    precondition(reply.name == "Tornado" && (reply.x < 0.5) == (side == 1))
                    precondition(reply.y == 982.0/1536 && !reply.answersBarrel(side))
                }
            }
            state.towers.update(arena([-1,-1,100,100]),code:0,time:now.addingTimeInterval(0.05))
            precondition(state.towers.kingSwarm == 0)
            state = PushPlan()
            state.solo = true
            state.badgeCounts[side-1] = 1
            var kinds: [Int32] = [0,0]
            kinds[side-1] = PushPlan.iceGolem
            state.observe(side,kinds:kinds,at:now)
            precondition(state.danger == 0 && state.passive == side)
            var finish = state
            let low = arena(side == 1 ? [100,100,0,100] : [100,100,100,0])
            let rocketCard = PracticeCard(name:"Rocket",cost:6,role:1,feature:[])
            let readyShot = PracticeReading(features:[],hand:[rocketCard,nil,nil,nil],elixir:6,tip:nil)
            for tick in 0...2 {
                finish.towers.update(low,code:0,time:now.addingTimeInterval(Double(tick)*0.25))
                let cue = deck.cue(readyShot,lanes:0,threat:PushPlan.iceGolem,plan:finish)
                if tick < 2 { precondition(cue == .waiting) }
                else { precondition(cue.name == "Rocket" && (cue.x < 0.5) == (side == 1)) }
            }
            kinds[side-1] = state.assess([5,PushPlan.iceGolem],lane:side-1)
            var rider: [Int32] = [0,0,0,0]
            rider[side-1] = 400
            rider[side+1] = side == 1 ? 210 : 790
            state.observe(side | (side << 18),kinds:kinds,at:now.addingTimeInterval(0.1),rider:rider)
            precondition(state.preparingPull == side && state.freshHog == 0 && state.danger == side)
            state.observe(side | (side << 18),kinds:[0,0],at:now.addingTimeInterval(0.5),rider:[0,0,0,0])
            precondition(state.preparingPull == side && state.freshHog == 0)
            state.observe(side | (side << 18),kinds:[0,0],at:now.addingTimeInterval(1.3),rider:[0,0,0,0])
            precondition(state.trackedHog == 0 && state.freshHog == 0)
            for tick in 0...9 {
                let y = Int32(355+tick*2)
                state.track(side == 1 ? [y,0,-1,-1] : [0,y,-1,-1],at:now.addingTimeInterval(2+Double(tick)/30))
            }
            precondition(state.rushing == side)
        }
        var stale = PlayTracker()
        stale.start(slot:1,card:cards[1],amount:10,at:now)
        func tick(_ t:Double,_ replacement:Bool) -> PlayTracker.Action {
            stale.observe(at:now.addingTimeInterval(t),raised:1,boundary:true,current:cards[1].id,
                          amount:10,stillWanted:false,fresh:true,replacementReady:replacement)
        }
        precondition(tick(0.2,false) == .wait && tick(0.4,false) == .release)
        precondition(tick(0.6,false) == .wait && tick(0.9,true) == .replace)
        print("PASS: full match bridge windows at 10 and 5 Hz, brief occlusion, stale selection and movement at 30 Hz")
    }

    // Replay actual scanner rows. Keep the recorded hand fixed until the
    // first response, since a different action changes the rest of a game.
    static func checkStalls() throws {
        let rows = try JSONDecoder().decode([[Int]].self,from:Data(contentsOf:URL(fileURLWithPath:"Tests/StallTrace.json")))
        let cards = try JSONDecoder().decode([PracticeCard].self,from:Data(contentsOf:URL(fileURLWithPath:"Config/Arena/ArenaSamples.json")))
        let deck = PracticeDeck()
        let now = Date()
        for (clip,ids) in [(0,[7,1,6,4]),(2,[7,2,6,1]),(3,[1,5,0,2]),(4,[3,0,1,7])] {
            var state = PushPlan()
            state.solo = true
            state.weights = [:]
            let screen = arena([80,90,70,100])
            state.towers.update(screen,code:0,time:now.addingTimeInterval(-1))
            state.towers.update(screen,code:0,time:now)
            var last = 0, first = 0
            for r in rows where r[0] == clip {
                let t = r[1]
                let stamp = now.addingTimeInterval(Double(t)/10)
                state.meter(r[2],at:stamp)
                state.badgeCounts = [r[8],r[9]]
                state.track(r[4...7].map { Int32($0) },at:stamp)
                state.rocketLane = state.witchWindow((r[10] >> 4) & 3,moved:r[10] & 3,at:stamp)
                state.witchAtTower = state.rocketLane == 1
                state.towerTarget = state.witchAtTower ? "Witch" : ""
                state.observe(r[3],kinds:[r[10] == 0 ? 0 : PushPlan.witch,0],at:stamp)
                let side = state.defenseSide(state.danger)
                let reading = PracticeReading(features:[],hand:ids.map { cards[$0] },elixir:r[2],tip:nil)
                let cue = deck.cue(reading,lanes:state.danger,threat:side == 0 ? 0 : state.types[side-1],plan:state)
                let ok = clip < 3 ? cue.name == "Rocket" && cue.x < 0.5 :
                    (cue.slot > 0 && side == (clip == 3 ? 2 : 1) && (cue.x < 0.5) == (side == 1))
                if ok && last == t-1 { first = last; break }
                last = ok ? t : 0
            }
            print("Stall replay",clip,"response tenths",first)
            precondition(first > 0 && first <= [0:974,2:269,3:218,4:370][clip]!)
        }
    }

    static func checkDefense() {
        var plan = PushPlan()
        var deck = PracticeDeck()
        deck.intent = 2
        let bow = PracticeCard(name:"Archers",cost:3,role:1,feature:[])
        let tank = PracticeCard(name:"Golem",cost:8,role:2,feature:[])
        let melee = PracticeCard(name:"Lumberjack",cost:4,role:2,feature:[])
        let spell = PracticeCard(name:"Tornado",cost:3,role:1,feature:[])
        func choice(_ cards:[PracticeCard?], _ threat:Int32 = 0) -> ArenaCue {
            let reading = PracticeReading(features:[],hand:cards,elixir:10,tip:nil)
            return deck.cue(reading,lanes:plan.danger,threat:threat,plan:plan)
        }
        let now = Date()
        plan.observe(1<<14,kinds:[1,0],at:now)
        precondition(choice([tank,bow]) == .waiting)
        plan.observe(1<<10,kinds:[0,0],at:now.addingTimeInterval(0.2))
        precondition(plan.types[0] == 1 && choice([tank,melee,bow],1).slot == 3)
        plan.observe(3,kinds:[1,0],at:now.addingTimeInterval(0.4))
        precondition(choice([melee,spell],1).slot == 2)
        precondition(choice([tank,melee],1) == .waiting)
        plan.played("Archers",lane:1,context:"defense-1")
        precondition(choice([tank,bow]).x > 0.5)
        plan = PushPlan()
        plan.played("Golem",lane:2,context:"open-golem")
        precondition(choice([bow]) == .waiting)
        plan.frontSince = now.addingTimeInterval(-7)
        precondition(choice([melee]) == .waiting)
        let support = choice([bow])
        precondition(support.slot == 1 && support.y > 0.70 && support.x > 0.5)
        plan.observe(1,kinds:[0,0],at:now)
        let intercept = choice([tank,bow,melee])
        precondition(intercept.slot == 2 && intercept.x < 0.5)
        plan = PushPlan()
        plan.played("Lumberjack",lane:1,context:"defense-4")
        plan.frontSince = now.addingTimeInterval(-3)
        precondition(choice([bow]).location.contains("rear cover"))
        plan = PushPlan()
        plan.played("Archers",lane:1,context:"defense-1")
        for i in 0...5 {
            let t = now.addingTimeInterval(Double(i)*0.4-2.1)
            plan.observe(0,kinds:[0,0],at:t)
            plan.meter(9,at:t)
        }
        let hand = PracticeReading(features:[],hand:[tank,spell,nil,nil],elixir:9,tip:nil)
        precondition(deck.cue(hand,lanes:0,plan:plan).name == "Golem")
        plan.observe(1<<14,kinds:[0,0],at:now)
        precondition(choice([tank,melee]).name == "Lumberjack")
        plan.played("Lumberjack",lane:1,context:"open")
        precondition(!plan.nearCap)
        plan.observe(2,kinds:[0,1],at:now)
        precondition(choice([tank,bow],1).name == "Archers")
        print("PASS: post-Archers reserve, distant pressure and subsequent air defense")
        let barrel = PracticeCard(name:"Barbarian Barrel",cost:2,role:3,feature:[])
        for side in 1...2 {
            plan = PushPlan()
            plan.solo = true
            plan.observe(side << 10,kinds:[5,5],at:now)
            precondition(choice([melee,barrel],5).slot != 2)
            precondition(choice([melee,spell],5) == .waiting)
            plan.observe(side | (side << 18),kinds:[5,5],at:now)
            let pull = choice([bow,spell],5)
            precondition(pull.slot == 2 && (pull.x < 0.5) == (side == 1))
            plan.outside = side
            precondition(choice([bow,spell],5).y > pull.y)
            plan.observe(side | (side << 12),kinds:[5,5],at:now)
            precondition(choice([bow,spell],5).slot == 1)
            plan.observe(side | (side << 18) | (side << 16),kinds:[5,5],at:now)
            precondition(choice([bow,spell],5).slot == 2)
            plan.solo = false
            precondition(choice([bow,spell],5).slot == 1)
            plan = PushPlan()
            plan.solo = true
            plan.barrelSide = side
            plan.landingX = side == 1 ? 20 : 76
            plan.impact = Date().addingTimeInterval(0.25)
            let catchBarrel = choice([spell,melee])
            precondition(catchBarrel.slot == 1 && catchBarrel.y > 0.66 && (catchBarrel.x < 0.5) == (side == 1))
            precondition(catchBarrel.answersBarrel(side) && !catchBarrel.answersBarrel(3-side))
            precondition(!pull.answersBarrel(side) && !catchBarrel.answersBarrel(0))
            var pending = PlayTracker()
            pending.start(slot:1,card:melee,amount:10,at:now)
            for step in 1...2 {
                let result = pending.observe(at:now.addingTimeInterval(Double(step)*0.2),
                    raised:1,boundary:true,current:melee.id,amount:10,stillWanted:false,
                    fresh:true,replacementReady:catchBarrel.answersBarrel(side))
                precondition(result == (step == 1 ? .wait : .release))
            }
            plan.landingX += 9
            precondition(choice([spell]).slot == 0)
        }
        let electro = PracticeCard(name:"Electro Dragon",cost:5,role:0,feature:[])
        let pump = PracticeCard(name:"Elixir Collector",cost:6,role:2,feature:[])
        // Osward at 2:34. A weak left contact and five right badges
        // precede a right Barrel. Keep Tornado available after Archers.
        plan = PushPlan()
        plan.solo = true
        plan.badgeCounts = [1,5]
        plan.track([317,403,29,-1],at:now)
        plan.observe(2 | (1<<10) | (2<<16),kinds:[0,0],at:now)
        let rush = PracticeReading(features:[],hand:[electro,bow,spell,tank],elixir:8,tip:nil)
        let defendRush = deck.cue(rush,lanes:plan.danger,plan:plan)
        precondition(defendRush.slot == 2 && defendRush.x > 0.5)
        plan.played(bow.name,lane:2,context:plan.context(bow.name,true,0))
        let sampleTime = Date()
        plan.incomingBarrel(side:2,x:76,y:124,eta:700,at:sampleTime.addingTimeInterval(-0.2))
        plan.incomingBarrel(side:2,x:75,y:120,eta:400,at:sampleTime)
        plan.incomingBarrel(side:1,x:18,y:139,eta:276,at:sampleTime)
        let pull = choice([electro,spell,tank])
        precondition(plan.expectBait && plan.landingY == 122 && pull.slot == 2 && pull.x > 0.5)
        plan.played(spell.name,lane:2,context:plan.context(spell.name,true,12))
        plan.incomingBarrel(side:2,x:76,y:130,eta:100,at:Date())
        precondition(plan.towerRoll == 0)
        plan = PushPlan()
        plan.solo = true
        plan.observe(3 << 10,kinds:[0,0],at:now)
        precondition(choice([electro,bow,pump,tank]).location.contains("Split"))
        plan.observe(1 | (1 << 16),kinds:[3,0],at:now.addingTimeInterval(1))
        precondition(choice([barrel,electro,bow,tank],3).slot == 1)
        plan.electroUntil[0] = Date().addingTimeInterval(4)
        precondition(choice([bow,spell,tank],3).slot == 2)
        let poor = PracticeReading(features:[],hand:[tank,electro,bow,barrel],elixir:2,tip:nil)
        precondition(deck.cue(poor,lanes:1,threat:1,plan:plan) == .waiting)
        precondition(deck.cue(poor,lanes:1,threat:3,plan:plan).slot == 4)
        let rider = PracticeCard(name:"Dragon rider",cost:6,role:2,feature:[])
        plan = PushPlan()
        plan.weights = [:]
        plan.observe(0x51501,kinds:[1,0],at:now)
        let airDefense = choice([tank,rider,spell,bow],1)
        precondition(airDefense.slot == 4 && airDefense.x < 0.5)
        print("PASS: left Balloon at full elixir selects Archers in slot four")
        var tracker = PlayTracker()
        func stepPlay(_ t:Double,_ wanted:Bool,_ lifted:Bool = true,_ fresh:Bool = true) -> PlayTracker.Action {
            tracker.observe(at:now.addingTimeInterval(t),raised:lifted ? 1 : nil,boundary:lifted,
                            current:lifted ? barrel.id : bow.id,amount:lifted ? 10 : 8,stillWanted:wanted,fresh:fresh)
        }
        tracker.start(slot:1,card:barrel,amount:10,at:now)
        for delay in [0.2, 0.6] {
            let action = tracker.observe(at:now.addingTimeInterval(delay),raised:nil,boundary:false,
                current:barrel.id,amount:10,stillWanted:true,fresh:true)
            precondition(action == (delay < 0.5 ? .wait : .reassess))
        }
        tracker.start(slot:1,card:barrel,amount:10,at:now)
        precondition(stepPlay(0.2,false) == .wait)
        precondition(stepPlay(0.4,false) == .release)
        precondition(stepPlay(0.6,true) == .wait)
        precondition(stepPlay(0.8,true) == .place)
        precondition(stepPlay(0.9,true) == .wait)
        precondition(stepPlay(1.0,false,false) == .confirmed)
        tracker.start(slot:1,card:barrel,amount:10,at:now)
        precondition(stepPlay(1.1,true,true,false) == .wait)
        precondition(stepPlay(1.1,true) == .place)
        precondition(stepPlay(1.1,true) == .wait)
        precondition(stepPlay(2.2,true) == .wait)
        precondition(stepPlay(3.3,true) == .place)
        precondition(stepPlay(4.4,false,false) == .confirmed)
        tracker.start(slot:1,card:barrel,amount:10,at:now)
        precondition(stepPlay(1.1,false) == .wait)
        precondition(stepPlay(2.2,false) == .release)
        precondition(stepPlay(3.3,false,false) == .wait)
        precondition(stepPlay(4.4,false,false) == .reassess)
        plan = PushPlan()
        plan.observe(0xa0002,kinds:[0,1],at:now)
        precondition(choice([pump,barrel,tank,melee],1) == .waiting)
        precondition(choice([pump,barrel,bow,melee],1).slot == 3)
        plan = PushPlan()
        plan.observe(0xa0002,kinds:[0,3],at:now)
        precondition(choice([pump,barrel,tank,melee],3).slot == 2)
        print("PASS: raised Barrel recovery, slow frames, air and ground defenses")
        plan = PushPlan()
        plan.solo = true
        plan.weights = [:]
        let field = arena([92,100,76,71])
        for i in 0...2 {
            let stamp = now.addingTimeInterval(Double(i-2)*1.1)
            plan.towers.update(field,code:0,time:stamp)
            plan.observe(0,kinds:[0,0],at:stamp)
            plan.meter(9,at:stamp)
        }
        precondition(plan.nearCap && plan.towers.pressure == 2)
        precondition(choice([bow,spell,barrel]).location.contains("Split"))
        precondition(choice([pump,spell,melee,tank]).name != pump.name)
        precondition(choice([pump,electro,melee,tank]).name != pump.name)
        let invest = choice([tank,pump,bow,electro])
        precondition(invest.slot == 2 && invest.x > 0.5)
        plan.played(pump.name,lane:2,context:"open-pump")
        precondition(choice([tank,pump,bow,electro]).slot == 1)
        plan.played(tank.name,lane:2,context:"open-golem")
        plan.frontSince = now.addingTimeInterval(-10)
        precondition(choice([rider,melee,bow,spell]).slot == 1)
        plan.played(rider.name,lane:2,context:"support-rider")
        plan.frontSince = now.addingTimeInterval(-16)
        let escort = choice([bow,melee,spell,pump])
        precondition(escort.slot == 2 && escort.x > 0.5 && escort.y < 0.6)
        plan.track([235,0,-1,-1],at:now)
        plan.track([273,0,82,-1],at:now.addingTimeInterval(0.6))
        plan.observe(1<<14,kinds:[0,0],at:now.addingTimeInterval(0.6))
        let stun = choice([bow,electro,melee,pump])
        precondition(stun.slot == 2 && stun.x < 0.5)
        plan.track([320,0,18,-1],at:now.addingTimeInterval(1.2))
        precondition(choice([bow,electro,melee,pump]).slot == 1)
        print("PASS: pump, weak tower targeting, late escort and health-aware early interception")
        let monk = PracticeCard(name:"Monk",cost:5,role:1,feature:[])
        let gray = [UInt8](repeating:155,count:144)
        let color = Array(repeating:[UInt8]([220,100,30]),count:48).flatMap { $0 }
        let grayHand = PracticeReading(features:[gray,color],hand:[monk,melee],elixir:5,tip:nil)
        precondition(!grayHand.playable(0) && grayHand.playable(1) && !grayHand.playable(2))
        var shield = PushPlan()
        shield.solo = true
        shield.close = 2
        shield.played("Monk",lane:2,context:"defense-8")
        let deployed = shield.monkDeployed
        for (i,mask) in [2,1,2,2,2].enumerated() {
            shield.protection(ready:i != 3,threats:mask,elixir:1,at:deployed.addingTimeInterval(Double(i)*0.2))
            precondition(shield.protect == (i == 2))
        }
        shield.protection(ready:true,threats:2,elixir:0,at:deployed.addingTimeInterval(1))
        precondition(!shield.protect)
        shield.protection(ready:true,threats:2,elixir:1,at:deployed.addingTimeInterval(8))
        precondition(!shield.protect)
        // Dec 30 recordings: a late bridge engagement after the old six-second
        // deadline, then split pressure. A single stale reading cannot fire.
        shield.protection(ready:true,threats:2,elixir:1,at:deployed.addingTimeInterval(8.7))
        precondition(shield.protect)
        shield.badgeCounts = [2,2]
        shield.close = 3
        shield.track([540,530,-1,-1],at:deployed.addingTimeInterval(9.3))
        shield.protection(ready:true,threats:0,elixir:2,at:deployed.addingTimeInterval(9.3))
        precondition(shield.protect)
        shield.badgeCounts = [2,1]
        shield.protection(ready:true,threats:1,elixir:2,at:deployed.addingTimeInterval(9.7))
        precondition(!shield.protect)
        shield.protection(ready:false,threats:2,elixir:2,at:deployed.addingTimeInterval(10))
        precondition(!shield.protect)
        var sparseFlight = PushPlan()
        sparseFlight.solo = true
        sparseFlight.trackBalloon((104 << 12) | 470,visible:1,at:now)
        sparseFlight.trackBalloon((104 << 12) | 506,visible:1,at:now.addingTimeInterval(1.4))
        precondition(sparseFlight.balloonLane == 1)
        sparseFlight.trackBalloon(0,visible:0,at:now.addingTimeInterval(1.5))
        precondition(sparseFlight.balloonLane == 0)
        print("PASS: late protection, split pressure, lone distraction and sparse Balloon tracking")
        let rocket = PracticeCard(name:"Rocket",cost:6,role:1,feature:[])
        for side in 1...2 {
            var demo = PushPlan()
            demo.solo = true
            demo.clearSince = now.addingTimeInterval(-4)
            demo.startTime = now.addingTimeInterval(-8)
            let opening = PracticeReading(features:[],hand:[monk,rocket,bow,tank],elixir:9,tip:nil)
            let rear = deck.cue(opening,lanes:0,plan:demo)
            precondition(rear.name == "Archers" && rear.y > 0.7)
            let balloon = PracticeReading(features:[],hand:[spell,tank,melee,pump],elixir:8,tip:nil)
            demo.observe(side,kinds:side == 1 ? [1,0] : [0,1],at:now)
            let pull = deck.cue(balloon,lanes:side,threat:1,plan:demo)
            precondition(pull.name == "Tornado" && pull.y == 0.49 && (pull.x < 0.5) == (side == 1))
            precondition(deck.cue(opening,lanes:side,threat:1,plan:demo).location != "Rear opening")
        }
        // Replay: a Golem from the back left the 807/3052 tower undefended.
        // When the lane is safe, keep the Dragon and delayed Lumberjack sequence.
        for side in 1...2 {
            plan = PushPlan()
            plan.solo = true
            plan.weights = [:]
            plan.clearSince = now.addingTimeInterval(-4)
            let weakLane = arena(side == 1 ? [26,100,55,100] : [100,26,100,55])
            plan.towers.update(weakLane,code:0,time:now.addingTimeInterval(-0.3))
            plan.towers.update(weakLane,code:0,time:now)
            let guardCue = choice([tank,electro,monk,rocket])
            precondition(guardCue.name != "Golem" && guardCue.slot > 0)
            plan.towers = TowerState()
            plan.played(tank.name,lane:side,context:"open-golem")
            plan.frontSince = now.addingTimeInterval(-7)
            let firstEscort = choice([monk,melee,electro,spell])
            precondition(firstEscort.name == "Electro Dragon" && (firstEscort.x < 0.5) == (side == 1))
            plan.played(electro.name,lane:side,context:"support-electro dragon")
            precondition(choice([melee,spell]).slot == 0)
            plan.frontSince = now.addingTimeInterval(-15)
            plan.electroUntil[side-1] = now.addingTimeInterval(-2)
            let lateEscort = choice([monk,melee,spell,rocket])
            precondition(lateEscort.name == "Lumberjack" && (lateEscort.x < 0.5) == (side == 1))
            let air = deck.cue(PracticeReading(features:[],hand:[melee,bow],elixir:5,tip:nil),
                               lanes:3-side,threat:1,plan:plan)
            precondition(air.name == "Archers" && (air.x < 0.5) != (side == 1))
        }
        print("PASS: mirrored Golem escorts, weak tower and opposite air pressure")
        // Slot two raised, ten elixir, one right-lane badge, health hidden by
        // the deployment overlay. The normal planning pass abstains.
        var pending = PlayTracker()
        let leftArchers = ArenaCue(slot:2,name:bow.name,x:0.32,y:0.68,location:"Left ranged defense")
        for side in 1...2 {
            var overlay = PushPlan()
            overlay.solo = true
            overlay.badgeCounts[side-1] = 1
            overlay.track(side == 2 ? [0,312,-1,-1] : [312,0,-1,-1],at:now)
            overlay.observe(side << 10,kinds:[0,0],at:now)
            let hand = PracticeReading(features:[],hand:[tank,bow,melee,rocket],elixir:10,tip:nil)
            let live = deck.cue(hand,lanes:side,plan:overlay)
            precondition(live == .waiting)
            pending.start(slot:1,card:bow,amount:10,at:now,cue:leftArchers)
            let frame = now.addingTimeInterval(0.32)
            let target = pending.placement(live,at:frame,plan:overlay,amount:10)
            precondition(target.slot == 2 && target.name == bow.name && (target.x < 0.5) == (side == 1))
            precondition((0.48...0.74).contains(target.y))
            precondition(pending.observe(at:frame,raised:1,boundary:true,current:bow.id,amount:10,
                                         stillWanted:target.slot == 2,fresh:true) == .place)
            precondition(pending.observe(at:now.addingTimeInterval(0.65),raised:nil,boundary:false,
                                         current:spell.id,amount:7,stillWanted:false,fresh:true) == .confirmed)
            pending.start(slot:1,card:bow,amount:10,at:now,cue:leftArchers)
            overlay.types[side-1] = PushPlan.skeletons
            precondition(pending.placement(.waiting,at:frame,plan:overlay,amount:10) == .waiting)
        }
        for unit in [bow,melee,electro,monk,tank,rocket,pump,spell,barrel] {
            let selected = ArenaCue(slot:2,name:unit.name,x:0.31,y:0.65,location:"Left")
            pending.start(slot:1,card:unit,amount:10,at:now,cue:selected)
            let troop = [bow,melee,electro,monk,tank].contains(unit)
            let frame = now.addingTimeInterval(0.4)
            precondition(pending.placement(.waiting,at:frame,plan:PushPlan(),amount:10) == (troop ? selected : .waiting))
            precondition(pending.placement(.waiting,at:frame,plan:PushPlan(),amount:9) == .waiting)
            precondition(pending.placement(.waiting,at:now.addingTimeInterval(2),plan:PushPlan(),amount:10) == .waiting)
            var contact = PushPlan()
            contact.solo = true
            contact.badgeCounts = [1,0]
            contact.observe(1,kinds:[0,0],at:frame)
            pending.start(slot:1,card:unit,amount:10,at:now,cue:selected,danger:1)
            let keep = [bow,melee,electro,monk].contains(unit)
            precondition(pending.placement(.waiting,at:frame,plan:contact,amount:10) == (keep ? selected : .waiting))
            contact.types[0] = PushPlan.skeletons
            precondition(pending.placement(.waiting,at:frame,plan:contact,amount:10) == .waiting)
            var cancels = 0
            for tick in 1...30 {
                let action = pending.observe(at:now.addingTimeInterval(Double(tick)*0.2),raised:1,boundary:true,
                                             current:unit.id,amount:10,stillWanted:false,fresh:true)
                if action == .release { cancels += 1 } else { precondition(action == .wait) }
            }
            precondition(cancels == 1)
            precondition(pending.observe(at:now.addingTimeInterval(6.1),raised:1,boundary:true,
                                         current:unit.id,amount:10,stillWanted:true,fresh:true) == .place)
        }
        print("PASS: raised Archers placement on both sides, bounded cancellation across nine cards")
        // Same four cards, two slot orders. A distant stationary badge kept
        // refreshing far, even when neither bridge had an incoming attacker.
        for lockedHand: [PracticeCard?] in [[spell,pump,tank,rocket],[pump,spell,rocket,tank]] {
            plan = PushPlan()
            plan.solo = true
            for tick in 0...8 {
                let stamp = now.addingTimeInterval(Double(tick-8)*0.3)
                plan.track([272,0,42,-1],at:stamp)
                plan.observe(1 << 14,kinds:[0,0],at:stamp)
                plan.meter(10,at:stamp)
            }
            let push = choice(lockedHand)
            precondition(plan.stalledAtTen && push.name == "Golem" && push.y > 0.7)
            plan.track([283,512,-1,73],at:now)
            plan.badgeCounts = [0,1]
            plan.observe(2 | (2 << 12),kinds:[0,0],at:now)
            let rescue = choice(lockedHand)
            precondition(rescue.name == "Tornado" && rescue.x > 0.5)
            plan.observe(2,kinds:[0,PushPlan.skeletons],at:now)
            precondition(choice(lockedHand,PushPlan.skeletons) == .waiting)
            plan.meter(9,at:now)
            precondition(!plan.stalledAtTen)
        }
        for lane in 1...2 {
            plan = PushPlan()
            plan.solo = true
            plan.badgeCounts[lane-1] = 5
            let attack = lane | (lane << 12) | (lane << 16) | (lane << 18)
            plan.track(lane == 1 ? [531,0,-1,-1] : [0,531,-1,-1],at:now)
            plan.observe(attack,kinds:[0,0],at:now)
            let block = choice([electro,monk,bow,rocket])
            precondition(block.name == "Monk" && (block.x < 0.5) == (lane == 1))
            precondition(choice([electro,melee,spell,rocket],2).name == "Lumberjack")
            plan.played(electro.name,lane:lane,context:"defense-2-electro dragon")
            precondition(plan.covered[lane-1].timeIntervalSinceNow < 0.6)
            plan.covered[lane-1] = .distantPast
            let remaining = PracticeReading(features:[],hand:[pump,bow,rocket,monk],elixir:3,tip:nil)
            let backup = deck.cue(remaining,lanes:lane,plan:plan)
            precondition(backup.name == "Archers" && backup.y < 0.57)
        }
        print("PASS: both stalled hands, distant structure, urgent pull and mirrored ground blockers")
        // The 44 HP loss: a nearby support unit cannot justify a nonlethal
        // Rocket. Repeated low reads on the other side still allow a finish.
        plan = PushPlan()
        plan.solo = true
        plan.rocketLane = 1
        let threatened = arena([88,1,15,90])
        let finishable = arena([88,1,15,4])
        for tick in 0...2 {
            plan.towers.update(threatened,code:0,time:now.addingTimeInterval(Double(tick)*0.25))
        }
        precondition(plan.towers.critical && plan.towers.visibleEnemy(1))
        precondition(choice([rocket,spell]) == .waiting)
        for tick in 3...7 {
            plan.towers.update(finishable,code:0,time:now.addingTimeInterval(Double(tick)*0.25))
        }
        let finishCue = choice([rocket,spell,pump])
        precondition(finishCue.slot == 1 && finishCue.x > 0.5 && finishCue.location == "Rocket low tower")
        plan = PushPlan()
        plan.solo = true
        plan.observe(2,kinds:[0,8],at:now)
        precondition(choice([monk,melee,rocket,spell],8).slot == 1)
        plan = PushPlan()
        plan.solo = true
        plan.towers.update(field,code:0,time:now.addingTimeInterval(-0.3))
        plan.towers.update(field,code:0,time:now)
        plan.rocketLane = 2
        plan.far = 2
        // Replay 02-25-22 at 25.3 s and 01-47-01 at 96.9 s.
        for side in 1...2 {
            var w = plan
            let t = now.addingTimeInterval(0.1)
            precondition(w.witchWindow(side,moved:side,at:now) == 0)
            precondition(w.witchWindow(side,moved:side,at:t) == side)
            w.rocketLane = side
            w.towerTarget = "Witch"
            w.witchAtTower = true
            w.track(side == 1 ? [349,0,-1,-1] : [0,349,-1,-1],at:t)
            let kinds:[Int32] = side == 1 ? [PushPlan.witch,0] : [0,PushPlan.witch]
            w.observe((side << 10) | (side << 16),kinds:kinds,at:t)
            let recordedHand = PracticeReading(features:[],hand:[tank,rocket,pump,melee],elixir:10,tip:nil)
            let packShot = deck.cue(recordedHand,lanes:w.danger,threat:PushPlan.witch,plan:w)
            precondition(packShot.name == "Rocket" && packShot.slot == 2 && (packShot.x < 0.5) == (side == 1))
            let hand = PracticeReading(features:[],hand:[spell,monk,rocket,pump],elixir:7,tip:nil)
            let shot = deck.cue(hand,lanes:w.danger,threat:PushPlan.witch,plan:w)
            precondition(shot.name == "Rocket" && (shot.x < 0.5) == (side == 1))
            var isolated = w
            isolated.far = 0
            let exact = PracticeReading(features:[],hand:[spell,monk,rocket,pump],elixir:6,tip:nil)
            precondition(deck.cue(exact,lanes:isolated.danger,threat:PushPlan.witch,plan:isolated) == shot)
            isolated.far = 3-side
            precondition(deck.cue(exact,lanes:isolated.danger,threat:PushPlan.witch,plan:isolated).name != "Rocket")
            precondition(w.witchWindow(0,moved:0,at:now.addingTimeInterval(0.3)) == side)
            precondition(w.witchWindow(0,moved:0,at:now.addingTimeInterval(0.5)) == 0)
            w.observe(side,kinds:kinds,at:now.addingTimeInterval(0.6))
            precondition(deck.cue(hand,lanes:w.danger,threat:PushPlan.witch,plan:w).name != "Rocket")
            var stuck = PlayTracker()
            stuck.start(slot:1,card:bow,amount:10,at:now,cue:leftArchers)
            var pair = PushPlan()
            pair.solo = true
            pair.badgeCounts[side-1] = 2
            for tick in 0...12 {
                let time = now.addingTimeInterval(Double(tick)*0.2)
                let y = Int32(340+tick*5)
                pair.meter(10,at:time)
                pair.track(side == 1 ? [y,0,-1,-1] : [0,y,-1,-1],at:time)
                pair.observe(side | (side << 16),kinds:[0,0],at:time)
            }
            let cross = PracticeReading(features:[],hand:[electro,melee,monk,spell],elixir:10,tip:nil)
            precondition(deck.cue(cross,lanes:side,plan:pair).name == "Electro Dragon")
            let resumed = stuck.placement(.waiting,at:now.addingTimeInterval(3),plan:pair,amount:10)
            precondition(resumed.name == "Archers" && (resumed.x < 0.5) == (side == 1))
            pair.types[side-1] = PushPlan.skeletons
            precondition(stuck.placement(.waiting,at:now.addingTimeInterval(4),plan:pair,amount:10) == .waiting)
        }
        print("PASS: Witch overlap, bridge veto, crossing pair and lifted Archers recovery")
        let splash = choice([rocket,spell])
        precondition(splash.slot == 1 && splash.y < 0.28 && splash.x > 0.5)
        plan.far = 3
        precondition(choice([rocket,spell]).slot != 1)
        for side in 1...2 {
            var window = plan
            window.rocketLane = side
            window.witchAtTower = true
            window.track(side == 2 ? [244,291,-1,-1] : [291,244,-1,-1],at:now)
            window.observe(3 << 14,kinds:side == 2 ? [0,PushPlan.witch] : [PushPlan.witch,0],at:now)
            let hand = PracticeReading(features:[],hand:[rocket,pump,tank,monk],elixir:8,tip:nil)
            let shot = deck.cue(hand,lanes:0,plan:window)
            precondition(shot.slot == 1 && (shot.x > 0.5) == (side == 2) && shot.y < 0.28)
            precondition(deck.cue(hand,lanes:3-side,plan:window).name != "Rocket")
            window.witchAtTower = false
            precondition(PushPlan.rocketValue("Evo Skeletons") == 0)
            precondition(PushPlan.rocketValue("Evo Wizard") == 5)
            precondition(PushPlan.rocketValue("Pump") == 6)
            var bank = plan
            bank.rocketLane = side
            bank.far = 0
            bank.towerTarget = "Elixir Collector"
            bank.rearPump = (side == 1 ? 90 : 619,250)
            let deny = deck.cue(hand,lanes:0,plan:bank)
            precondition(deny.slot == 1 && deny.y < 0.2 && (deny.x < 0.5) == (side == 1))
            precondition(deck.cue(hand,lanes:3-side,plan:bank).name != "Rocket")
            var spark = plan
            spark.far = side
            spark.rocketLane = side
            spark.sparkyAtTower = true
            let six = PracticeReading(features:[],hand:[rocket,monk,electro,spell],elixir:6,tip:nil)
            precondition(deck.cue(six,lanes:0,plan:spark).name != "Rocket")
            spark.played("Golem",lane:side,context:"open-golem")
            spark.frontSince = now.addingTimeInterval(-11)
            let hit = deck.cue(six,lanes:0,plan:spark)
            precondition(hit.slot == 1 && (hit.x < 0.5) == (side == 1))
            precondition(deck.cue(six,lanes:3-side,plan:spark).name != "Rocket")
            spark.sparkyAtTower = false
            precondition(deck.cue(six,lanes:0,plan:spark).name != "Rocket")
            window.rocketLane = 0
            precondition(deck.cue(hand,lanes:0,plan:window).name != "Rocket")
        }
        var slow = PushPlan()
        slow.solo = true
        slow.badgeCounts = [1,0]
        let slowHand = PracticeReading(features:[],hand:[tank,electro,rocket,pump],elixir:10,tip:nil)
        for (tick,y) in [380,388,397,405].enumerated() {
            let stamp = now.addingTimeInterval(Double(tick)*0.33)
            slow.track([Int32(y),0,33,-1],at:stamp)
            slow.observe(1,kinds:[0,0],at:stamp)
            let reply = deck.cue(slowHand,lanes:1,plan:slow)
            precondition(tick == 0 ? reply == .waiting : reply.name == "Electro Dragon")
        }
        precondition(deck.cue(slowHand,lanes:1,threat:PushPlan.skeletons,plan:slow) == .waiting)
        print("PASS: slow left approach and isolated Skeleton hold")
        for side in [1,2] {
            var pressure = PushPlan()
            pressure.solo = true
            for tick in 0...8 {
                let stamp = now.addingTimeInterval(Double(tick-8)*0.3)
                pressure.meter(10,at:stamp)
                pressure.track(side == 1 ? [490,0,60,-1] : [0,490,-1,60],at:stamp)
                pressure.observe(side | (side << 12),kinds:[0,0],at:stamp)
            }
            func rescue(_ hand:[PracticeCard?], _ kind:Int32 = 0) -> ArenaCue {
                let read = PracticeReading(features:[],hand:hand,elixir:10,tip:nil)
                return deck.cue(read,lanes:side,threat:kind,plan:pressure)
            }
            let block = rescue([spell,tank,rocket,monk])
            precondition(block.slot == 4 && (block.x < 0.5) == (side == 1))
            precondition(rescue([rocket,electro,pump,spell]).slot == 2)
            precondition(rescue([rocket,pump,spell,tank]).slot == 3)
            precondition(rescue([spell,tank,rocket,monk],PushPlan.skeletons) == .waiting)
        }
        for side in [1,2] {
            for defender in ["Archers","Electro Dragon","Monk","Lumberjack"] {
                var transition = PushPlan()
                transition.solo = true
                transition.played(defender,lane:side,context:"defense-2")
                transition.clearSince = now.addingTimeInterval(-2)
                transition.covered[side-1] = .distantPast
                let ranged = ["Archers","Electro Dragon"].contains(defender)
                let hand: [PracticeCard?] = ranged ? [rocket,pump,melee,tank] : [tank,bow,pump,rocket]
                func followUp(_ amount:Int, _ lanes:Int = 0) -> ArenaCue {
                    let read = PracticeReading(features:[],hand:hand,elixir:amount,tip:nil)
                    return deck.cue(read,lanes:lanes,plan:transition)
                }
                let minimum = ranged ? 7 : 6
                precondition(followUp(minimum-1) == .waiting)
                precondition(!followUp(10,3-side).location.hasSuffix("counterattack"))
                let reply = followUp(minimum)
                precondition(reply.name == (ranged ? "Lumberjack" : "Archers"))
                precondition((reply.x < 0.5) == (side == 1) && reply.location.hasSuffix("counterattack"))
                transition.played(reply.name,lane:side,context:"counter-test")
                precondition(!transition.counter && transition.defender.isEmpty)
            }
            var escortPlan = PushPlan()
            escortPlan.solo = true
            escortPlan.played("Golem",lane:side,context:"open-golem")
            escortPlan.frontSince = now.addingTimeInterval(-12)
            let recorded = PracticeReading(features:[],hand:[rocket,electro,pump,spell],elixir:10,tip:nil)
            let support = deck.cue(recorded,lanes:0,plan:escortPlan)
            precondition(support.slot == 2 && (support.x < 0.5) == (side == 1))
            let divert = deck.cue(recorded,lanes:3-side,threat:1,plan:escortPlan)
            precondition(!divert.location.hasSuffix("Golem escort"))
            escortPlan.played("Electro Dragon",lane:side,context:"support-electro dragon")
            escortPlan.clearSince = now.addingTimeInterval(-3)
            escortPlan.startTime = now.addingTimeInterval(-130)
            let second = PracticeReading(features:[],hand:[rocket,melee,pump,spell],elixir:6,tip:nil)
            let rush = deck.cue(second,lanes:0,plan:escortPlan)
            precondition(rush.slot == 2 && (rush.x < 0.5) == (side == 1))
            escortPlan.deep = 3-side
            escortPlan.played("Archers",lane:3-side,context:"defense-2-archers")
            precondition(!escortPlan.supporting && !escortPlan.hasFront)
            escortPlan.deep = 0
            escortPlan.covered[2-side] = .distantPast
            let regroup = PracticeReading(features:[],hand:[rocket,melee,pump,spell],elixir:8,tip:nil)
            let back = deck.cue(regroup,lanes:0,anticipated:2,plan:escortPlan)
            precondition(back.slot == 2 && (back.x < 0.5) == (side == 2))
            var urgentPlan = PushPlan()
            urgentPlan.solo = true
            urgentPlan.badgeCounts = [4,4]
            urgentPlan.observe(side | (side << 12),kinds:[2,2],at:now)
            let cheap = PracticeReading(features:[],hand:[rocket,monk,pump,bow],elixir:3,tip:nil)
            let intercept = deck.cue(cheap,lanes:side,threat:2,plan:urgentPlan)
            precondition(intercept.slot == 4 && (intercept.x < 0.5) == (side == 1))
        }
        print("PASS: mirrored defense, reserve, counterattack and interruption")
        var staticTesla = PushPlan()
        staticTesla.solo = true
        staticTesla.badgeCounts = [1,0]
        for tick in 0...8 {
            let t = now.addingTimeInterval(Double(tick-8)*0.3)
            staticTesla.meter(10,at:t)
            staticTesla.track([311,0,55,-1],at:t)
            staticTesla.observe(1 << 10,kinds:[PushPlan.tesla,0],at:t)
        }
        let jam = PracticeReading(features:[],hand:[melee,pump,tank,rocket],elixir:10,tip:nil)
        precondition(staticTesla.danger == 0 && deck.cue(jam,lanes:0,plan:staticTesla).name == "Golem")
        staticTesla.track([370,0,94,-1],at:now.addingTimeInterval(0.3))
        staticTesla.observe(1,kinds:[2,0],at:now.addingTimeInterval(0.3))
        precondition(staticTesla.danger == 1)
        print("PASS: eight-elixir Witch tower shots, opposite pressure and stationary Tesla recovery")
        plan.far = 0
        plan.remember("Balloon")
        precondition(choice([rocket,spell]).slot != 1)
        precondition(choice([rocket,bow]).slot == 1)
        plan.observe(1,kinds:[5,0],at:now)
        precondition(choice([rocket,spell],5).slot != 1)
        // Recreate the bridge lock with no affordable ground blocker.
        for side in 1...2 {
            plan = PushPlan()
            plan.solo = true
            plan.observe(side << 10,kinds:side == 1 ? [8,0] : [0,8],at:now)
            let locked = PracticeReading(features:[],hand:[tank,rocket,spell,electro],elixir:6,tip:nil)
            func response() -> ArenaCue {
                deck.cue(locked,lanes:side,threat:PushPlan.xbow,plan:plan)
            }
            precondition(response() == .waiting)
            plan.bridgeSiege = 3-side
            precondition(response() == .waiting)
            plan.bridgeSiege = side
            let hit = response()
            precondition(hit.slot == 2 && (hit.x < 0.5) == (side == 1) && (0.38...0.39).contains(hit.y))
            plan.bridgeSiege = side << 2
            let outside = response()
            precondition(outside.slot == 2 && abs(outside.x-0.5) > abs(hit.x-0.5))
            plan.bridgeSiege = 16
            if side == 1 { precondition(response().slot == 2 && response().y > hit.y) }
            else { precondition(response() == .waiting) }
            plan.bridgeSiege = side | (side << 2)
            precondition(response() == .waiting)
            plan.bridgeSiege = side
            precondition(choice([monk,rocket,spell,electro],8).slot == 1)
            plan.played("Rocket",lane:side,context:plan.context("Rocket",true,8))
            precondition(plan.covered[side-1].timeIntervalSinceNow > 4 && response() == .waiting)
            plan.played("Tornado",lane:side,context:plan.context("Tornado",true,12))
            precondition(plan.barrelCooldown > Date() && plan.barrelSide == 0)
        }
        plan = PushPlan()
        plan.solo = true
        plan.clearSince = now.addingTimeInterval(-4)
        plan.meter(9,at:now.addingTimeInterval(-1.5))
        plan.meter(9,at:now)
        let awkward = PracticeReading(features:[],hand:[tank,rocket,spell,pump],elixir:9,tip:nil)
        precondition(deck.cue(awkward,lanes:0,plan:plan) == .waiting)
        precondition(choice([tank,rocket,spell,pump]).name == "Golem")
        plan.played(pump.name,lane:2,context:"open-pump")
        let supported = PracticeReading(features:[],hand:[tank,rocket,spell,bow],elixir:9,tip:nil)
        precondition(deck.cue(supported,lanes:0,plan:plan) == .waiting)
        plan.meter(9,at:now.addingTimeInterval(-1.5))
        plan.meter(9,at:now)
        precondition(deck.cue(supported,lanes:0,plan:plan).name == "Golem")
        let eight = [electro,monk,bow,rocket,tank,pump,melee,spell]
        precondition(eight.reduce(0) { $0 + $1.cost } == 40)
        // Battle log fixtures describe risk, not the enemy's play order.
        let opponents = [
            "Knight|Archer Queen|Evo Tesla|Skeletons|Electro Spirit|X-Bow|Fireball|The Log",
            "Evo Witch|Hero Valkyrie|Hero Wizard|Goblin Barrel|Graveyard|Knight|Mini P.E.K.K.A|Arrows",
            "Evo Golem|Giant Snowball|Zap|Fire Spirit|Ice Spirit|Electro Spirit|Heal Spirit|Skeletons",
            "Evo Skeleton Army|Skeleton Dragons|Evo Valkyrie|Clone|Barbarian Barrel|Ice Wizard|Elixir Golem|Sparky",
            "Evo Witch|Hero Valkyrie|Giant Skeleton|Balloon|Minion Horde|Goblin Gang|Fireball|Spear Goblins",
            "Evo Tesla|Hero Royal Giant|Evo Goblin Drill|Ice Spirit|Bomber|The Log|Poison|Skeletons",
            "Evo Goblin Barrel|The Log|Tornado|Bats|Skeleton Barrel|Ice Wizard|Rocket|Cannon Cart",
            "Evo Tesla|Mighty Miner|Evo Dart Goblin|Skeletons|Barbarian Barrel|Void|Miner|Ice Spirit"
        ]
        for (i,lineup) in opponents.enumerated() {
            plan = PushPlan()
            for card in lineup.components(separatedBy:"|") { plan.remember(card) }
            precondition(plan.expectSiege == (i == 0))
            precondition(plan.expectBait == [1,6].contains(i))
            precondition(plan.expectAir == [4,6].contains(i))
            precondition(plan.punishPump == [5,6].contains(i))
            precondition(!plan.variants.isEmpty && !plan.observed.contains("skeletons"))
            plan.solo = true
            plan.clearSince = now.addingTimeInterval(-4)
            if plan.punishPump { precondition(choice([pump,bow]).slot != 1) }
            if plan.expectAir { precondition(choice([tank,bow]).slot != 1) }
            if plan.expectBait {
                plan.observe(1 | (1<<16),kinds:[3,0],at:now)
                precondition(choice([barrel,bow],3).slot != 1)
            }
        }
        // Name handling is distinct from recognizing an arena sprite.
        let names = [
            "Ice Spirit|Electro Spirit|Fire Spirit|Heal Spirit|Skeletons",
            "Berserker|Bomber|Ice Golem|Bats|Goblins|Wall Breakers|Spear Goblins|Suspicious Bush|Barbarian Barrel|The Log|Goblin Curse|Giant Snowball|Rage|Zap",
            "Bandit|Dart Goblin|Archers|Ice Wizard|Elixir Golem|Firecracker|Fisherman|Little Prince|Goblin Gang|Royal Ghost|Minions|Guards|Mega Minion|Miner|Princess|Knight|Skeleton Army|Skeleton Barrel|Tombstone|Cannon|Earthquake|Clone|Goblin Barrel|Royal Delivery|Arrows|Vines|Tornado",
            "Baby Dragon|Dark Prince|Electro Wizard|Flying Machine|Golden Knight|Lumberjack|Inferno Dragon|Hunter|Battle Healer|Goblin Demolisher|Mighty Miner|Magic Archer|Mini P.E.K.K.A|Musketeer|Mother Witch|Night Witch|Furnace|Phoenix|Battle Ram|Minion Giant|Rune Giant|Hog Rider|Skeleton Dragons|Skeleton King|Valkyrie|Zappies|Bomb Tower|Goblin Drill|Goblin Hut|Goblin Cage|Mortar|Tesla|Fireball|Freeze|Poison",
            "Balloon|Barbarians|Archer Queen|Bowler|Goblinstein|Electro Dragon|Executioner|Witch|Cannon Cart|Goblin Machine|Royal Hogs|Minion Horde|Wizard|Monk|Prince|Rascals|Ram Rider|Giant|Ronin|Inferno Tower|Graveyard|Void",
            "Boss Bandit|Elite Barbarians|Spirit Empress|Goblin Giant|Royal Giant|Giant Skeleton|Sparky|Barbarian Hut|Elixir Collector|X-Bow|Lightning|Rocket",
            "Barbarian King|Electro Giant|Royal Recruits|Lava Hound|Mega Knight|P.E.K.K.A|Golem|Three Musketeers|Mirror"
        ].flatMap { $0.components(separatedBy:"|") }
        precondition(Set(names).count == 124)
        let teaching = PracticeDeck.cardGroups.flatMap { $0 }
        precondition(teaching.count == 123 && Set(teaching) == Set(names).subtracting(["Mirror"]))
        precondition(PracticeDeck.cardGroups[5].contains("Rocket") && PracticeDeck.cardGroups[7] == ["Golem"])
        for name in names {
            precondition(PushPlan.classify(name) != 0, "Missing role: " + name)
        }
        precondition(PushPlan.classify("Hero Barbarian Barrel") == PushPlan.spell)
        precondition(PushPlan.classify("Evo Witch") == PushPlan.witch)
        precondition(PushPlan.classify("Evo Skeletons") == PushPlan.evoSkeletons)
        precondition(PushPlan.classify("Evo Skeleton Army") == 3)
        precondition(PushPlan.classify("Skeleton Barrel") == 1)
        for lane in 0..<2 {
            plan = PushPlan()
            for pair in [[PushPlan.tesla,PushPlan.xbow],[PushPlan.xbow,PushPlan.tesla]] {
                precondition(plan.assess(pair,lane:lane) == PushPlan.xbow)
            }
            precondition(plan.assess([2,1,PushPlan.skeletons],lane:lane) == 1)
            precondition(plan.mixed[lane])
            precondition(plan.assess([PushPlan.skeletons,PushPlan.witch],lane:lane) == PushPlan.witch)
            precondition(!plan.mixed[lane])
        }
        for witchLane in 1...2 {
            let opposite = 3-witchLane
            plan = PushPlan()
            plan.weights = [:]
            plan.badgeCounts = [3,3]
            var kinds = [PushPlan.skeletons,PushPlan.skeletons]
            kinds[witchLane-1] = PushPlan.witch
            let skirmish = opposite | (opposite << 16) | (witchLane << 14)
            plan.observe(skirmish,kinds:kinds,at:now)
            let defenseHand: [PracticeCard?] = [electro,barrel,bow,tank]
            func defend(_ amount:Int) -> ArenaCue {
                let read = PracticeReading(features:[],hand:defenseHand,elixir:amount,tip:nil)
                let side = plan.defenseSide(plan.danger)
                return deck.cue(read,lanes:plan.danger,threat:plan.types[side-1],plan:plan)
            }
            precondition(defend(6) == .waiting)
            precondition(defend(7) == .waiting)
            plan.observe(skirmish | (opposite << 18),kinds:kinds,at:now)
            precondition(defend(6) == .waiting)
            plan.observe(opposite | (witchLane << 10),kinds:kinds,at:now.addingTimeInterval(0.3))
            let interceptWitch = defend(5)
            precondition(interceptWitch.slot == 1 && (interceptWitch.x < 0.5) == (witchLane == 1))
            plan = PushPlan()
            plan.badgeCounts = [3,3]
            plan.observe(3 | (3 << 16) | (opposite << 12),kinds:kinds,at:now)
            precondition(plan.defenseSide(3) == witchLane)
            let answer = choice([bow,electro,barrel,tank],PushPlan.witch)
            precondition(answer.slot == 2 && (answer.x < 0.5) == (witchLane == 1))
            plan.observe(3,kinds:[PushPlan.skeletons,PushPlan.skeletons],at:now.addingTimeInterval(0.4))
            precondition(plan.types[witchLane-1] == PushPlan.witch)
            kinds[witchLane-1] = 1
            plan.observe(3,kinds:kinds,at:now.addingTimeInterval(0.5))
            plan.observe(3,kinds:[0,0],at:now.addingTimeInterval(0.6))
            precondition(plan.types[witchLane-1] == 1)
            plan = PushPlan()
            plan.badgeCounts = [3,3]
            plan.observe(opposite | (opposite << 16),kinds:[7,7],at:now)
            precondition(choice([electro,barrel,bow],7) == .waiting)
            precondition(choice([electro,tank,pump],7) == .waiting)
            precondition(choice([electro,bow],0) == .waiting)
            for count in 1...3 {
                plan = PushPlan()
                plan.badgeCounts = [count,count]
                plan.track([520,520,-1,-1],at:now)
                plan.observe(opposite | (opposite << 12),kinds:[0,0],at:now)
                precondition(choice([barrel,bow,electro,spell]) == .waiting)
                plan.observe(opposite,kinds:[7,7],at:now)
                precondition(choice([barrel,bow,melee,spell],7) == .waiting)
                plan.observe(opposite,kinds:[9,9],at:now)
                precondition(choice([barrel,bow,melee,spell],9).slot == 1)
            }
            plan = PushPlan()
            plan.observe(opposite | (opposite << 16),kinds:[8,8],at:now)
            let siegeHand:[PracticeCard?] = [barrel,melee,tank,spell]
            for elixir in 0...10 {
                let view = PracticeReading(features:[],hand:siegeHand,elixir:elixir,tip:nil)
                let answer = deck.cue(view,lanes:opposite,threat:PushPlan.xbow,plan:plan)
                if elixir < 4 { precondition(answer == .waiting) }
                else { precondition(answer.slot == 2 && (answer.x < 0.5) == (opposite == 1)) }
            }
            precondition(choice([electro,rider,barrel,spell],8) == .waiting)
            precondition(choice([electro,tank,barrel,spell],8).slot == 2)
            plan.observe(opposite,kinds:[10,10],at:now.addingTimeInterval(0.3))
            precondition(plan.types[opposite-1] == PushPlan.xbow)
            // A skipped frame at low capture rates must not reopen the lane for a pump.
            plan.observe(0,kinds:[0,0],at:now.addingTimeInterval(1.3))
            precondition(plan.danger == opposite && choice(siegeHand,PushPlan.xbow).slot == 2)
            plan.observe(0,kinds:[0,0],at:now.addingTimeInterval(1.7))
            precondition(plan.danger == 0 && plan.types[opposite-1] == 0)
            plan = PushPlan()
            plan.played("Archers",lane:opposite,context:"defense-4")
            plan.observe(opposite,kinds:[8,8],at:now)
            precondition(choice(siegeHand,PushPlan.xbow).slot == 2)
            plan.played("Lumberjack",lane:opposite,context:"defense-8")
            plan.observe(opposite,kinds:[8,8],at:now.addingTimeInterval(1.9))
            precondition(choice(siegeHand,PushPlan.xbow) == .waiting)
            for name in ["Ice Spirit","Electro Spirit","Fire Spirit","Heal Spirit"] {
                plan = PushPlan()
                let spirit = PushPlan.classify(name)
                plan.badgeCounts = [1,1]
                plan.observe(opposite,kinds:[spirit,spirit],at:now)
                precondition(choice([barrel,electro,spell,melee],spirit) == .waiting)
                precondition(plan.assess([spirit,PushPlan.xbow],lane:opposite-1) == PushPlan.xbow)
            }
            plan = PushPlan()
            plan.barrelSide = opposite
            plan.impact = Date().addingTimeInterval(0.25)
            let roll = choice([tank,spell,barrel,electro])
            precondition(roll.answersBarrel(opposite) && !roll.answersBarrel(3-opposite))
            precondition(roll.slot == 3 && (roll.x < 0.5) == (opposite == 1) && roll.y > 0.68)
            plan.landingX = opposite == 1 ? 13 : 83
            plan.landingY = 144
            let deepRoll = choice([tank,spell,barrel,electro])
            precondition(deepRoll.y > roll.y && abs(deepRoll.x-0.5) > abs(roll.x-0.5))
            plan.landingY = 116
            precondition(choice([tank,spell,barrel,electro]).y < roll.y)
            plan.played(roll.name,lane:opposite,context:"defense-12")
            precondition(plan.towerRoll == 0)
            plan = PushPlan()
            plan.observe(opposite,kinds:[11,11],at:now)
            precondition(choice([pump,melee,tank,spell],11).slot == 2)
        }
        let ground = PracticeCard(name:"Spirit Empress",cost:3,role:1,feature:[])
        plan = PushPlan()
        plan.observe(0x2a6802,kinds:[0,PushPlan.witch],at:now)
        let actual = PracticeReading(features:[],hand:[bow,pump,ground,tank],elixir:3,tip:nil)
        let cover = deck.cue(actual,lanes:2,threat:PushPlan.witch,plan:plan)
        precondition(cover.name == "Archers" && cover.x > 0.5)
        precondition(choice([ground],1) == .waiting)
        print("PASS: mirrored Witch priority, ordinary Skeleton hold, Evo response, siege, tower roll, ground form and 3-elixir right defense")
        var charge = PushPlan()
        charge.observe(2,kinds:[0,1],at:now)
        for amount in 3...5 {
            let view = PracticeReading(features:[],hand:[barrel,electro,tank,pump],elixir:amount,tip:nil)
            let cue = deck.cue(view,lanes:2,threat:1,plan:charge)
            precondition(view.hand[1]?.id == electro.id)
            if amount < 5 {
                precondition(view.labels.contains("Electro Dragon (+\(5-amount))") && cue == .waiting)
            } else {
                precondition(cue.slot == 2 && cue.name == electro.name)
            }
        }
        print("PASS: dimmed hand keeps identity at 3 and 4, air response at 5")
        var orders = 0
        for a in eight.indices {
            for b in eight.indices where b != a {
                for c in eight.indices where c != a && c != b {
                    for d in eight.indices where d != a && d != b && d != c {
                        let slots = [eight[a],eight[b],eight[c],eight[d]]
                        var defense = PushPlan()
                        defense.weights = [:]
                        defense.observe(2,kinds:[0,1],at:now)
                        for amount in 0...10 {
                            let view = PracticeReading(features:[],hand:slots.map { Optional($0) },elixir:amount,tip:nil)
                            let move = deck.cue(view,lanes:2,threat:1,plan:defense)
                            if move.slot == 0 { continue }
                            let chosen = slots[move.slot-1]
                            precondition(chosen.cost <= amount && chosen.name == move.name)
                            precondition([bow.id,electro.id,spell.id].contains(chosen.id))
                        }
                        orders += 1
                    }
                }
            }
        }
        precondition(orders == 1680)
        print("PASS: all 1680 hand orders against air at 0 through 10 elixir")
        var checked = 0
        for bits in 0..<256 where bits.nonzeroBitCount == 4 {
            let four = eight.indices.filter { bits & (1 << $0) != 0 }.map { eight[$0] }
            for e in 9...10 {
                var fresh = PushPlan()
                for step in 0...6 {
                    let time = now.addingTimeInterval(-3 + Double(step)*0.45)
                    fresh.observe(0,kinds:[0,0],at:time)
                    fresh.meter(e,at:time)
                }
                let frame = PracticeReading(features:[],hand:four.map { Optional($0) },elixir:e,tip:nil)
                let move = deck.cue(frame,lanes:0,plan:fresh)
                precondition((1...4).contains(move.slot))
                precondition(move.name != "Tornado" && move.name != "Rocket")
                precondition((0.48...0.74).contains(move.y))
                checked += 1
            }
        }
        precondition(checked == 140)
        print("PASS: 70 quiet four-card hands at both nine and ten elixir")
        print("PASS: split, swarm, chain and elixir budget")
        print("PASS: Hog Rider reserve, mirror, approach and solo checks")
        print("PASS: early warning, air defense, split lanes and rear support")
    }

    static func main() throws {
        let presetURL = URL(fileURLWithPath:"Config/Arena/ArenaSamples.json")
        let samples = try JSONDecoder().decode([PracticeCard].self, from: Data(contentsOf:presetURL))
        precondition(samples.count == 8 && Set(samples.map(\.id)).count == 8)
        for card in samples {
            let forms = card.dimmedForms ?? []
            precondition(forms.count <= 4 && forms.allSatisfy { $0.count == 144 })
        }
        var saved = PracticeDeck()
        let dragon = samples.first { $0.name == "Electro Dragon" }!
        var stale = dragon
        stale.dimmedForms = Array(repeating: [UInt8](repeating: 42, count: 144), count: 4)
        var taught = stale
        taught.id = UUID()
        saved.cards = [stale, taught]
        let refreshed = saved.updatingPortraits(from: samples)
        precondition(refreshed.cards == [dragon, taught])
        precondition(refreshed.updatingPortraits(from: samples) == refreshed)
        print("PASS: full preset portrait refresh preserves taught samples")
        try checkBridgeTrace()
        try checkStalls()
        checkDefense()
        checkPortraitLearning()
        checkAlternateDecks()
        var cycle = MatchLifecycle()
        let intro = Date()
        cycle.start(at:intro)
        for idx in 1...3 {
            let stamp = intro.addingTimeInterval(Double(idx)*1.11)
            let ev = cycle.tick(now:stamp,stamp:stamp,code:1,ready:true,raised:true)
            precondition(ev == (idx == 1 ? .wait : (idx == 2 ? .begin : .play)))
        }
        cycle.start(at:intro)
        func introEvent(_ t:Double,_ code:Int32,_ ready:Bool) -> MatchLifecycle.Event {
            let time = intro.addingTimeInterval(t)
            return cycle.tick(now:time,stamp:time,code:code,ready:ready)
        }
        for t in 0..<20 { precondition(introEvent(Double(t),-1,false) == .wait) }
        precondition(introEvent(20.1,0,false) == .wait)
        precondition(introEvent(21,0,true) == .begin)
        precondition(introEvent(21,0,true) == .wait)
        precondition(introEvent(21.05,0,true) == .play)
        precondition(introEvent(21.1,0,true) == .play)
        precondition(introEvent(22,-1,false) == .wait)
        for t in 23...29 { precondition(introEvent(Double(t),-1,false) == .wait) }
        precondition(introEvent(30,0,true) == .play)
        precondition(introEvent(30.3,0,true) == .play)
        precondition(introEvent(30.4,0,true) == .play)
        precondition(introEvent(40,-1,false) == .wait)
        precondition(introEvent(41,0,true) == .play)
        precondition(introEvent(190,0,true) == .play)
        precondition(introEvent(191,-1,false) == .wait)
        precondition(introEvent(194,-1,false) == .checkResult)
        precondition(introEvent(194.2,2,true) == .wait)
        precondition(introEvent(194.3,0,true) == .wait)
        precondition(introEvent(194.4,0,true) == .begin)
        precondition(introEvent(194.5,0,true) == .play)
        precondition(introEvent(195,-1,false) == .wait)
        precondition(introEvent(198,-1,false) == .checkResult)
        precondition(introEvent(224,-1,false) == .stop)
        cycle.start(at:intro)
        precondition(introEvent(121,-1,false) == .stop)
        // A late queue can briefly reveal the 2v2 arena, then freeze.
        cycle.start(at:intro)
        precondition(introEvent(118,3,true) == .wait)
        precondition(introEvent(119,2,true) == .wait)
        precondition(introEvent(119.1,2,true) == .begin)
        precondition(cycle.tick(now:intro.addingTimeInterval(120.1),
                               stamp:intro.addingTimeInterval(119.1),code:2,ready:true) == .wait)
        precondition(introEvent(121,2,true) == .play)
        precondition(introEvent(121.2,2,true) == .play)
        precondition(introEvent(122,2,true) == .play)
        cycle.start(at:intro)
        precondition(introEvent(1,0,true) == .wait)
        precondition(introEvent(1.1,0,true) == .begin)
        for i in 2...10 {
            let t = Double(i)
            precondition(introEvent(t,-1,false) == .wait)
            precondition(introEvent(t+0.1,0,true) == .play)
            let old = intro.addingTimeInterval(t+0.1)
            precondition(cycle.tick(now:old.addingTimeInterval(0.5),stamp:old,code:0,ready:true) == .wait)
            precondition(cycle.phase == .live)
        }
        print("PASS: nine opening interruptions, no duplicate input or rearming")
        print("PASS: opening animation, duplicate frames, live recovery and results")
        checkTowers()
        for name in ["tap","type","launch","home","scroll","key","swipe","drag","unknown"] {
            precondition(!PracticeDeck.permits("computer." + name))
        }
        precondition(!PracticeDeck.permits(nil) && PracticeDeck.permits("computer.inspect"))
        var aim = PracticeAim()
        let pixels = CGSize(width:600,height:800)
        aim.record(CGPoint(x:0.005,y:0.005),target:.zero,pixels:pixels)
        aim.record(.zero,target:.zero,pixels:pixels)
        precondition(aim.count == 2 && aim.best == 0 && abs(aim.mean-2.5) < 0.001)
        var pacing = ScreenPacing()
        let now = Date()
        precondition(pacing.shouldRender(now,urgent:false))
        precondition(!pacing.shouldRender(now.addingTimeInterval(0.09),urgent:false))
        precondition(pacing.shouldRender(now.addingTimeInterval(0.09),urgent:false,fast:true))
        for _ in 0..<3 { pacing.rendered(duplicate:true) }
        precondition(!pacing.shouldRender(now.addingTimeInterval(0.25),urgent:false,fast:true))
        let note = SessionNote(.progress,"♦7 · test",practice:true)!
        precondition(note.preview.practiceTip && !note.needsAlert)
        precondition(!note.islandPreview(hidden:true).practiceTip)
        let legacy = try JSONDecoder().decode(SessionNote.self,from:Data(#"{"kind":"progress","text":"old"}"#.utf8))
        precondition(!legacy.practiceTip)
        let w = 720, h = 1560
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,nil,&buffer) == kCVReturnSuccess)
        let pixel = buffer!
        precondition(CVPixelBufferLockBaseAddress(pixel,[]) == kCVReturnSuccess)
        let stride = CVPixelBufferGetBytesPerRow(pixel)
        let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to:UInt8.self)
        memset(base,0,stride*h)
        var deck = PracticeDeck()
        for i in 0..<2 {
            let cx = Int(deck.points[i].x * Double(w))
            let cy = Int(deck.points[i].y * Double(h))
            for y in -55...55 {
                for x in -45...45 {
                    let offset = (cy+y)*stride + 4*(cx+x)
                    for c in 0...2 { base[offset+c] = ((i == 0 ? x : y) > 0) ? 210 : 40 }
                }
            }
        }
        for y in 1458...1474 {
            for x in 158..<684 {
                base[y*stride+4*x] = 200
                base[y*stride+4*x+2] = 220
            }
        }
        CVPixelBufferUnlockBaseAddress(pixel,[])
        let frame = PreparedScreen(buffer:pixel,duplicate:false)
        let before = deck.read(frame)!
        precondition(before.elixir == 10 && before.tip == nil)
        for i in 0..<2 {
            deck.cards.append(PracticeCard(name:"Sample \(i)",cost:3+i,role:1+i,feature:before.features[i]))
        }
        let after = deck.read(frame)!
        precondition(after.tip?.contains("Sample 0") == true)
        var highReserve = deck
        highReserve.reserve = 9
        precondition(highReserve.read(frame)?.tip?.contains("reserve of 7") == true)
        let encoded = try JSONEncoder().encode(deck)
        let restored = try JSONDecoder().decode(PracticeDeck.self,from:encoded)
        precondition(restored == deck)
        var coach = PracticeCoach()
        let id = UUID(), t = Date()
        precondition(coach.observe(frame,at:t.addingTimeInterval(-0.25),boundary:id,deck:deck) == nil)
        precondition(coach.observe(frame,at:t,boundary:id,deck:deck) == after.tip)
        print("PASS: practice mode, display privacy, frame timing and coaching")
    }
}
