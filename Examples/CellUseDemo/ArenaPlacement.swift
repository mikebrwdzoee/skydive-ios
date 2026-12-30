import Foundation
#if os(iOS)
import ActivityKit
#endif

extension ArenaCue {
    // The answer may be in a different slot from the lifted portrait.
    func answersBarrel(_ side:Int) -> Bool {
        guard side == (x < 0.5 ? 1 : 2) else { return false }
        switch PushPlan.baseName(name) {
        case "barbarian barrel": return location.hasSuffix("tower roll")
        case "tornado": return location == "Goblin Barrel pull"
        default: return false
        }
    }
}

extension PracticeDeck {
    func cue(_ reading:PracticeReading, lanes:Int, threat:Int32 = 0, anticipated:Int32 = 0, plan:PushPlan = PushPlan()) -> ArenaCue {
        guard reading.elixir >= 0 else { return .waiting }
        // The normal lane scan stops short of the King. Against a real
        // cluster, pull away from its flank, even with another push at the bridge.
        if plan.solo && plan.towers.kingSwarm != 0 {
            let side = plan.towers.kingSwarm
            for name in ["tornado","arrows","zap","giant snowball","valkyrie","baby dragon","electro dragon","archers","lumberjack","monk"] {
                guard let i = reading.hand.firstIndex(where:{ PushPlan.baseName($0?.name ?? "") == name }),
                      let card = reading.hand[i], card.cost <= reading.elixir else { continue }
                if plan.covered[side-1] > Date() && name != "tornado" { return .waiting }
                return ArenaCue(slot:i+1,name:card.name,x:(side == 1 ? 238.0 : 471.0)/709,
                                y:982.0/1536,location:"Clear King flank")
            }
            return .waiting
        }
        let roll = plan.towerRoll
        if roll != 0, let slot = reading.hand.firstIndex(where: { $0?.name.lowercased() == "barbarian barrel" }),
           let card = reading.hand[slot] {
            guard reading.elixir >= card.cost else { return .waiting }
            let (x,y) = plan.rollPosition
            return ArenaCue(slot:slot+1,name:card.name,x:x,y:y,location:roll == 1 ? "Left tower roll" : "Right tower roll")
        }
        if roll != 0 && plan.solo && plan.centeredThrow && !plan.towers.kingAtRisk,
           let slot = reading.hand.firstIndex(where:{ $0?.name.lowercased() == "tornado" }),
           let card = reading.hand[slot] {
            guard reading.elixir >= card.cost else { return .waiting }
            let x = roll == 1 ? 299.0 : 410.0
            let y = plan.towers.kingActive ? 920.0 : 1040.0
            return ArenaCue(slot:slot+1,name:card.name,x:x/709,y:y/1536,location:"Goblin Barrel pull")
        }
        let lanes = (lanes & 3) | plan.danger
        let defense = lanes != 0 || plan.lane != 0
        let finishUnderPressure = plan.solo && plan.towers.rocketFinish != 0 &&
            plan.towerRoll == 0 && plan.deep == 0 && plan.trackedHog == 0 && plan.lane == 0
        if plan.solo && plan.balloonLane != 0 && roll == 0 && !finishUnderPressure &&
            plan.trackedHog == 0 && plan.covered[plan.balloonLane-1] <= Date() {
            let left = plan.balloonLane == 1
            for name in ["electro dragon","archers","rocket","tornado"] {
                guard let slot = reading.hand.firstIndex(where:{ PushPlan.baseName($0?.name ?? "") == name }),
                      let card = reading.hand[slot], card.cost <= reading.elixir else { continue }
                if name == "rocket" {
                    return ArenaCue(slot:slot+1,name:card.name,x:plan.balloonAim.x,y:plan.balloonAim.y,
                                    location:"Rocket incoming Balloon")
                }
                if name == "tornado" {
                    guard plan.balloonAim.y >= 0.53 else { return .waiting }
                    return ArenaCue(slot:slot+1,name:card.name,x:left ? 0.38 : 0.62,y:0.49,location:"Pull Balloon inward")
                }
                return ArenaCue(slot:slot+1,name:card.name,x:left ? 0.35 : 0.65,y:0.57,location:"Intercept Balloon")
            }
        }
        // Let a healthy tower handle a lone rolling spell or small distraction.
        // Barrel landings and immediate King defense were handled above.
        if plan.solo && defense && !finishUnderPressure && roll == 0 &&
            plan.trackedHog == 0 && !plan.towers.critical && !plan.towers.kingAtRisk &&
            (lanes == 1 || lanes == 2) && !plan.towers.lostFriendly(lanes) &&
            plan.badgeCounts[lanes-1] <= 1 &&
            [PushPlan.spell,PushPlan.spirit,PushPlan.skeletons].contains(threat) {
            return .waiting
        }
        // Dec 29: Collector/Rocket/Tornado/Golem repeatedly locked all four
        // options. Pull the crossing while cycling to real cover. Never
        // assume the preview is already playable or spend Rocket on a swarm.
        if !finishUnderPressure && reading.elixir >= 3 {
            let crossing = plan.crossingToCover()
            if crossing != 0 {
                let i = crossing-1
                let left = crossing == 1
                let depth = plan.crossingDepth(crossing)
                let names = reading.hand.map { PushPlan.baseName($0?.name ?? "") }
                let next = PushPlan.baseName(plan.nextCard ?? "")
                let readyNext = (next == "archers" && reading.elixir >= 6) ||
                    (next == "electro dragon" && reading.elixir >= 8)
                let locked = Set(names) == Set(["rocket","tornado","elixir collector","golem"])
                if locked && (readyNext || depth >= 500 || plan.badgeCounts[i] >= 5 || reading.elixir >= 9),
                   let slot = names.firstIndex(of:"tornado"), let card = reading.hand[slot],
                   card.cost <= reading.elixir {
                    let x:Double = left ? 239 : 470
                    let y:Double = depth >= 580 ? 881 : (depth >= 530 ? 826 : 760)
                    return ArenaCue(slot:slot+1,name:card.name,x:x/709,y:y/1536,location:"Pull crossing and cycle")
                }
                let air = plan.types[i] == 1
                let hasBlocker = names.contains("monk") || names.contains("lumberjack")
                if air || (!hasBlocker && threat != 2 && plan.types[i] != 2 &&
                    (plan.badgeCounts[i] >= 4 || plan.types[i] == PushPlan.witch)) {
                    for name in ["electro dragon","archers"] {
                        guard let slot = names.firstIndex(of:name), let card = reading.hand[slot],
                              card.cost <= reading.elixir else { continue }
                        let x:Double = left ? 273 : 436
                        let y:Double = depth >= 570 ? 1040 : 939
                        return ArenaCue(slot:slot+1,name:card.name,x:x/709,y:y/1536,location:"Cover grouped crossing")
                    }
                }
            }
        }
        if defense && threat == PushPlan.iceGolem && !finishUnderPressure { return .waiting }
        // Only count a different, playable card as cover after spending.
        func airCover(after card:PracticeCard) -> Bool {
            reading.hand.contains { entry in
                guard let unit = entry, unit.id != card.id, unit.cost <= reading.elixir-card.cost else { return false }
                let name = unit.name.lowercased()
                return ["archers","electro dragon","musketeer","dragon rider"].contains(name) ||
                    (name == "spirit empress" && unit.cost >= 6)
            }
        }
        let witchOnly = plan.clearWitchShot && lanes & ~plan.danger & (3-plan.rocketLane) == 0 && plan.towers.rocketFinish == 0
        if plan.solo && (!defense || witchOnly || finishUnderPressure),
           defense || plan.passive == 0 || plan.towers.rocketFinish != 0, !plan.towers.kingAtRisk,
           let slot = reading.hand.firstIndex(where:{ $0?.name.lowercased() == "rocket" }),
           let card = reading.hand[slot], reading.elixir >= card.cost {
            let finish = plan.towers.rocketFinish
            let lane = finish == 0 ? plan.rocketLane : finish
            // Require two visual Witch hits. Her distant spawns across the
            // center line must not cancel a tower shot or authorize one alone.
            let witch = finish == 0 && plan.witchAtTower && (1...2).contains(lane)
            let otherClear = plan.far & (3 ^ lane) == 0 || (witch && plan.distantOnly(3-lane))
            let sparky = finish == 0 && plan.sparkyAtTower && (1...2).contains(lane)
            // Spend the last six only for a confirmed equal-cost target
            // on the tower defending an active same-lane Golem.
            let clearPath = sparky && plan.supporting && plan.frontLane == lane &&
                (5...18).contains(plan.frontAge) && plan.towers.exposed == 0 &&
                !plan.expectAir && !plan.expectSiege && !plan.expectBait
            let value = PushPlan.rocketValue(plan.towerTarget)
            let pump = finish == 0 ? plan.rearPump : nil
            let protected = plan.expectBait || plan.expectSiege || plan.towers.exposed != 0
            let isolatedWitch = witch && witchOnly && !protected && plan.far == 0 && !plan.expectAir
            let reserve = (clearPath || isolatedWitch) ? 0 : (protected ? 3 : (witch && witchOnly ? 1 : (value >= 5 ? 2 : 3)))
            if finish != 0 || (!plan.towers.critical && plan.towerRoll == 0 &&
                reading.elixir >= card.cost+reserve && plan.towers.visibleEnemy(lane) &&
                otherClear && (!plan.expectAir || airCover(after:card))) {
                if let pump {
                    // Bias toward the building while clipping the tower where possible.
                    let towerX = lane == 1 ? 150 : 559
                    let aimX = Double(pump.x + (towerX-pump.x)/3)
                    let aimY = Double(pump.y + min(47,(380-pump.y)/2))
                    return ArenaCue(slot:slot+1,name:card.name,x:aimX/709,y:aimY/1536,
                                    location:"Rocket rear Collector")
                }
                let x = (witch || sparky) ? (lane == 1 ? 197.0 : 512.0) : (lane == 3 ? 354.0 : (lane == 1 ? 150.0 : 559.0))
                let y = (witch || sparky) ? 419.0 : (lane == 3 ? 259.0 : (finish == 0 ? 402.0 : 383.0))
                return ArenaCue(slot:slot+1,name:card.name,x:x/709,y:y/1536,
                                location:finish == 0 ? "Rocket tower and support" : "Rocket low tower")
            }
        }
        if !defense && plan.passive != 0 {
            // Leave the lone Ice Golem to the tower. At the cap, split
            // cheap cover for either follow-up instead of committing Monk.
            if plan.solo && plan.stalledAtTen && reading.elixir == 10 && roll == 0 &&
                !plan.hasFront && !plan.towers.kingAtRisk && plan.towers.exposed == 0,
               let i = reading.hand.firstIndex(where: { $0?.name.lowercased() == "archers" }),
               let card = reading.hand[i], card.cost <= reading.elixir {
                return ArenaCue(slot:i+1,name:card.name,x:354.0/709,y:1130.0/1536,location:"Split Archers behind King")
            }
            return .waiting
        }
        if plan.solo && self.cards.count == 8 &&
            self.cards.contains(where: { !Self.tunedLineup.contains(PushPlan.baseName($0.name)) }) {
            let hogPull = defense && threat == 5 && reading.hand.contains(where: {
                $0?.name.lowercased() == "tornado" && reading.elixir >= 3
            }) && !plan.towers.kingAtRisk
            if !hogPull {
                return customCue(reading,lanes:lanes,threat:threat,anticipated:anticipated,plan:plan)
            }
        }
        // No opening Golems in eight demonstrations. Wait for a quiet board,
        // then build from the back. An actual incoming lane always wins.
        if plan.solo && !defense && plan.decisions.isEmpty && plan.quiet && plan.far == 0 &&
            plan.towerRoll == 0 && !plan.hasFront && !plan.towers.kingAtRisk &&
            plan.towers.exposed == 0 && !plan.counter && reading.elixir >= 8 &&
            !reading.hand.contains(where: { $0?.name.lowercased() == "elixir collector" }),
            reading.hand.compactMap({ $0 }).count == 4,
           let start = plan.startTime, (0...22).contains(-start.timeIntervalSinceNow) {
            for name in ["archers","monk","electro dragon","lumberjack"] {
                guard let slot = reading.hand.firstIndex(where:{ $0?.name.lowercased() == name }),
                      let card = reading.hand[slot], card.cost + 3 <= reading.elixir else { continue }
                let x:Double = plan.towers.pressure == 1 ? 170 : 539
                return ArenaCue(slot:slot+1,name:card.name,x:x/709,y:1100.0/1536,location:"Rear opening")
            }
        }
        // Escort a confirmed rear Golem before it outruns support. The
        // inner offset leaves the defender in reach of the exposed lane.
        if plan.solo && !defense && plan.supporting && plan.supportCount == 0 &&
            (6...16).contains(plan.frontAge) && plan.towerRoll == 0 &&
            !plan.towers.kingAtRisk && (1...2).contains(plan.frontLane) &&
            plan.far & (3-plan.frontLane) == 0 && (anticipated == 0 || reading.elixir == 10) &&
            reading.hand.contains(where: { $0?.name.lowercased() == "tornado" }),
           let i = reading.hand.firstIndex(where: { $0?.name.lowercased() == "electro dragon" }),
           let card = reading.hand[i], reading.elixir >= card.cost + 3 {
            let left = plan.frontLane == 1
            let y: Double = plan.frontAge < 9 ? 1020 : (plan.frontAge < 13 ? 925 : 823)
            return ArenaCue(slot:i+1,name:card.name,x:(left ? 235.0 : 474.0)/709,y:y/1536,
                            location:left ? "Left Golem escort" : "Right Golem escort")
        }
        // After a ranged escort has been confirmed, let the fast melee
        // catch up only while that escort is recent and the bank can recover.
        if plan.solo && !defense && plan.supporting && plan.supportCount == 1 &&
            plan.towerRoll == 0 && plan.far == 0 && plan.quiet && (1...2).contains(plan.frontLane) &&
            (9...19).contains(plan.frontAge) && plan.electroUntil[plan.frontLane-1] > Date() &&
            !plan.towers.critical && plan.towers.exposed == 0 && !plan.expectSiege &&
            !plan.expectAir && anticipated != 1,
           let i = reading.hand.firstIndex(where: { $0?.name.lowercased() == "lumberjack" }),
           let unit = reading.hand[i], reading.elixir >= unit.cost + (plan.expectBait ? 3 : (plan.late ? 2 : 4)) {
            let x: Double = plan.frontLane == 1 ? 174 : 535
            return ArenaCue(slot:i+1,name:unit.name,x:x/709,y:(plan.frontAge < 13 ? 946.0 : 812.0)/1536,
                            location:"Lumberjack behind escort")
        }
        // Reserve elixir while a distant unit is still on the opponent's side.
        let capped = plan.nearCap && reading.elixir >= 9
        if !defense && plan.far != 0 && !capped { return .waiting }
        let side = defense ? plan.defenseSide(lanes & 3) :
            (plan.hasFront ? plan.frontLane : plan.towers.pressure)
        let follow = !defense && plan.hasFront
        let focus = defense ? 1 : (reading.elixir >= 8 ? 2 : intent)
        let cards = reading.hand
        let hog = defense && threat == 5 && plan.solo && lanes & side != 0
        if hog && !plan.towers.kingAtRisk && roll == 0,
           let i = cards.firstIndex(where: { $0?.name.lowercased() == "tornado" }),
           let card = cards[i], reading.elixir >= card.cost {
            // Preselect during the crossing. PracticeTaps waits for a
            // separate, current rider sighting before releasing the spell.
            if plan.preparingPull & side != 0 || (plan.towerApproach & plan.freshHog & side != 0) {
                let right = side == 2
                let lane = right ? "Right" : "Left"
                let wide = plan.outside & side != 0 && !plan.towers.kingActive
                let x: Double = wide ? (right ? 410 : 299) : (right ? 373 : 336)
                let y: Double = plan.towers.kingActive ? 860 : (wide ? 1010 : 920)
                let label = plan.towers.kingActive ? " pull to active King" : (wide ? " outside King pull" : " King pull")
                return ArenaCue(slot:i+1,name:card.name,x:x/709,y:y/1536,location:lane + label)
            }
            if plan.deep & side == 0 { return .waiting }
        }
        if defense && plan.covered[side-1] > Date() { return .waiting }
        // Bridge pulls in the Balloon and bridge-spam recordings. Require
        // a visible crossing, not just a remembered threat. Preserve Hog timing.
        if plan.solo && defense && plan.close & side != 0 && plan.deep & side == 0 &&
            plan.towerRoll == 0 && plan.trackedHog == 0 && !plan.expectBait &&
            (threat == 1 || (threat == 2 && plan.badgeCounts[side-1] >= 2)) &&
            !cards.contains(where: { entry in
                guard let unit = entry, unit.cost <= reading.elixir else { return false }
                let n = unit.name.lowercased()
                return n == "archers" || n == "electro dragon" ||
                    (threat == 2 && (n == "monk" || n == "lumberjack"))
            }),
           let i = cards.firstIndex(where: { $0?.name.lowercased() == "tornado" }),
           let pull = cards[i], pull.cost <= reading.elixir {
            return ArenaCue(slot:i+1,name:pull.name,x:side == 1 ? 0.316 : 0.684,
                            y:0.49,location:"Pull crossing back")
        }
        // A deep attacker behind a fallen Princess Tower is already past
        // bridge intercepts. Block the path to King or shoot from inside it.
        if plan.solo && defense && plan.towers.lostFriendly(side) &&
            plan.deep & side != 0 && plan.close & side != 0 && roll == 0 &&
            !plan.ignoreContact(side-1) && !hog {
            let options = threat == 1 || threat == 0 || threat == PushPlan.witch ?
                ["electro dragon","archers"] : ["monk","lumberjack","electro dragon","archers"]
            for name in options {
                guard let slot = cards.firstIndex(where:{ $0?.name.lowercased() == name }),
                      let unit = cards[slot], unit.cost <= reading.elixir else { continue }
                let ranged = name == "electro dragon" || name == "archers"
                let offset:Double = ranged ? 59 : 103
                return ArenaCue(slot:slot+1,name:unit.name,x:(354 + (side == 1 ? -offset : offset))/709,
                                y:(ranged ? 1060.0 : 984.0)/1536,location:"Guard exposed King flank")
            }
        }
        // Replay 22-47-27, 130–138s. Six or more badges crossed while
        // the hand held Monk, Collector, Rocket and Golem. A skeleton
        // label describes only one unit. Don't wait for the tank label.
        if plan.solo && defense && roll == 0 && reading.elixir >= 9 &&
            plan.close & side != 0 && plan.badgeCounts[side-1] >= 5 &&
            (plan.crossingPair & side != 0 || plan.advancing & side != 0 || plan.deep & side != 0) &&
            threat != 1 && !hog && plan.trackedHog == 0 &&
            !cards.contains(where: { ["tornado","electro dragon","archers"].contains(PushPlan.baseName($0?.name ?? "")) }),
           let slot = cards.firstIndex(where: { PushPlan.baseName($0?.name ?? "") == "monk" }),
           let unit = cards[slot], unit.cost <= reading.elixir {
            // Meet the wave just inside the bridge, then step back with it.
            let y = plan.deep & side != 0 ? 856.0 : 780.0
            return ArenaCue(slot:slot+1,name:unit.name,x:(side == 1 ? 196.0 : 513.0)/709,
                            y:y/1536,location:"Intercept crowded bridge")
        }
        // A moving pair can lose both health bars under the deployment
        // overlay. Require sustained travel before covering the lane.
        if plan.solo && defense && threat == 0 && reading.elixir == 10 && plan.nearCap &&
            plan.close & side != 0 && plan.crossingPair & side != 0 && roll == 0 {
            for name in ["archers","electro dragon","monk","lumberjack"] {
                guard let slot = cards.firstIndex(where:{ $0?.name.lowercased() == name }),
                      let card = cards[slot], reading.elixir >= card.cost else { continue }
                let ranged = name == "archers" || name == "electro dragon"
                return ArenaCue(slot:slot+1,name:card.name,x:(side == 1 ? 250.0 : 459.0)/709,
                                y:(ranged ? 948.0 : 826.0)/1536,location:"Cover crossing pair")
            }
        }
        if hog && plan.trackedHog & side != 0 && roll == 0 {
            // A building-targeting runner needs early ground damage.
            // A flying stun alone lets it walk straight to the tower.
            for name in ["lumberjack","archers","monk","electro dragon"] {
                guard let i = cards.firstIndex(where: { $0?.name.lowercased() == name }),
                      let card = cards[i], card.cost <= reading.elixir else { continue }
                let ranged = name == "archers" || name == "electro dragon"
                let x: Double = side == 1 ? (ranged ? 252 : 170) : (ranged ? 457 : 539)
                let y: Double = ranged ? 922 : (plan.close & side == 0 ? 861 : 819)
                return ArenaCue(slot:i+1,name:card.name,x:x/709,y:y/1536,
                                location:side == 1 ? "Left interception" : "Right interception")
            }
        }
        // A confirmed defensive play gives a short estimate of friendly
        // presence. Cancel on either lane and keep a response in reserve.
        if plan.solo && !defense && plan.counter && !plan.supporting &&
            plan.quiet && plan.far == 0 && plan.towerRoll == 0 &&
            !plan.towers.kingAtRisk && !plan.towers.critical &&
            (1...2).contains(plan.lastLane) {
            let ranged = ["archers","electro dragon"].contains(plan.defender)
            let melee = ["monk","lumberjack"].contains(plan.defender)
            let lane = plan.lastLane
            if (ranged || melee) && plan.covered[lane-1] <= Date() {
                let options = ranged ? ["monk","lumberjack"] : ["archers","electro dragon"]
                let reserve = plan.expectAir || anticipated == 1 ? 5 : (anticipated == 2 ? 4 : 3)
                for option in options {
                    guard let i = cards.firstIndex(where: { $0?.name.lowercased() == option }),
                          let unit = cards[i], reading.elixir >= unit.cost + reserve,
                          !plan.expectAir || airCover(after:unit) else { continue }
                    let x: Double = lane == 1 ? 167 : 542
                    return ArenaCue(slot:i+1,name:unit.name,x:x/709,y:(ranged ? 770.0 : 845.0)/1536,
                                    location:lane == 1 ? "Left counterattack" : "Right counterattack")
                }
                if reading.elixir < 9 { return .waiting }
            }
        }
        // A live crossing overrides a queued rear push even when the hand
        // changes. Require a substantial contact, never a lone small badge.
        if defense && plan.solo && plan.towerRoll == 0 &&
            (reading.elixir == 10 || (reading.elixir >= 3 && plan.deep & side != 0 &&
                (plan.rushing & side != 0 || plan.advancing & side != 0 || plan.badgeCounts[side-1] >= 4))) &&
            plan.close & side != 0 && !plan.ignoreContact(side-1) &&
            (plan.deep & side != 0 || plan.groups & side != 0 || plan.advancing & side != 0) &&
            (plan.health[side-1] > 24 || plan.badgeCounts[side-1] >= 4) &&
            [0,2,PushPlan.witch,PushPlan.ranged,PushPlan.goblins].contains(threat) {
            let left = side == 1
            let splitPressure = lanes == 3 && plan.covered[2-side] <= Date()
            let blockers = splitPressure && reading.elixir < 8 ?
                ["archers","lumberjack","monk","electro dragon"] :
                ["monk","lumberjack","archers","electro dragon"]
            for name in blockers {
                guard let i = cards.firstIndex(where: { $0?.name.lowercased() == name }),
                      let unit = cards[i], unit.cost <= reading.elixir else { continue }
                let ranged = name == "archers" || name == "electro dragon"
                let x: Double = left ? (ranged ? 290 : 230) : (ranged ? 419 : 479)
                return ArenaCue(slot:i+1,name:unit.name,x:x/709,y:(ranged && plan.deep & side == 0 ? 928.0 : 830.0)/1536,
                                location:left ? "Left interception" : "Right interception")
            }
            if plan.stalledAtTen && cards.count == 4 &&
                cards.allSatisfy({ ["rocket","elixir collector","golem","tornado"].contains($0?.name.lowercased() ?? "") }),
               let i = cards.firstIndex(where: { $0?.name.lowercased() == "tornado" }), let unit = cards[i] {
                return ArenaCue(slot:i+1,name:unit.name,x:(left ? 261.0 : 448.0)/709,
                                y:846.0/1536,location:"Pull pressure inward")
            }
        }
        // Both stalled replays showed the same hand. The usual rules can
        // veto the tank, the investment and both spells at the same time.
        if plan.solo && plan.stalledAtTen && reading.elixir == 10 && plan.towerRoll == 0 &&
            plan.lane == 0 && cards.count == 4 &&
            cards.contains(where: { $0?.name.lowercased() == "golem" }) &&
            cards.allSatisfy({ ["golem","elixir collector","rocket","tornado","lumberjack"].contains($0?.name.lowercased() ?? "") }) {
            if !defense && !plan.towers.kingAtRisk && !plan.hasFront && !plan.expectSiege,
               let i = cards.firstIndex(where: { $0?.name.lowercased() == "golem" }),
               let unit = cards[i], unit.cost <= reading.elixir {
                let right = plan.towers.pressure == 2
                let same = plan.pumpLane == plan.towers.pressure && plan.pumpUntil > Date()
                let x: Double = right ? (same ? 466 : 539) : (same ? 243 : 170)
                return ArenaCue(slot:i+1,name:unit.name,x:x/709,y:1112.0/1536,location:right ? "Right rear push" : "Left rear push")
            }
            if defense && !cards.contains(where: { $0?.name.lowercased() == "lumberjack" }) && plan.close & side != 0 && !plan.ignoreContact(side-1) &&
                (plan.deep & side != 0 || plan.groups & side != 0) &&
                (threat != 0 || plan.health[side-1] > 24 || plan.badgeCounts[side-1] >= 4) &&
                ![PushPlan.spirit,PushPlan.xbow,5].contains(threat),
               let i = cards.firstIndex(where: { $0?.name.lowercased() == "tornado" }), let unit = cards[i] {
                return ArenaCue(slot:i+1,name:unit.name,x:(side == 1 ? 261.0 : 448.0)/709,
                                y:846.0/1536,location:"Pull pressure inward")
            }
        }
        let behind = plan.hasFront && side == plan.frontLane
        let earlyTank = behind && plan.supporting && plan.frontAge < 5.5
        if follow && (earlyTank || plan.frontAge < 1.6) { return .waiting }
        let crowd = plan.groups & side != 0 || (defense && plan.mixed[side-1])
        let summoner = defense && threat == PushPlan.witch
        if defense && (threat == PushPlan.skeletons || threat == PushPlan.tesla ||
            (plan.lane == 0 && threat == 0 && plan.ignoreContact(side-1))) { return .waiting }
        if defense && [PushPlan.spell,PushPlan.building,PushPlan.collector].contains(threat) { return .waiting }
        if defense && threat == PushPlan.spirit && plan.badgeCounts[side-1] <= 1 { return .waiting }
        let siege = defense && threat == PushPlan.xbow
        // A ground blocker is cheaper before lock. With no quick blocker,
        // target only the verified offensive building, never a guessed lane.
        if siege, let aim = plan.siegeAim(side),
           let slot = cards.firstIndex(where:{ $0?.name.lowercased() == "rocket" }),
           let card = cards[slot], reading.elixir >= card.cost,
           !cards.contains(where:{ ["monk","lumberjack","knight","valkyrie","mini p.e.k.k.a"].contains($0?.name.lowercased() ?? "") }),
           (!plan.expectBait || reading.elixir >= card.cost + 3) {
            return ArenaCue(slot:slot+1,name:card.name,x:aim.x,y:aim.y,location:"Rocket bridge X-Bow")
        }
        // Interpose a body in front of the tower before stacking ranged support.
        // Do not infer a charge from one unlabeled badge or a skeleton trio.
        let mass = defense && plan.badgeCounts[side-1] >= 4 && plan.close & side != 0
        let groundPush = defense && (threat == 2 || (threat == 0 && mass))
        if plan.solo && groundPush && (plan.rushing & side != 0 || crowd || plan.electroUntil[side-1] > Date()) {
            for blocker in ["monk","lumberjack","archers"] {
                guard let i = cards.firstIndex(where: { $0?.name.lowercased() == blocker }),
                      let unit = cards[i], unit.cost <= reading.elixir else { continue }
                return ArenaCue(slot:i+1,name:unit.name,x:(side == 1 ? 211.0 : 498.0)/709,
                                y:(plan.deep & side != 0 ? 856.0 : 798.0)/1536,location:"Ground intercept")
            }
        }
        let evolvedBones = defense && threat == PushPlan.evoSkeletons
        let weak = defense && side > 0 && !crowd && (1...24).contains(plan.health[side-1])
        let sustained = plan.solo && defense && plan.close & side != 0 && plan.advancing & side != 0
        let charging = defense && plan.rushing & side != 0
        let nearby = plan.close & side != 0
        let urgent = plan.deep & side != 0
        let oppositeNeedsCover = lanes == 3 && plan.covered[2-side] <= Date()
        let chain = defense && crowd && nearby && plan.electroUntil[side-1] > Date()
        let canSplit = oppositeNeedsCover && plan.solo && plan.close == 0 && !plan.hasFront
        // Preserve a cheap answer in the opposite lane when we have a choice.
        let baitReserve = cards.contains { $0?.name.lowercased() == "barbarian barrel" } ? 2 : 3
        let cheapCover = cards.contains { $0?.name.lowercased() == "archers" && reading.elixir >= 3 }
        if !defense && !follow && !plan.quiet && !capped && plan.startTime != nil { return .waiting }
        // After a Collector, keep the ninth pip for a supported rear push
        // while the meter settles. Don't cycle the only available escort.
        if plan.solo && !defense && !follow && plan.quiet && !plan.counter &&
            plan.pumpUntil > Date() && !capped && reading.elixir == 9 &&
            !plan.towers.critical && !plan.towers.behind && plan.towers.exposed == 0 &&
            !plan.expectSiege && !plan.expectAir && !plan.expectBait && anticipated == 0 &&
            cards.contains(where: { $0?.name.lowercased() == "golem" }) &&
            cards.contains(where: { ["archers","electro dragon"].contains($0?.name.lowercased() ?? "") }) {
            return .waiting
        }
        if !defense && !follow && intent == 2 {
            // Build a reserve before starting a push. Don't spend the eighth pip on a lone support.
            if reading.elixir < 8 { return .waiting }
            if reading.elixir == 8 && anticipated == 0 &&
                cards.contains(where: { $0?.name.lowercased() == "golem" }) { return .waiting }
        }
        var index = -1
        var best: Int32 = -1
        for (i,entry) in cards.enumerated() {
            guard let candidate = entry else { continue }
            let n = candidate.name.lowercased()
            if candidate.cost > reading.elixir { continue }
            if siege {
                // Ground units can take the initial lock. Prefer the fast
                // attacker with a Tesla in front, then ground Empress or tank.
                let score:Int32
                switch n {
                case "monk": score = reading.elixir >= 6 ? 115 : 101
                case "lumberjack": score = 110
                case "spirit empress" where candidate.cost == 3: score = 105
                case "knight", "mini p.e.k.k.a", "valkyrie": score = 100
                case "golem", "giant": score = 95
                case "archers": score = 80
                default: continue
                }
                if score > best { best = score; index = i }
                continue
            }
            if defense && threat == 0 && ((n == "electro dragon" && !mass && !sustained && !(charging && plan.health[side-1] > 24)) || n == "barbarian barrel" || n == "tornado") { continue }
            if defense && threat == PushPlan.ranged && (n == "barbarian barrel" || n == "tornado") { continue }
            if n == "tornado" || n == "barbarian barrel" {
                guard defense && nearby else { continue }
                if n == "tornado" && threat == 5 { continue }
                if n == "barbarian barrel" {
                    guard plan.barrelCooldown <= Date(), evolvedBones ||
                        ((threat == 3 || threat == PushPlan.goblins) && crowd && !plan.expectBait) else { continue }
                }
                let tornado = n == "tornado"
                if tornado && plan.expectBait && !urgent && !chain && threat != 1 { continue }
                if tornado && !urgent && !crowd && threat != 1 { continue }
                let score: Int32
                if tornado { score = chain && !oppositeNeedsCover && plan.badgeCounts[side-1] >= 3 && !plan.expectBait && threat != 2 ? 142 : (chain && !oppositeNeedsCover ? 121 : (urgent && crowd ? 92 : 52)) }
                else { score = evolvedBones ? 165 : 118 }
                if score > best { best = score; index = i }
                continue
            }
            if ["tornado","barrel","fireball","rocket","arrows","poison","zap","log","freeze","lightning"].contains(where:{n.contains($0)}) { continue }
            let kind:Int32
            if n.contains("collector") || n.contains("pump") { kind = 5 }
            else if n.contains("golem") || n.contains("giant") { kind = 4 }
            else if n.contains("electro") { kind = 3 }
            else if n.contains("archer") || n.contains("dragon") || n.contains("musketeer") || (n == "spirit empress" && candidate.cost >= 6) { kind = 2 }
            else if n == "spirit empress" { kind = 1 }
            else if n == "monk" || n.contains("lumber") || n.contains("knight") { kind = 1 }
            else { kind = 0 }
            if defense {
                // Unidentified attacks get a unit capable of targeting air as well as ground.
                guard (1...3).contains(kind) else { continue }
                if kind == 1 && (threat == 1 || (threat == 0 && !urgent && plan.lane == 0) || (!nearby && plan.lane == 0)) { continue }
                let value: Int32
                if kind == 1 { value = threat == 2 || threat == 4 || threat == 5 ? 100 : 34 }
                else if kind == 3 { value = crowd || threat == 2 || threat == 3 ? 108 : 85 }
                else if n.contains("archer") { value = 95 }
                else { value = 78 }
                var tactical = value
                if n == "monk" && reading.elixir >= 6 && (threat == PushPlan.ranged || summoner) { tactical = 155 }
                if threat == PushPlan.ranged && nearby && n == "lumberjack" { tactical = 150 }
                if plan.evolved & (1 << i) != 0 && (kind == 2 || kind == 3) && !weak { tactical += 12 }
                if weak && n.contains("archer") { tactical = 129 }
                if !weak && (charging || threat == 2) && kind == 3 { tactical = 126 }
                if n.contains("archer") && canSplit && !summoner { tactical = 122 }
                if summoner && kind == 3 && plan.electroUntil[side-1] <= Date() { tactical = 165 }
                if oppositeNeedsCover && !urgent && cheapCover && candidate.cost > 3 && reading.elixir-candidate.cost < 3 {
                    tactical -= 25
                }
                // Keep the six-elixir flying form for an isolated tank when
                // there is enough left to react in the other lane.
                if (n == "dragon rider" || n == "spirit empress") && threat == 2 && !crowd &&
                   !oppositeNeedsCover && reading.elixir >= 9 { tactical = 115 }
                let learned = plan.bonus(n,true,threat)
                let adjusted = tactical + max(-4,min(4,learned)) + plan.playPreference(n,defending:true,crowd:crowd)
                if adjusted > best { best = adjusted; index = i }
                continue
            }
            // Spend on rear support while distant badges persist. A tank
            // still needs a clear lane and no immediate defensive duty.
            if plan.far != 0 && (kind >= 4 || candidate.cost > 5) { continue }
            if kind >= 4 && plan.towers.kingAtRisk { continue }
            if kind == 5 && plan.punishPump { continue }
            // Keep an affordable answer for a repeat threat on the other side.
            // A delayed Golem is still viable after the enemy commits.
            // Do not spend the last affordable ground response on a rear tank
            // or a pump against a known siege deck.
            if plan.expectSiege && kind >= 4 {
                let remaining = reading.elixir - candidate.cost
                guard cards.contains(where: { other in
                    guard let other, other.id != candidate.id, other.cost <= remaining else { return false }
                    let name = other.name.lowercased()
                    return ["monk","lumberjack","archers","knight","valkyrie","mini p.e.k.k.a"].contains(name) ||
                        (name == "spirit empress" && other.cost == 3)
                }) else { continue }
            }
            // In double elixir a full bank can recover the missing pip
            // while the Barrel travels. Never rely on an unseen next card.
            let rebuild = kind == 4 && plan.late && reading.elixir == 10 && plan.quiet &&
                !plan.towers.critical && !plan.towers.behind && !plan.towers.kingAtRisk &&
                cards.contains { $0?.name.lowercased() == "tornado" }
            if plan.expectBait && reading.elixir - candidate.cost < baitReserve && !rebuild { continue }
            if kind == 5 {
                // Don't invest with just a spell, a melee unit or a tank left.
                guard plan.quiet && !plan.towers.behind && !follow && airCover(after:candidate) else { continue }
                if plan.solo && (plan.towers.exposed != 0 || plan.counter || plan.late) { continue }
            }
            if plan.expectAir {
                let mustHold = plan.towers.critical || plan.towers.behind
                if kind == 4 && (!rebuild || mustHold ||
                    !cards.contains(where:{ $0?.name.lowercased() == "archers" })) { continue }
                if (kind == 2 || kind == 3) && !airCover(after:candidate) &&
                    (mustHold || (!plan.late && !plan.counter && !capped)) { continue }
            }
            // Don't empty the bank on a tank when all three known
            // follow-ups are spells or economy. Keep unknown draws neutral.
            if plan.solo && n == "golem" && reading.elixir < 10 && cards.count == 4 && cards.allSatisfy({
                ["golem","rocket","tornado","elixir collector"].contains($0?.name.lowercased() ?? "")
            }) && plan.nextCard == nil && !plan.late { continue }
            // With a damaged tower, protect the lane before spending eight
            // elixir on a slow opening. Keep late comeback pushes available.
            if kind == 4 && plan.towers.exposed != 0 && !plan.late &&
                cards.contains(where: { ["archers","electro dragon"].contains($0?.name.lowercased() ?? "") }) { continue }
            if kind == 4 && !(capped && plan.quiet) && (reading.elixir < 10 || plan.counter) { continue }
            // A quiet early bank takes priority over an unbacked opening Golem.
            if kind == 5 && plan.solo && plan.towers.canPump && plan.quiet && !follow &&
                !plan.late && !plan.towers.behind && plan.pumpUntil <= Date() &&
                reading.elixir >= (anticipated == 0 ? 9 : 10) && !plan.counter {
                index = i
                break
            }
            if kind == 5 && (plan.late || reading.elixir < 9 || plan.counter) { continue }
            if kind == 5 && (plan.pumpUntil > Date() || !plan.towers.canPump || (plan.towers.behind && reading.elixir < 9)) { continue }
            if follow && kind >= 4 { continue }
            // Let the Golem get ahead of the fast melee escort. Defense
            // already took precedence above, including the opposite lane.
            if follow && plan.supporting && plan.frontAge < 9 && n == "lumberjack" { continue }
            if follow && reading.elixir < 9 {
                let safe = plan.quiet && plan.far == 0 && anticipated == 0 && plan.towers.exposed == 0
                let buffer = safe && plan.supporting ? (plan.late ? 1 : 2) : max(3,reserve)
                if candidate.cost + buffer > reading.elixir { continue }
            }
            let reinforce = follow && (kind < 4 || reading.elixir < 9)
            var score = royale_priority(Int32(candidate.cost),Int32(candidate.role),kind,Int32(reading.elixir),
                                        Int32(reserve),Int32(focus),reinforce ? 1 : 0,0,anticipated)
            guard score >= 0 else { continue }
            score += plan.bonus(n,defense,threat) + plan.playPreference(n,defending:false,crowd:false)

            if kind == 5 && !plan.late && !plan.towers.behind && anticipated == 0 { score += 30 }
            if kind == 4 && plan.late { score += 20 }
            if follow && (kind==2 || kind==3) { score += 20 }
            if follow && plan.evolved & (1 << i) != 0 && (kind == 2 || kind == 3) { score += 10 }
            if !follow && plan.quiet && plan.nextCard?.lowercased() == "golem" &&
               n == "archers" && reading.elixir >= 9 && plan.pumpUntil > Date() { score += 30 }
            if plan.supporting && follow {
                if plan.supportCount == 0 && kind == 3 { score += 24 }
                if plan.supportCount == 0 && (n == "dragon rider" || (n == "spirit empress" && candidate.cost >= 6)) { score += 27 }
                if plan.supportCount > 0 && kind == 1 && plan.frontAge >= 9 { score += 42 }
                // After the ranged escort, send the fast melee unit late enough
                // to catch the tank at the river. Leave defense scoring alone.
                if plan.supportCount == 1 && n == "lumberjack" && plan.frontAge >= 9 &&
                    plan.electroUntil[side-1] > plan.frontSince.addingTimeInterval(6) { score += 18 }
                if plan.supportCount >= 2 && n == "archers" { score += 52 }
            }
            if plan.counter && !defense && kind == 1 { score += 26 }
            if !follow && kind == 1 { score -= 8 }
            if kind==4 && reading.elixir >= 9 && anticipated==0 && cards.contains(where:{ $0?.role == 1 }) { score += 12 }
            if kind==5 && (anticipated != 0 || plan.towers.behind) { score -= 20 }
            if plan.towers.behind && !defense && kind == 4 && reading.elixir >= 9 { score += 10 }
            score = max(score,0)
            if score > best { best = score; index = i }
        }
        guard cards.indices.contains(index), let card = cards[index] else { return .waiting }
        let name = card.name.lowercased()
        let right = side != 1
        let lane = right ? "Right" : "Left"
        let clearOfPump = plan.pumpLane == side && plan.pumpUntil > Date()
        let rearX:Double = clearOfPump ? (right ? 466 : 243) : (right ? 539 : 170)
        let point: (Double,Double,String)

        if siege {
            point = (right ? 551 : 158,name == "archers" ? 859 : 774,lane + " ground response to X-Bow")
        } else if summoner && name == "electro dragon" {
            point = (right ? 487 : 222,nearby ? 850 : 986,lane + " stun Witch and spawns")
        } else if name == "spirit empress" && card.cost == 3 && defense {
            point = (right ? 518 : 191,849,lane + " ground intercept")
        } else if (name == "archers" || name == "electro dragon") && !defense && !follow && plan.towers.exposed != 0 {
            point = (plan.towers.exposed == 1 ? 225 : 484,1060,"Guard weaker lane")
        } else if name == "archers" && !defense && !follow && plan.quiet && plan.solo &&
            plan.towers.balancedTargets && plan.towers.exposed == 0 && plan.far == 0 {
            point = (354,1130,"Split Archers behind King")
        } else if name == "archers" && canSplit && !summoner {
            point = (right ? 361 : 348,970,"Split Archers in front of King")
        } else if name == "tornado" && chain {
            point = (right ? 453 : 256,urgent ? 846 : 754,lane + " group for Electro Dragon")
        } else if name == "tornado" {
            point = (right ? 448 : 261,urgent ? 875 : 766,lane + " pull toward center")
        } else if name == "barbarian barrel" {
            point = (right ? 554 : 155,urgent ? 887 : 828,lane + " roll along lane")
        } else if name.contains("collector") || name.contains("pump") {
            if defense { return .waiting }
            point = plan.towers.safeSide == 1 ? (150,1099,"Behind left tower") : (559,1099,"Behind right tower")
        } else if name.contains("golem") || name.contains("giant") {
            if defense { return .waiting }
            point = (rearX,1112,lane + " rear push")
        } else if name.contains("archer") || name.contains("dragon") || name.contains("rider") || name == "spirit empress" {
            // Normalized portrait y increases toward our back edge. Keep support
            // behind the estimated front, with room beside the Princess Tower.
            let supportX: Double = right ? 484 : 225
            if behind && !defense {
                let y: Double
                if earlyTank || plan.frontAge < 2 { y = 1130 }
                else if plan.supporting { y = plan.frontAge < 9 ? 1100 : (plan.frontAge < 14 ? 971 : 811) }
                else { y = plan.frontAge < 4 ? 1060 : 939 }
                point = (supportX,y,lane + " rear cover")
            } else if defense {
                let powerShot = name == "archers" && reading.evolved & (1 << index) != 0
                point = (right ? 448 : 261,urgent ? (powerShot ? 1032 : 968) : (nearby ? (powerShot ? 966 : 918) : 1052),lane + " ranged defense")
            } else {
                point = (rearX,1100,lane + " rear support")
            }
        } else if follow && plan.supporting && (name == "monk" || name.contains("lumber") || name.contains("knight")) {
            point = (right ? 535 : 174,plan.frontAge < 9 ? 1118 : (plan.frontAge < 14 ? 989 : 835),lane + " follow tank")
        } else if defense {
            point = (right ? 521 : 188,839,lane + " intercept near bridge")
        } else if plan.far != 0 {
            point = (rearX,1100,lane + " rear response")
        } else if !plan.counter {
            point = (right ? 465 : 244,920,lane + " build support")
        } else {
            point = (right ? 559 : 150,770,lane + " bridge, near side")
        }
        return ArenaCue(slot:index+1,name:card.name,x:point.0/709,y:point.1/1536,location:point.2)
    }
}

