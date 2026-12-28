import Foundation

// One lobby request owns one match. Never tap through the opening animation.
struct MatchLifecycle {
    enum Phase { case idle, loading, live, results }
    enum Event: Equatable { case wait, begin, play, checkResult, stop }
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

    mutating func tick(now:Date,stamp:Date,code:Int32,ready:Bool,raised:Bool = false) -> Event {
        if phase == .idle { return .wait }
        if phase != .live && now > deadline { phase = .idle; return .stop }
        let fresh = (0...0.35).contains(now.timeIntervalSince(stamp))
        // A heartbeat is not a screen change. Keep the live state and
        // pending placement, but never authorize input on that heartbeat.
        guard stamp > previous, fresh else { return .wait }
        let gap = stamp.timeIntervalSince(previous)
        previous = stamp
        switch phase {
        case .loading:
            guard code == 0 || code == 2 || (raised && (code == 1 || code == 3)) else { profile = -1; return .wait }
            // A rotating slot may be blank on the first frame. Verify
            // consecutive layouts and demand a readable hand on the second.
            guard ready else { profile = Int(code) & ~1; return .wait }
            if profile == (Int(code) & ~1) && gap < 2.0 {
                phase = .live
                if grace == .distantPast {
                    grace = now.addingTimeInterval(12)
                    deadline = max(deadline,grace)
                }
                return .begin
            }
            profile = Int(code) & ~1
            return .wait
        case .live:
            if code >= 0 && Int(code)/2 == profile/2 {
                missingSince = nil
                return .play
            }
            if now < grace { return .wait }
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
            // the same live layout with a readable hand on two fresh frames.
            if ready && (Int(code) == profile || (raised && Int(code) == profile + 1)) {
                if returning && gap < 2.0 {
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

// One observation per distinct, fresh screen. A slow feed changes the
// spacing of observations, never the maximum age of an actionable frame.
struct PlayTracker {
    enum Action: Equatable { case wait, place, release, replace, confirmed, reassess }
    private(set) var slot = -1
    private(set) var cardID: UUID?
    private var sent = Date.distantPast
    private var previous = Date.distantPast
    private var placements = 0
    private var before = 0
    private var cost = 0
    private var neutral = 0
    private var selected = 0
    private(set) var released = false
    private var selection = ArenaCue.waiting
    private var defendingLane = 0

    // The red placement overlay can hide a health bar for one scan. Keep a
    // confirmed troop choice briefly, but never reuse spell or building aim.
    func placement(_ live:ArenaCue, at time:Date, plan:PushPlan, amount:Int) -> ArenaCue {
        // Recompute an Archers defense from the current lane, even after
        // a missed cancel. Never resurrect an old aim or reuse a spell.
        if live == .waiting, placements == 0, selection.name.lowercased() == "archers",
           selection.slot == slot+1, amount == 10, plan.solo, plan.lane == 0,
           plan.towerRoll == 0, plan.passive == 0, (1...2).contains(plan.danger),
           time.timeIntervalSince(sent) >= 0.45 {
            let side = plan.danger, i = side-1
            if plan.types[i] == 0 && plan.covered[i] <= time &&
                (plan.badgeCounts[i] >= 4 || plan.health[i] > 24 ||
                 (plan.badgeCounts[i] >= 2 && plan.close & side != 0 && plan.stalledAtTen)) {
                return ArenaCue(slot:slot+1,name:selection.name,x:(side == 1 ? 261.0 : 448.0)/709,
                                y:1020.0/1536,location:"Archers lane cover")
            }
        }
        guard live == .waiting, !released, placements == 0,
              (0...1.25).contains(time.timeIntervalSince(sent)),
              selection.slot == slot+1, amount >= before, amount >= cost,
              plan.towerRoll == 0, plan.lane == 0, plan.passive == 0,
              ["archers","electro dragon","monk","lumberjack","golem"].contains(selection.name.lowercased())
        else { return live }
        if plan.danger == 0 && plan.far == 0 && !plan.towers.kingAtRisk {
            return selection
        }
        // A single unidentified approach is not grounds to start a play.
        // If Archers were already committed at full elixir, cover the visible
        // approach instead of cancelling or continuing down the wrong lane.
        let lane = plan.danger
        guard plan.solo, lane == 1 || lane == 2, plan.types[lane-1] == 0,
              plan.badgeCounts[lane-1] == 1, plan.covered[lane-1] <= time else { return live }
        if lane == defendingLane && selection.name.lowercased() != "golem" { return selection }
        if selection.name.lowercased() == "archers", amount == 10, plan.close == 0 {
            return ArenaCue(slot:slot+1,name:selection.name,x:(lane == 1 ? 261.0 : 448.0)/709,
                            y:1052.0/1536,location:lane == 1 ? "Left ranged defense" : "Right ranged defense")
        }
        return live
    }

    mutating func start(slot:Int, card:PracticeCard, amount:Int, at time:Date, cue:ArenaCue = .waiting, danger:Int = 0) {
        self = PlayTracker()
        self.slot = slot
        selection = cue.name == card.name ? cue : .waiting
        defendingLane = danger & (cue.x < 0.5 ? 1 : 2)
        cardID = card.id
        cost = card.cost
        before = amount
        sent = time
        previous = time
    }

    mutating func observe(at time:Date, raised:Int?, boundary:Bool, current:UUID?,
                          amount:Int, stillWanted:Bool, fresh:Bool, staging:Bool = false, replacementReady:Bool = false) -> Action {
        guard fresh, time > previous, amount >= 0, let id = cardID else { return .wait }
        previous = time
        let elapsed = time.timeIntervalSince(sent)
        if raised != nil || boundary {
            neutral = 0
            if let raised, raised != slot { return .reassess }
            guard raised == slot, current == id else { selected = 0; return .wait }
            selected += 1
            if staging && stillWanted && placements == 0 && amount >= cost { return .wait }
            // A cancel tap can itself toggle the card back on. Never send a
            // second cancellation while waiting for the hand to settle.
            if released {
                // A failed deselection must not freeze a new defense. This
                // path switches slots only, never repeats the cancel tap.
                if replacementReady && !stillWanted && selected >= 2 && elapsed >= 0.35 && (placements == 0 || amount >= before) {
                    return .replace
                }
                // A missed cancellation may leave a card lifted. Resume only
                // for a fresh matching request, never from the retained aim.
                guard placements == 0, stillWanted, amount >= cost, elapsed >= 0.35, selected >= 2 else { return .wait }
                released = false
            }
            if placements > 0 {
                // Let the game acknowledge the tap. Do not repeat while
                // elixir has dropped or a placement animation is running.
                guard elapsed >= 0.8, selected >= 2, amount > before-cost else { return .wait }
            }
            if !stillWanted || amount < cost || placements >= 2 {
                guard selected >= 2, elapsed >= 0.28 else { return .wait }
                sent = time
                selected = 0
                released = true
                return .release
            }
            placements += 1
            before = amount
            sent = time
            selected = 0
            return .place
        }
        selected = 0
        neutral += 1
        if placements > 0 && current != id && (current != nil || amount <= before-cost) {
            return .confirmed
        }
        // Two neutral frames with the same unspent card mean selection may have missed.
        let missed = placements == 0 && current == id && amount >= before && elapsed >= 0.55
        if neutral >= 2 && (released || missed || elapsed >= 1.25) { return .reassess }
        return .wait
    }
}
