import Foundation
import CoreVideo
import CellUse
import CellUseRuntime
import DeviceHubClient
import DeviceHubCore
import DeviceHubMedia

// Paired phone input only. Recheck a newer selected-card frame before placement.
@MainActor final class PracticeTaps {
    static let anchors: [UInt8] = {
        guard let url = Bundle.main.url(forResource:"ArenaHUD",withExtension:"bin"),
              let data = try? Data(contentsOf:url), data.count == 432 else { return [] }
        return Array(data)
    }()
    private var end = Date.distantPast
    private var next = Date.distantPast
    private var remaining = 0
    private var previous = ArenaCue.waiting
    private var spent: UUID?
    private var invalid = 0
    private var token = UUID()
    var armed: Bool { remaining > 0 && Date() < end }
    func disarm() {
        remaining = 0
        previous = .waiting
        token = UUID()
    }
    func arm() {
        disarm()
        end = Date().addingTimeInterval(30)
        remaining = 3
        spent = nil
        invalid = 0
        next = Date().addingTimeInterval(1)
    }
    private func surface(_ screen:PreparedScreen) -> Int32 {
        let p = screen.buffer
        guard CVPixelBufferGetPixelFormatType(p) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(p,.readOnly) == kCVReturnSuccess else { return -1 }
        defer { CVPixelBufferUnlockBaseAddress(p,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to:UInt8.self) else { return -1 }
        return royale_surface(base,Int32(CVPixelBufferGetWidth(p)),Int32(CVPixelBufferGetHeight(p)),
                              Int32(CVPixelBufferGetBytesPerRow(p)),Self.anchors,Int32(Self.anchors.count))
    }
    func step(_ model:ProbeModel, coach:RoyaleCoach) async -> String? {
        guard armed else { return nil }
        let sessionToken = token
        guard let device = model.session, model.backgrounded, model.inputReady,
              let renderer = coach.renderer, !UserDefaults.standard.bool(forKey:"practice.enabled") else {
            disarm()
            return "Taps off."
        }
        let cue = coach.cue
        let deck = coach.deck
        func valid(_ stamp:Date) -> Bool {
            !Task.isCancelled && self.armed && self.token == sessionToken && model.backgrounded &&
            model.session?.id == device.id && model.inputReady && model.latestFrame?.metadata.orientation == .portrait &&
            (0...0.35).contains(-stamp.timeIntervalSinceNow) && !UserDefaults.standard.bool(forKey:"practice.enabled")
        }
        guard let frame = model.latestFrame, valid(frame.metadata.receivedAt),
              let screen = await renderer.prepare(frame.image,time:frame.metadata.receivedAt,compareWith:nil),
              surface(screen) == 0, let read = deck.read(screen), read.elixir >= 0 else {
            previous = .waiting
            invalid += 1
            if invalid >= 2 { disarm(); return "Arena unclear. Taps off." }
            return nil
        }
        invalid = 0
        if let spent {
            guard !read.hand.contains(where:{ $0?.id == spent }) else {
                if Date() >= next { disarm(); return "Play unverified. Taps off." }
                return nil
            }
            self.spent = nil
        }
        let stable = previous == cue
        previous = cue
        guard stable, cue.slot > 0, Date() >= next, let card = read.hand[cue.slot-1],
              card.name == cue.name, read.elixir >= card.cost,
              deck.cue(read,lanes:RivalSample.inspect(screen,samples:[]).0 & 3) == cue else { return nil }
        let point = deck.points[cue.slot-1]
        guard abs(Double(point.x)-Double(PracticeDeck.calibratedPoints[cue.slot-1].x)) < 0.03,
              (0.85...0.91).contains(Double(point.y)), (0.48...0.74).contains(cue.y) else { return nil }
        let w = frame.image.width, h = frame.image.height
        func tap(_ x:Double,_ y:Double,_ stamp:Date) async throws {
            try await PhoneInputDelivery.deliver(.tap(x:x,y:y),contextIsValid:{ valid(stamp) },send:{ event in
                try await device.command(CellUseRuntime.nativeCommand(event,width:w,height:h))
            })
        }
        do {
            try await tap(Double(point.x),Double(point.y),frame.metadata.receivedAt)
            let sent = Date()
            for _ in 0..<6 {
                try await Task.sleep(for:.milliseconds(95))
                guard let after = model.latestFrame, valid(after.metadata.receivedAt),
                      after.image.width == w, after.image.height == h else { break }
                guard after.metadata.receivedAt > sent.addingTimeInterval(0.08) else { continue }
                guard let check = await renderer.prepare(after.image,time:after.metadata.receivedAt,compareWith:nil) else { break }
                let phase = surface(check)
                if phase == 0 { continue }
                guard phase == 1, let current = deck.read(check), current.elixir >= card.cost,
                      current.hand[cue.slot-1]?.id == card.id else { break }
                try await tap(cue.x,cue.y,after.metadata.receivedAt)
                remaining -= 1
                previous = .waiting
                spent = card.id
                next = Date().addingTimeInterval(4)
                return remaining == 0 ? "Taps off." : nil
            }
        } catch { }
        disarm()
        return "Selection unverified. Taps off."
    }
}
