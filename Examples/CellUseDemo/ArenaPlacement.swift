import Foundation
import ActivityKit

extension PracticeDeck {
    func cue(_ reading:PracticeReading, lanes:Int, threat:Int32 = 0, anticipated:Int32 = 0, plan:PushPlan = PushPlan()) -> ArenaCue {
        guard reading.elixir >= 0 else { return .waiting }
        let defense = (lanes & 3) != 0 || plan.lane != 0
        let side = defense ? plan.defenseSide(lanes & 3) :
            ((plan.supporting || plan.counter) && plan.lastLane != 0 ? plan.lastLane : plan.towers.pressure)
        let follow = !defense && (plan.supporting || plan.counter)
        let focus = defense ? 1 : (reading.elixir >= 8 ? 2 : intent)
        let cards = reading.hand
        if defense && side == plan.recentGuard && plan.guardUntil.timeIntervalSinceNow > 1.1 { return .waiting }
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
            // Spell selection lacks the normal troop placement boundary.
            if ["tornado","barrel","fireball","rocket","arrows","poison","zap","log","freeze","lightning"].contains(where:{n.contains($0)}) { continue }
            let kind:Int32
            if n.contains("collector") || n.contains("pump") { kind = 5 }
            else if n.contains("golem") || n.contains("giant") { kind = 4 }
            else if n.contains("electro") { kind = 3 }
            else if n.contains("archer") || n.contains("dragon") || n.contains("musketeer") { kind = 2 }
            else if n.contains("lumber") || n.contains("knight") { kind = 1 }
            else { kind = 0 }
            if kind == 5 && (plan.pumpUntil > Date() || !plan.towers.canPump || (plan.towers.behind && reading.elixir < 9)) { continue }
            if plan.supporting && kind >= 4 { continue }
            if follow && reading.elixir < 9 {
                let buffer = plan.supporting && plan.supportCount == 0 ? 0 : reserve
                if candidate.cost + buffer > reading.elixir { continue }
            }
            let reinforce = follow && (kind < 4 || reading.elixir < 9)
            var score = royale_priority(Int32(candidate.cost),Int32(candidate.role),kind,Int32(reading.elixir),
                                        Int32(reserve),Int32(focus),defense || reinforce ? 1 : 0,defense ? threat : 0,anticipated)
            guard score >= 0 else { continue }
            score += plan.bonus(n,defense,threat)
            if defense && threat == 3 && kind == 3 { score += 18 }
            if follow && (kind==2 || kind==3) { score += 20 }
            if plan.supporting && !defense && kind == 3 { score += 16 }
            if plan.counter && !defense && kind == 1 { score += 26 }
            if !defense && !follow && kind == 1 { score -= 8 }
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

        if name.contains("collector") || name.contains("pump") {
            if defense { return .waiting }
            point = plan.towers.safeSide == 1 ? (150,1099,"Behind left tower") : (559,1099,"Behind right tower")
        } else if name.contains("golem") || name.contains("giant") {
            if defense { return .waiting }
            point = (rearX,1112,lane + " rear push")
        } else if name.contains("archer") || name.contains("dragon") || name.contains("rider") {
            if plan.supporting && !defense {
                // Stagger reinforcements as the push advances, clear of both 2v2 kings.
                let late = plan.pushUntil.timeIntervalSinceNow < 6
                point = (right ? 465 : 244,late ? 848 : 944,lane + " behind Golem")
            } else if plan.counter && !defense {
                point = (right ? 497 : 212,854,lane + " counter support")
            } else if defense {
                point = (right ? 447 : 262,918,lane + " support, toward center")
            } else {
                point = (rearX,1100,lane + " rear support")
            }
        } else if defense {
            point = (right ? 521 : 188,839,lane + " intercept near bridge")
        } else if !plan.counter {
            point = (right ? 465 : 244,920,lane + " build support")
        } else {
            point = (right ? 559 : 150,770,lane + " bridge, near side")
        }
        return ArenaCue(slot:index+1,name:card.name,x:point.0/709,y:point.1/1536,location:point.2)
    }
}

@MainActor final class ArenaIsland {
    private var identifier: String?
    private var last = ArenaCue.waiting
    private var sent = Date.distantPast
    func start() -> Bool {
        var state = SkydiveAttributes.ContentState()
        state.placement = .waiting
        let activity = try? Activity.request(attributes:SkydiveAttributes(),content:ActivityContent(state:state,staleDate:nil),pushType:nil)
        identifier = activity?.id
        last = .waiting
        return identifier != nil
    }
    func show(_ cue:ArenaCue) async {
        guard let identifier, cue != last || (cue.slot != 0 && -sent.timeIntervalSinceNow > 3) else { return }
        last = cue
        sent = Date()
        var state = SkydiveAttributes.ContentState()
        state.placement = cue
        await Self.publish(identifier,state:state,until:sent.addingTimeInterval(5))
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