private extension PracticeDeck {
    // Keep the replay-tuned lineup on its own planner. For other configured
    // decks, score the visible hand by what can actually engage this lane.
    static let tunedLineup: Set<String> = [
        "golem","electro dragon","archers","monk","lumberjack","rocket","tornado","elixir collector"
    ]
    static let airDefenders: Set<String> = [
        "princess","goblin hut","furnace","goblinstein","archers","musketeer","wizard","witch","mother witch","hunter","firecracker","magic archer",
        "ice wizard","electro wizard","executioner","flying machine","little prince","archer queen",
        "spear goblins","goblin gang","dart goblin","minions","minion horde","bats","phoenix",
        "electro dragon","baby dragon","inferno dragon","skeleton dragons","mega minion","zappies",
        "rascals","three musketeers","tesla","inferno tower","electro spirit","ice spirit","fire spirit"
    ]
    static let splashDefenders: Set<String> = [
        "princess","furnace","baby dragon","wizard","executioner","witch","firecracker","ice wizard","electro dragon",
        "skeleton dragons","bomber","valkyrie","dark prince","mega knight","bowler","bomb tower",
        "skeleton king","royal ghost","goblin demolisher","fire spirit","electro spirit"
    ]
    static let bridgeAttackers: Set<String> = [
        "hog rider","royal hogs","battle ram","ram rider","wall breakers","skeleton barrel",
        "balloon","royal giant","minion giant","suspicious bush"
    ]
    static let rearTanks: Set<String> = [
        "golem","giant","lava hound","electro giant","goblin giant","rune giant","elixir golem"
    ]

