import Foundation
import CoreVideo

// Compiled with the production Swift sources on macOS, without any account or device.
@main enum PracticeChecks {
    static func main() throws {
        for name in ["tap","type","launch","home","scroll","key","swipe","drag","unknown"] {
            precondition(!PracticeDeck.permits("computer." + name))
        }
        precondition(!PracticeDeck.permits(nil) && PracticeDeck.permits("computer.inspect"))
        var aim = PracticeAim()
        let pixels = CGSize(width:600,height:800)
        aim.record(CGPoint(x:0.005,y:0.005),target:.zero,pixels:pixels)
        aim.record(.zero,target:.zero,pixels:pixels)
        precondition(aim.count == 2 && aim.best == 0 && abs(aim.mean-2.5) < 0.001)
        var pacing = ScreenPacing()
        let now = Date()
        precondition(pacing.shouldRender(now,urgent:false))
        precondition(!pacing.shouldRender(now.addingTimeInterval(0.09),urgent:false))
        precondition(pacing.shouldRender(now.addingTimeInterval(0.09),urgent:false,fast:true))
        for _ in 0..<3 { pacing.rendered(duplicate:true) }
        precondition(!pacing.shouldRender(now.addingTimeInterval(0.25),urgent:false,fast:true))
        let note = SessionNote(.progress,"♦7 · test",practice:true)!
        precondition(note.preview.practiceTip && !note.needsAlert)
        precondition(!note.islandPreview(hidden:true).practiceTip)
        let legacy = try JSONDecoder().decode(SessionNote.self,from:Data(#"{"kind":"progress","text":"old"}"#.utf8))
        precondition(!legacy.practiceTip)
        let w = 720, h = 1560
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,nil,&buffer) == kCVReturnSuccess)
        let pixel = buffer!
        precondition(CVPixelBufferLockBaseAddress(pixel,[]) == kCVReturnSuccess)
        let stride = CVPixelBufferGetBytesPerRow(pixel)
        let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to:UInt8.self)
        memset(base,0,stride*h)
        var deck = PracticeDeck()
        for i in 0..<2 {
            let cx = Int(deck.points[i].x * Double(w))
            let cy = Int(deck.points[i].y * Double(h))
            for y in -55...55 {
                for x in -45...45 {
                    let offset = (cy+y)*stride + 4*(cx+x)
                    for c in 0...2 { base[offset+c] = ((i == 0 ? x : y) > 0) ? 210 : 40 }
                }
            }
        }
        for y in 1458...1474 {
            for x in 158..<684 {
                base[y*stride+4*x] = 200
                base[y*stride+4*x+2] = 220
            }
        }
        CVPixelBufferUnlockBaseAddress(pixel,[])
        let frame = PreparedScreen(buffer:pixel,duplicate:false)
        let before = deck.read(frame)!
        precondition(before.elixir == 10 && before.tip == nil)
        for i in 0..<2 {
            deck.cards.append(PracticeCard(name:"Sample \(i)",cost:3+i,role:1+i,feature:before.features[i]))
        }
        let after = deck.read(frame)!
        precondition(after.tip?.contains("Sample 0") == true)
        var highReserve = deck
        highReserve.reserve = 9
        precondition(highReserve.read(frame)?.tip?.contains("reserve of 7") == true)
        let encoded = try JSONEncoder().encode(deck)
        let restored = try JSONDecoder().decode(PracticeDeck.self,from:encoded)
        precondition(restored == deck)
        var coach = PracticeCoach()
        let id = UUID(), t = Date()
        precondition(coach.observe(frame,at:t.addingTimeInterval(-0.25),boundary:id,deck:deck) == nil)
        precondition(coach.observe(frame,at:t,boundary:id,deck:deck) == after.tip)
        print("PASS: practice mode, display privacy, frame timing and coaching")
    }
}
