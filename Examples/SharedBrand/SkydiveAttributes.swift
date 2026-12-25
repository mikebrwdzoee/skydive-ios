// Modified for optional view-only replay practice.
import ActivityKit

struct SkydiveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: Phase = .ready
        var levels = [Int](repeating:0,count:5)
        var turns = 0
        var issue: ControlIssue?
        var placement: ArenaCue?
        var title: String { issue?.title ?? phase.title }
        var sharingActive: Bool { phase.sharingActive }
        var feedbackNote: SessionNote? {
            if case .feedback(let note) = phase { return note }
            return nil
        }
    }

    enum Phase: Codable, Hashable {
        case ready, sharing, paused, feedback(SessionNote)

        var title: String {
            switch self {
            case .ready: "Connecting"
            case .sharing: "Listening"
            case .paused: "Sharing paused"
            case .feedback(let note):
                switch note.kind {
                case .reply: "Reply"
                case .done: "Done"
                case .progress: note.practiceTip ? "Replay practice" : "Working"
                case .help: "Needs help"
                }
            }
        }

        var sharingActive: Bool {
            switch self {
            case .sharing, .feedback: true
            default: false
            }
        }
    }
}

struct ArenaCue: Codable, Hashable {
    let slot: Int
    let name: String
    let x: Double
    let y: Double
    let location: String
    var arrow: String { x < 0.47 ? "←" : (x > 0.53 ? "→" : "↓") }
    var short: String { slot > 0 ? "\(slot)\(arrow)" : "–" }
    var label: String { slot > 0 ? "\(slot) · \(name)" : "Royale Coach" }
    static let waiting = ArenaCue(slot:0,name:"",x:0,y:0,location:"Wait for a clear hand and enough elixir")
}