    func customCue(_ reading:PracticeReading, lanes:Int, threat:Int32, anticipated:Int32,
                   plan:PushPlan) -> ArenaCue {
        let defense = lanes != 0 || plan.lane != 0
        let counter = plan.counter && (1...2).contains(plan.lastLane)
        let attack = counter ? plan.lastLane : (plan.hasFront ? plan.frontLane : plan.towers.pressure)
        let side = defense ? plan.defenseSide(lanes) : attack
        guard (1...2).contains(side), plan.towerRoll == 0 else { return .waiting }
        let i = side - 1
        let crowd = plan.groups & side != 0 || plan.badgeCounts[i] >= 3 || threat == 3 || threat == PushPlan.evoSkeletons
        let air = threat == 1
        let urgent = plan.deep & side != 0
        let tank = threat == 2 || threat == 5
        let amount = reading.elixir
        if defense {
            guard plan.covered[i] <= Date(), !plan.ignoreContact(i),
                  ![PushPlan.skeletons,PushPlan.collector,PushPlan.tesla,PushPlan.spell,PushPlan.building].contains(threat)
            else { return .waiting }
            if threat == PushPlan.spirit && !crowd { return .waiting }
        } else {
            guard (plan.quiet || plan.startTime == nil || amount == 10 || plan.hasFront),
                  (plan.far == 0 || amount == 10), !plan.hasFront || plan.frontAge >= 2 else { return .waiting }
        }
        var best = Int.min
        var result = ArenaCue.waiting
        for (slot,entry) in reading.hand.enumerated() {
            guard let card = entry, card.cost > 0, card.cost <= amount else { continue }
            let n = PushPlan.baseName(card.name)
            let kind = PushPlan.classify(n)
            let targetsAir = Self.airDefenders.contains(n) || (n == "spirit empress" && card.cost >= 6)
            let ranged = targetsAir || ["bowler","bomber","sparky","cannon cart"].contains(n)
            let building = kind == PushPlan.building || kind == PushPlan.tesla || kind == PushPlan.xbow
            let bridge = Self.bridgeAttackers.contains(n)
            let heavy = Self.rearTanks.contains(n)
            let direct = ["miner","goblin barrel","goblin drill"].contains(n)
            let remaining = amount - card.cost
            func consider(_ priority:Int, _ leftX:Double, _ y:Double, _ label:String) {
                let score = priority - card.cost + (card.role == (defense ? 1 : 2) ? 2 : 0)
                guard score > best else { return }
                best = score
                result = ArenaCue(slot:slot+1,name:card.name,x:(side == 1 ? leftX : 709-leftX)/709,
                                  y:y/1536,location:label)
            }
            if defense {
                if kind == PushPlan.spell || n == "log" {
                    guard crowd || (urgent && (threat == PushPlan.witch || threat == PushPlan.ranged)) else { continue }
                    switch n {
                    case "the log","log","barbarian barrel":
                        if !air { consider(158,155,urgent ? 1015 : 921,"Roll into ground swarm") }
                    case "arrows","zap","giant snowball","fireball","poison","royal delivery","tornado":
                        if n == "tornado" && plan.expectBait && !urgent { continue }
                        let priority = n == "arrows" ? 156 : (n == "tornado" ? 93 : 147)
                        consider(priority,n == "tornado" ? 259 : 158,urgent ? 910 : 800,"Defensive spell")
                    default: break
                    }
                    continue
                }
                if air && !targetsAir { continue }
                if building {
                    guard !urgent, tank || air || crowd || threat == 0 else { continue }
                    let priority = tank ? 161 : (air ? 129 : 101)
                    consider(priority,303,844,"Center pull")
                    continue
                }
                guard kind != 0, kind != PushPlan.collector, !heavy, !bridge, !direct,
                      n != "graveyard", n != "mirror" else { continue }
                let killer = ["mini p.e.k.k.a","p.e.k.k.a","hunter","inferno dragon","prince","skeleton army","guards","lumberjack"].contains(n)
                var priority = ranged ? 105 : 102
                if tank && killer { priority = 144 }
                if tank && n == "ice golem" && !urgent && threat != 5 {
                    consider(124,332,807,"Kite toward center")
                    continue
                }
                if crowd && !air && n == "barbarian king" { priority = 134 }
                if crowd && Self.splashDefenders.contains(n) { priority = 142 }
                if air && !crowd && ["musketeer","hunter","inferno dragon","archer queen"].contains(n) { priority = 148 }
                if threat == PushPlan.xbow && !ranged { priority = 145 }
                if lanes == 3 && !urgent && remaining < 3 { priority -= 28 }
                if reading.evolved & (1 << slot) != 0 { priority += 4 }
                let back = ranged && n != "hunter" && threat != PushPlan.xbow
                consider(priority,back ? 245 : 192,back ? (urgent ? 978 : 925) : (urgent ? 870 : 791),
                         back ? "Ranged cover" : "Intercept")
                continue
            }
            let buffer = plan.expectAir || anticipated == 1 ? 4 : max(2,min(5,reserve))
            if plan.far != 0 && (bridge || heavy || direct || building || card.cost > 4) { continue }
            if ["bandit","battle healer","royal ghost","dark prince","golden knight","boss bandit"].contains(n) &&
                plan.far == 0 && (counter || plan.hasFront) && remaining >= buffer {
                consider(139,165,788,"Reinforce at bridge")
            } else if direct {
                if remaining >= buffer && plan.towers.visibleEnemy(side) && (counter || plan.hasFront || amount >= 9) {
                    consider(151,150,383,"Tower pressure")
                }
            } else if bridge {
                if remaining >= buffer && (counter || plan.hasFront || amount >= 9) {
                    consider(155,154,765,"Bridge pressure")
                }
            } else if heavy {
                if amount == 10 && !plan.hasFront && !plan.towers.kingAtRisk && !plan.towers.critical &&
                    (!plan.expectAir || remaining >= buffer) {
                    consider(147,166,1108,"Rear tank")
                }
            } else if kind == PushPlan.xbow {
                if amount == 10 && !plan.towers.critical && !plan.towers.kingAtRisk {
                    consider(137,194,781,"Siege pressure")
                }
            } else if kind == PushPlan.collector {
                if amount == 10 && plan.quiet && plan.towers.canPump && !plan.punishPump &&
                    !plan.late && !plan.towers.behind && plan.pumpUntil <= Date() && !counter {
                    consider(120,152,1097,"Rear economy")
                }
            } else if !building && kind != 0 && kind != PushPlan.spell && n != "graveyard" &&
                        n != "mirror" && n != "log" && remaining >= buffer {
                if plan.hasFront || counter {
                    consider(ranged ? 131 : 114,ranged ? 226 : 165,plan.frontAge < 5 ? 1060 : 833,"Support push")
                } else if amount >= 9 {
                    let cycle = card.cost <= 2 || card.role == 3
                    consider(cycle ? 117 : 102,cycle ? 265 : 175,1107,"Rear cycle")
                }
            }
        }
        return result
    }
}

