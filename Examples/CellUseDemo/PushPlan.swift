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
    var recentGuard = 0
    var guardUntil = Date.distantPast
    var defenseUntil = Date.distantPast
    var laneUntil = Date.distantPast
    var directedLane = 0
    var lastLane = 0
    var lane:Int { laneUntil > Date() ? directedLane : 0 }
    var supporting:Bool { pushUntil > Date() }
    var counter:Bool { defenseUntil > Date() }
    // When both lanes are under pressure cover the second lane before stacking.
    func defenseSide(_ mask:Int) -> Int {
        if lane != 0 { return lane }
        if mask == 3 && guardUntil > Date() && recentGuard != 0 { return 3 - recentGuard }
        return towers.priority(mask)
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
        decisions.insert(context)
        let now = Date()
        let card = name.lowercased()
        if card.contains("collector") || card.contains("pump") {
            pumpLane = lane
            pumpUntil = now.addingTimeInterval(60)
        }
        if card.contains("golem") {
            pushUntil = now.addingTimeInterval(15)
            lastLane = lane
            supportCount = 0
        } else if context.hasPrefix("support-") {
            supportCount += 1
        }
        if context.hasPrefix("defense-") {
            recentGuard = lane
            guardUntil = now.addingTimeInterval(2)
            defenseUntil = now.addingTimeInterval(8)
            if !supporting { lastLane = lane }
        } else {
            // One follow-up per defense. A single red marker must not drain the hand.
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
