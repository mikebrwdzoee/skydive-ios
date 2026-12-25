import Foundation
import ActivityKit

extension PracticeDeck {
    func cue(_ reading:PracticeReading, lanes:Int, threat:Int32 = 0, anticipated:Int32 = 0, plan:PushPlan = PushPlan()) -> ArenaCue {
        guard reading.elixir >= 0 else { return .waiting }
        let defense = (lanes & 3) != 0 || plan.lane != 0
        let focus = defense ? 1 : (reading.elixir >= 8 ? 2 : intent)
        let cards = reading.hand
        var index = -1
        var best: Int32 = -1
        for (i,entry) in cards.enumerated() {
            guard let candidate = entry else { continue }
            let n = candidate.name.lowercased()
            if ["tornado","barrel","fireball","rocket","arrows","poison","zap","log","freeze","lightning"].contains(where:{n.contains($0)}) { continue }
            let kind:Int32
            if n.contains("collector") || n.contains("pump") { kind = 5 }
            else if n.contains("golem") || n.contains("giant") { kind = 4 }
            else if n.contains("electro") { kind = 3 }
            else if n.contains("archer") || n.contains("dragon") || n.contains("musketeer") { kind = 2 }
            else if n.contains("lumber") || n.contains("knight") { kind = 1 }
            else { kind = 0 }
            if plan.supporting && kind >= 4 { continue }
            let follow = !defense && (plan.supporting || plan.counter)
            var score = royale_priority(Int32(candidate.cost),Int32(candidate.role),kind,Int32(reading.elixir),
                                        Int32(follow ? 1 : reserve),Int32(focus),defense || follow ? 1 : 0,threat,anticipated)
            guard score >= 0 else { continue }
            score += plan.bonus(n,defense,threat)
            if follow && (kind==2 || kind==3) { score += 20 }
            if kind==4 && reading.elixir >= 9 && anticipated==0 && cards.contains(where:{ $0?.role == 1 }) { score += 12 }
            if kind==5 && anticipated != 0 { score -= 12 }
            score = max(score,0)
            if score > best { best = score; index = i }
        }
        guard cards.indices.contains(index), let card = cards[index] else { return .waiting }
        let name = card.name.lowercased()
        let side = plan.lane != 0 ? plan.lane : (defense ? lanes & 3 : ((plan.supporting || plan.counter) ? plan.lastLane : 0))
        let right = side != 1
        let lane = right ? "Right" : "Left"
        let point: (Double,Double,String)

        if name.contains("collector") || name.contains("pump") {
            if defense { return .waiting }
            point = (224,1099,"Behind left tower, inside")
        } else if name.contains("golem") {
            if defense { return .waiting }
            point = (484,1112,"Behind right tower, inside")
        } else if name.contains("archer") || name.contains("dragon") || name.contains("rider") {
            point = plan.supporting && !defense ? (right ? 484 : 225,1008,lane + " behind Golem") : (right ? 410 : 299,918,lane + " support, toward center")
        } else if defense {
            point = (right ? 447 : 262,857,lane + " defense, pull inward")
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