#if os(iOS)
@MainActor final class ArenaIsland {
    private var identifier: String?
    private var last = ArenaCue.waiting
    private var report: BattleReport?
    private var sent = Date.distantPast
    func start() -> Bool {
        var state = SkydiveAttributes.ContentState()
        state.placement = .waiting
        let activity = try? Activity.request(attributes:SkydiveAttributes(),content:ActivityContent(state:state,staleDate:nil),pushType:nil)
        report = nil
        sent = .distantPast
        identifier = activity?.id
        last = .waiting
        return identifier != nil
    }
    func show(_ cue:ArenaCue, report current:BattleReport) {
        let elapsed = -sent.timeIntervalSinceNow
        guard let identifier, elapsed >= 0.45,
              cue != last || current != report || elapsed >= 3 else { return }
        report = current
        last = cue
        sent = Date()
        var state = SkydiveAttributes.ContentState()
        state.placement = cue
        state.report = current
        let expiry = sent.addingTimeInterval(6)
        let content = state
        Task { await Self.publish(identifier,state:content,until:expiry) }
    }
    private nonisolated static func publish(_ id:String,state:SkydiveAttributes.ContentState,until:Date) async {
        guard let activity = Activity<SkydiveAttributes>.activities.first(where:{ $0.id == id }) else { return }
        await activity.update(ActivityContent(state:state,staleDate:until))
    }
    private nonisolated static func close(_ id:String) async {
        guard let activity = Activity<SkydiveAttributes>.activities.first(where:{ $0.id == id }) else { return }
        await activity.end(nil,dismissalPolicy:.immediate)
    }
    func finish() {
        guard let identifier else { return }
        self.identifier = nil
        Task { await Self.close(identifier) }
    }
}

#endif
