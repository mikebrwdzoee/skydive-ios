import Foundation
import ActivityKit

extension PracticeDeck {
    static let calibratedPoints = [220.0,354,487,620].map { CGPoint(x:$0/709,y:1357.0/1536) }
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
    private var activity: Activity<SkydiveAttributes>?
    private var last = ArenaCue.waiting
    private var sent = Date.distantPast
    func start() -> Bool {
        var state = SkydiveAttributes.ContentState()
        state.placement = .waiting
        activity = try? Activity.request(attributes:SkydiveAttributes(),content:ActivityContent(state:state,staleDate:nil),pushType:nil)
        return activity != nil
    }
    func show(_ cue:ArenaCue) async {
        guard let activity, cue != last || (cue.slot != 0 && -sent.timeIntervalSinceNow > 3) else { return }
        last = cue
        sent = Date()
        var state = SkydiveAttributes.ContentState()
        state.placement = cue
        await activity.update(ActivityContent(state:state,staleDate:sent.addingTimeInterval(5)))
    }
    func finish() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil,dismissalPolicy:.immediate) }
    }
}
