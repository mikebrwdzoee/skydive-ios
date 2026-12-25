import Foundation
import ActivityKit

extension PracticeDeck {
    func cue(_ reading:PracticeReading, lanes:Int) -> ArenaCue {
        guard reading.elixir >= 0 else { return .waiting }
        let defense = (lanes & 3) != 0
        let focus = defense ? 1 : (reading.elixir >= 8 ? 2 : intent)
        let cards = reading.hand
        let index = Int(royale_choice(cards.map { Int32($0?.cost ?? 0) },cards.map { Int32($0?.role ?? 0) },
                                     Int32(reading.elixir),Int32(defense ? 0 : reserve),Int32(focus)))
        guard cards.indices.contains(index), let card = cards[index] else { return .waiting }
        let name = card.name.lowercased()
        let right = (lanes & 3) != 1
        let lane = right ? "Right" : "Left"
        let point: (Double,Double,String)
        if name.contains("tornado") || name.contains("barbarian barrel") || name.contains("fireball") { return .waiting }
        if name.contains("collector") || name.contains("pump") {
            if defense { return .waiting }
            point = (224,1099,"Behind left tower, inside")
        } else if name.contains("golem") {
            if defense { return .waiting }
            point = (484,1112,"Behind right tower, inside")
        } else if name.contains("archer") || name.contains("dragon") || name.contains("rider") {
            point = (right ? 410 : 299,918,lane + " support, toward center")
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
