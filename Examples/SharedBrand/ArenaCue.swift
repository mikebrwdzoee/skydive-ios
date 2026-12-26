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
