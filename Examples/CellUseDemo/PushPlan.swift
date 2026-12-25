import Foundation

// Local, bounded outcome estimates. A match contributes at most once per context.
struct PushPlan {
    static let key = "royale.results.1"
    var weights = UserDefaults.standard.dictionary(forKey:key) as? [String:Int] ?? [:]
    var decisions = Set<String>()
    var pushUntil = Date.distantPast
    var defenseUntil = Date.distantPast
    var laneUntil = Date.distantPast
    var directedLane = 0
    var lastLane = 0
    var lane:Int { laneUntil > Date() ? directedLane : 0 }
    var supporting:Bool { pushUntil > Date() }
    var counter:Bool { defenseUntil > Date() }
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
        decisions.insert(context)
        if name.lowercased().contains("golem") { pushUntil = Date().addingTimeInterval(15); lastLane = lane }
        if context.hasPrefix("defense") { defenseUntil = Date().addingTimeInterval(8); if !supporting { lastLane = lane } }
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
