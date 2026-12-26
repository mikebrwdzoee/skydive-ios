import Foundation

// One lobby request owns one match. Never tap through the opening animation.
struct MatchLifecycle {
    enum Phase { case idle, loading, live, results }
    enum Event: Equatable { case wait, recheck, begin, play, checkResult, stop }
    private(set) var phase: Phase = .idle
    private var deadline = Date.distantPast
    private var previous = Date.distantPast
    private var grace = Date.distantPast
    private var profile = -1
    private var missingSince: Date?
    private var returning = false
    private var nextCheck = Date.distantPast

    mutating func start(at now:Date) {
        self = MatchLifecycle()
        phase = .loading
        deadline = now.addingTimeInterval(120)
    }

    mutating func tick(now:Date,stamp:Date,code:Int32,ready:Bool) -> Event {
        if phase == .idle { return .wait }
        if phase != .live && now > deadline { phase = .idle; return .stop }
        let fresh = (0...0.35).contains(now.timeIntervalSince(stamp))
        // Some openings reveal a playable-looking hand before the splash.
        // During that brief interval, losing the HUD means re-acquire it.
        if phase == .live && now < grace && (!fresh || code < 0 || Int(code)/2 != profile/2) {
            phase = .loading
            profile = -1
            missingSince = nil
            previous = max(previous,stamp)
            return .recheck
        }
        guard stamp > previous, fresh else { return .wait }
        let gap = stamp.timeIntervalSince(previous)
        previous = stamp
        switch phase {
        case .loading:
            guard ready && (code == 0 || code == 2) else { profile = -1; return .wait }
            if profile == Int(code) && gap < 0.8 {
                phase = .live
                if grace == .distantPast {
                    grace = now.addingTimeInterval(12)
                    deadline = max(deadline,grace)
                }
                return .begin
            }
            profile = Int(code)
            return .wait
        case .live:
            if code >= 0 && Int(code)/2 == profile/2 {
                missingSince = nil
                return .play
            }
            if missingSince == nil { missingSince = now }
            if let since = missingSince, now.timeIntervalSince(since) >= 2 {
                phase = .results
                deadline = now.addingTimeInterval(25)
                nextCheck = now.addingTimeInterval(1)
                return .checkResult
            }
            return .wait
        case .results:
            // The result button has not been confirmed. Reacquire only
            // the same live layout with a neutral hand on two fresh frames.
            if ready && Int(code) == profile {
                if returning && gap < 0.8 {
                    returning = false
                    missingSince = nil
                    phase = .live
                    return .begin
                }
                returning = true
                return .wait
            }
            returning = false
            if now >= nextCheck {
                nextCheck = now.addingTimeInterval(1)
                return .checkResult
            }
            return .wait
        case .idle: return .wait
        }
    }
}
