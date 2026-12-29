import Foundation
import CoreVideo

struct TowerState {
    // Our left/right, then opponent left/right. Unknown is distinct from down.
    private var hp = [-1,-1,-1,-1]
    private var gaps = [Date?](repeating:nil,count:4)
    private var hits = [Int](repeating:0,count:4)
    private var lowReads = [Int](repeating:0,count:4)
    private var down = [Bool](repeating:false,count:4)
    private var last = Date.distantPast
    private var duo = false
    private var kings = [-1,-1]
    private var lastKings = [-1,-1]
    private(set) var kingActive = false
    private(set) var kingSwarm = 0
    var kingAtRisk:Bool { kings[0] >= 0 && kings[0] <= 30 }
    var rocketFinish:Int {
        guard !duo else { return 0 }
        if kings[1] > 0 && kings[1] <= 3 { return 3 }
        for i in [2,3] where !down[i] && lowReads[i] >= 3 && (1...5).contains(hp[i]) { return i-1 }
        return 0
    }
    func lostFriendly(_ lane:Int) -> Bool {
        (1...2).contains(lane) && down[lane-1]
    }
    func visibleEnemy(_ lane:Int) -> Bool {
        (1...2).contains(lane) && !down[lane+1] && hits[lane+1] >= 2
    }
    mutating func update(_ screen:PreparedScreen, code:Int32, time:Date) {
        kingSwarm = 0
        guard (0..<4).contains(code) else { return }
        let refresh = time.timeIntervalSince(last) >= 0.14
        guard refresh || (kingActive && code < 2) else { return }
        let p = screen.buffer
        guard CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(p,.readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(p,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to:UInt8.self) else { return }
        // Check the current frame, even between the slower HP readings.
        if code < 2 && kingActive {
            kingSwarm = Int(royale_king_swarm(base,Int32(CVPixelBufferGetWidth(p)),
                Int32(CVPixelBufferGetHeight(p)),Int32(CVPixelBufferGetBytesPerRow(p))))
        }
        guard refresh else { return }
        duo = code >= 2
        for i in 0..<2 {
            let value = duo ? -1 : Int(royale_king(base,Int32(CVPixelBufferGetWidth(p)),Int32(CVPixelBufferGetHeight(p)),
                                                    Int32(CVPixelBufferGetBytesPerRow(p)),Int32(i)))
            kings[i] = value >= 0 && lastKings[i] >= 0 && abs(value-lastKings[i]) <= 5 &&
                time.timeIntervalSince(last) < 1.5 ? value : -1
            lastKings[i] = value
        }
        if kings[0] >= 0 { kingActive = true }
        let values = (0..<4).map { i in
            Int(royale_health(base,Int32(CVPixelBufferGetWidth(p)),Int32(CVPixelBufferGetHeight(p)),
                              Int32(CVPixelBufferGetBytesPerRow(p)),Int32(i),duo ? 1 : 0))
        }
        if time.timeIntervalSince(last) > 1.5 {
            gaps = [nil,nil,nil,nil]
            lowReads = [0,0,0,0]
            hits = [0,0,0,0]
        }
        last = time
        for i in 0..<4 {
            // Even 44/3052 can have no visible fill. The level badge and
            // empty track still prove the tower is standing.
            let value = values[i] == 0 ? 1 : values[i]
            lowReads[i] = (1...5).contains(value) ? lowReads[i]+1 : 0
            if value >= 0 {
                gaps[i] = nil
                hits[i] += 1
                if hits[i] >= 2 {
                    hp[i] = hp[i] < 0 || down[i] ? value : (2*value+hp[i])/3
                    down[i] = false
                }
            } else {
                hits[i] = 0
                guard hp[i] >= 0, values[i ^ 1] >= 0, values.filter({$0 >= 0}).count >= 2 else {
                    gaps[i] = nil
                    continue
                }
                if gaps[i] == nil { gaps[i] = time }
                if let start = gaps[i], time.timeIntervalSince(start) > (hp[i] < 30 ? 1.2 : 2.4) { down[i] = true }
            }
        }
    }
    var behind:Bool { down.prefix(2).filter{$0}.count > down.suffix(2).filter{$0}.count }
    var safeSide:Int {
        if down[0] != down[1] { return down[0] ? 2 : 1 }
        return hp[1] > hp[0]+4 ? 2 : 1
    }
    var critical:Bool {
        (0..<2).contains { !down[$0] && (1...15).contains(hp[$0]) }
    }
    var canPump:Bool {
        let i = safeSide-1
        return !critical && !down[i] && hp[i] >= 35 && hits[i] >= 2 && !duo
    }
    var pressure:Int {
        if down[2] != down[3] { return down[2] ? 2 : 1 }
        if hp[2] >= 0 && hp[3] >= 0 && abs(hp[2]-hp[3]) > 3 { return hp[2] < hp[3] ? 1 : 2 }
        return down[0] != down[1] ? safeSide : 2
    }
    func priority(_ mask:Int) -> Int {
        guard mask == 3 else { return mask }
        if down[0] != down[1] { return safeSide }
        return hp[0] <= hp[1] ? 1 : 2
    }
    var exposed:Int {
        if down[0] != down[1] { return down[0] ? 1 : 2 }
        guard hp[0] >= 0, hp[1] >= 0, min(hp[0],hp[1]) <= 40 else { return 0 }
        return hp[0] < hp[1] ? 1 : 2
    }
    var balancedTargets:Bool {
        !down.contains(true) && hp[2] >= 35 && hp[3] >= 35 && abs(hp[2]-hp[3]) <= 7
    }
    var report:String {
        func bar(_ i:Int) -> String {
            if down[i] { return "×" }
            if hp[i] < 0 || gaps[i] != nil { return "?" }
            return String(hp[i]) + "%"
        }
        let ours = kings[0] < 0 ? "?" : String(kings[0]) + "%"
        let theirs = kings[1] < 0 ? "?" : String(kings[1]) + "%"
        return "King you/enemy " + ours + "/" + theirs + " · Est. L/R   You " + bar(0) + "/" + bar(1) + "   Enemy " + bar(2) + "/" + bar(3)
    }
    var note:String {
        let lost = (0..<4).compactMap { down[$0] ? ["Our left","Our right","Enemy left","Enemy right"][$0] : nil }
        return lost.isEmpty ? "" : " · Likely down: " + lost.joined(separator:", ")
    }
}
