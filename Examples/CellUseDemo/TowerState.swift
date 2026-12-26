import Foundation
import CoreVideo

struct TowerState {
    // Our left/right, then opponent left/right. Unknown is distinct from down.
    private var hp = [-1,-1,-1,-1]
    private var gaps = [Date?](repeating:nil,count:4)
    private var hits = [Int](repeating:0,count:4)
    private var down = [Bool](repeating:false,count:4)
    private var last = Date.distantPast
    private var duo = false
    mutating func update(_ screen:PreparedScreen, code:Int32, time:Date) {
        guard (0..<4).contains(code), time.timeIntervalSince(last) >= 0.14 else { return }
        let p = screen.buffer
        guard CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(p,.readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(p,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to:UInt8.self) else { return }
        duo = code >= 2
        let values = (0..<4).map { i in
            Int(royale_health(base,Int32(CVPixelBufferGetWidth(p)),Int32(CVPixelBufferGetHeight(p)),
                              Int32(CVPixelBufferGetBytesPerRow(p)),Int32(i),duo ? 1 : 0))
        }
        if time.timeIntervalSince(last) > 0.9 { gaps = [nil,nil,nil,nil] }
        last = time
        for i in 0..<4 {
            let value = values[i]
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
    var canPump:Bool {
        let i = safeSide-1
        return !down[i] && hp[i] >= 35 && gaps[i] == nil && !duo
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
        return "Est. L/R   You " + bar(0) + "/" + bar(1) + "   Enemy " + bar(2) + "/" + bar(3)
    }
    var note:String {
        let lost = (0..<4).compactMap { down[$0] ? ["Our left","Our right","Enemy left","Enemy right"][$0] : nil }
        return lost.isEmpty ? "" : " · Likely down: " + lost.joined(separator:", ")
    }
}
