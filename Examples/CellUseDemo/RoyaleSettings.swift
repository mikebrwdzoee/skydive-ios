import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct RoyaleSettings: View {
    @AppStorage("practice.enabled") private var enabled = false
    @State private var rivalPoint: CGPoint?
    @State private var deck = PracticeDeck.load()
    @State private var lineups = PracticeDeck.savedLineups()
    @State private var lineupName = ""
    @State private var lineupStatus = ""
    @State private var pendingDeck: PracticeDeck?
    @State private var selection: PhotosPickerItem?
    @State private var movie: PracticeRecording?
    @State private var scan = false
    @State private var seeking = false
    @State private var seekID = UUID()
    @State private var lastSecond = 0.0
    @State private var position = 0.0
    @State private var image: UIImage?
    @State private var frame: PreparedScreen?
    @State private var renderer: SkydiveRenderer?
    @State private var rendererHeight = 0
    @State private var selected = 0
    @State private var name = ""
    @State private var cost = 3
    @State private var role = 0
    @State private var drill = false
    @State private var hit: CGPoint?
    @State private var aim = PracticeAim()
    @State private var status = ""
    private let labels = ["Card 1","Card 2","Card 3","Card 4","Meter left","Meter right"]

    var body: some View {
        Form {
            Section {
                Toggle("View-only for OpenAI and regular voice",isOn:$enabled)
                if enabled {
                    Toggle("Faster moving frames",isOn:$deck.fast)
                    Text("Faster sampling can use more battery and data. In a live session, Skydive still shares your screen and microphone with OpenAI. Phone commands are blocked for the whole session.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Royale Coach runs separately. Calibrate your hand and meter below.")
            }
            Section("Placement guide") {
                Text("Cyan marks the suggested card. Yellow marks one possible deployment. Only the replay image is marked. During a session, hold the Dynamic Island to see a small map.")
                Button("Use calibrated layout and add missing samples") {
                    let preset = PracticeDeck.preset()
                    deck.points = preset.points
                    for card in preset.cards where deck.cards.count < 8 && !deck.cards.contains(where:{ $0.name.lowercased() == card.name.lowercased() }) {
                        deck.cards.append(card)
                    }
                    deck.intent = preset.intent
                    deck.reserve = preset.reserve
                    status = "Layout applied. Check the markers below."
                }
            }
            lineupControls
            Section("Coaching") {
                Picker("Focus",selection:$deck.intent) {
                    ForEach(1...3,id:\.self) { i in Text(PracticeDeck.roles[i]).tag(i) }
                }
                Stepper("Keep \(deck.reserve) elixir",value:$deck.reserve,in:0...10)
            }
            let reading = frame.flatMap { deck.read($0) }
            Section("On-device replay review") {
                PhotosPicker(selection:$selection,matching:.any(of:[.images,.videos])) {
                    Label("Choose a screenshot or recording",systemImage:"photo.on.rectangle")
                }
                Text("Use an uncropped portrait replay from this phone. Pick a marker and tap the center of its card or the corresponding end of the full meter track.")
                    .font(.footnote).foregroundStyle(.secondary)
                if !status.isEmpty { Text(status).font(.callout) }
                if movie != nil { recordingControls }
                if let image, frame != nil {
                    Picker("Marker",selection:$selected) {
                        ForEach(labels.indices,id:\.self) { i in Text(labels[i]).tag(i) }
                    }
                    Toggle("Practice tapping this marker",isOn:$drill)
                    board(image).allowsHitTesting(!scan)
                    if scan { Text("Pause to calibrate or save a card.").font(.caption) } else if drill {
                        if let hit {
                            Text(errorText(hit,image)).monospacedDigit().font(.caption)
                            if aim.count > 0 {
                                Text(String(format:"%d taps · %.1f px average error · %.1f px best",aim.count,aim.mean,aim.best))
                                    .font(.caption).monospacedDigit()
                            }
                            Button("Restart drill") { self.hit = nil; aim = PracticeAim() }
                        }
                        else { Text("Aim at the blue marker. Your tap stays on this image.").font(.caption) }
                    } else {
                        nudges(image)
                    }
                    if let reading {
                        readout(reading)
                    }
                    if !scan && !drill {
                        Button("Reset markers") { deck.points = PracticeDeck.calibratedPoints; hit = nil }
                    }
                }
            }
            if !scan && !drill { RivalEditor(frame:frame,point:$rivalPoint) }
            if rivalPoint == nil, selected < 4, !drill, !scan, let reading {
                Section("Teach card \(selected+1)") {
                    cardCatalog
                    TextField("Card name",text:$name)
                    Stepper("Cost \(cost)",value:$cost,in:1...10)
                    Picker("Role",selection:$role) {
                        ForEach(0...3,id:\.self) { i in Text(PracticeDeck.roles[i]).tag(i) }
                    }
                    let feature = reading.features[selected]
                    if feature.isEmpty { Text("No clear portrait here. Move the marker.").font(.caption) }
                    Button("Save card") { learn(feature) }
                        .disabled(feature.isEmpty || cleanName.isEmpty || (deck.cards.count == 8 && existing == nil))
                }
            }
            Section {
                ForEach(deck.cards) { card in
                    HStack {
                        Text(card.name)
                        Spacer()
                        Text("\(PracticeDeck.roles[card.role]) · \(card.cost)").foregroundStyle(.secondary)
                    }
                }.onDelete { deck.cards.remove(atOffsets:$0) }
            } header: { Text("Deck · \(deck.cards.count)/8") }
              footer: { Text("Start with a full-color portrait. Save the same name again to teach a gray or evolved portrait. Swipe to remove a card from the active deck. The app keeps color samples and labels on this phone. It doesn’t save the imported image.") }
        }
        .navigationTitle("Clash Royale practice")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of:deck) { _, value in value.save() }
        .onChange(of:selected) { _, _ in aim = PracticeAim(); hit = nil; name = ""; status = "" }
        .onChange(of:drill) { _, _ in aim = PracticeAim(); hit = nil }
        .task(id:selection) { await loadMedia() }
        .task(id:seekID) { await reviewMovie() }
        .onDisappear { scan = false; seeking = false; movie = nil; renderer = nil; seekID = UUID() }
    }

    private var cardCatalog: some View {
        Menu("Choose a card by elixir") {
            Button("Mirror · variable cost") { name = "Mirror"; role = 0; status = "Mirror changes cost and is review-only." }
            ForEach(PracticeDeck.cardGroups.indices,id:\.self) { i in
                Menu(String(i+1) + " elixir") {
                    ForEach(PracticeDeck.cardGroups[i],id:\.self) { entry in
                        Button(entry) {
                            name = entry
                            cost = i+1
                            role = deck.cards.first(where: { $0.name == entry })?.role ?? 0
                        }
                    }
                }
            }
        }
    }

    private var archiveName: String {
        String(lineupName.trimmingCharacters(in:.whitespacesAndNewlines).prefix(32))
    }

    private var reusable: [PracticeCard] {
        let pool = lineups.keys.sorted().flatMap { lineups[$0]?.cards ?? [] } + PracticeDeck.preset().cards
        var names = Set(deck.cards.map { $0.name.lowercased() })
        return pool.filter { names.insert($0.name.lowercased()).inserted }
    }

    private var lineupControls: some View {
        Section {
            TextField("New deck name",text:$lineupName)
            Button("Save eight-card deck") {
                var updated = lineups
                updated[archiveName] = deck
                if PracticeDeck.storeLineups(updated) {
                    lineups = updated
                    lineupStatus = "Saved " + archiveName
                    lineupName = ""
                }
            }.disabled(!deck.completeLineup || archiveName.isEmpty || lineups[archiveName] != nil || lineups.count >= 12)
            ForEach(lineups.keys.sorted(),id:\.self) { key in
                Button("Load " + key) { pendingDeck = lineups[key] }
            }.onDelete { offsets in
                let keys = lineups.keys.sorted()
                var updated = lineups
                for i in offsets { updated.removeValue(forKey:keys[i]) }
                if PracticeDeck.storeLineups(updated) { lineups = updated }
            }
            if deck.cards.count < 8 {
                Menu("Add a known card") {
                    ForEach(reusable) { card in
                        Button(card.name) { deck.cards.append(card) }
                    }
                }
            }
            if !lineupStatus.isEmpty { Text(lineupStatus).font(.caption) }
        } header: { Text("Saved decks · \(lineups.count)/12") }
          footer: { Text("Save your current deck before switching. Swipe to delete a saved copy. Load before starting a session. Decks and portraits stay on this device.") }
          .confirmationDialog("Replace the active deck and coaching settings?",isPresented:Binding(
            get:{ pendingDeck != nil },set:{ if !$0 { pendingDeck = nil } }
          ),titleVisibility:.visible,presenting:pendingDeck) { saved in
              Button("Load deck") {
                  let currentPoints = deck.points
                  let fast = deck.fast
                  deck = saved.updatingPortraits(from:PracticeDeck.preset().cards)
                  deck.points = currentPoints
                  deck.fast = fast
                  name = ""
                  lineupStatus = "Loaded " + deck.cards.map { $0.name }.joined(separator:", ")
              }
              Button("Cancel",role:.cancel) {}
          }
    }

    private var cleanName: String { String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(24)) }
    private var existing: Int? { deck.cards.firstIndex { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame } }

    private func learn(_ feature: [UInt8]) {
        let card = PracticeCard(name:cleanName,cost:cost,role:role,feature:feature)
        guard deck.teach(card) else {
            status = "Use a clear, unique color portrait first. Check the selected marker."
            return
        }
        status = "Saved \(card.name)."
        name = ""
    }

    private var recordingControls: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Button(scan ? "Pause" : "Scan replay") {
                    if !scan && position >= lastSecond { position = 0 }
                    scan.toggle()
                    seekID = UUID()
                }.buttonStyle(.bordered)
                Spacer()
                Text(String(format:"%.1f / %.1f s",position,lastSecond)).monospacedDigit()
            }
            Slider(value:$position,in:0...lastSecond,onEditingChanged:{ editing in
                scan = false
                seeking = editing
                if editing { frame = nil }
                seekID = UUID()
            }).disabled(scan)
            HStack {
                Button("−0.5 s") { move(-0.5) }.disabled(position <= 0)
                Spacer()
                Button("+0.5 s") { move(0.5) }.disabled(position >= lastSecond)
            }.buttonStyle(.borderless).disabled(scan)
            Text("This samples the recording every half second. A temporary copy stays on this device during review.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func move(_ delta: Double) {
        image = nil; frame = nil
        position = min(lastSecond,max(0,position+delta))
        seekID = UUID()
    }

    private func reviewMovie() async {
        guard let movie, !seeking else { return }
        let request = seekID
        let enabled = scan
        status = ""
        aim = PracticeAim(); hit = nil
        do {
            try await movie.review(from:position,through:lastSecond,advance:enabled) { source, second in
                try Task.checkCancellation()
                guard request == seekID else { throw CancellationError() }
                let rendered = await prepare(source)
                try Task.checkCancellation()
                guard request == seekID else { throw CancellationError() }
                guard let rendered else { throw CocoaError(.fileReadCorruptFile) }
                image = UIImage(cgImage:source)
                frame = rendered
                position = second
            }
        } catch {
            guard !Task.isCancelled, request == seekID else { return }
            image = nil; frame = nil
            status = "Can’t read this frame. Try a different time in a portrait recording."
        }
        if !Task.isCancelled && request == seekID { scan = false }
    }

    private func prepare(_ source: CGImage) async -> PreparedScreen? {
        let height = 2 * Int((360 * Double(source.height) / Double(source.width)).rounded())
        if rendererHeight != height || renderer == nil {
            renderer = SkydiveRenderer(width:720,height:height)
            rendererHeight = height
        }
        return await renderer?.prepare(source,time:Date(),compareWith:nil)
    }

    private func loadMedia() async {
        guard let selection else { return }
        aim = PracticeAim(); hit = nil; frame = nil; image = nil; name = ""; status = "Reading image…"
        scan = false; seeking = false; movie = nil; seekID = UUID()
        if selection.supportedContentTypes.contains(where:{ $0.conforms(to:.movie) }) {
            status = "Opening recording…"
            do {
                guard let recording = try await selection.loadTransferable(type:PracticeRecording.self)
                else { throw CocoaError(.fileReadCorruptFile) }
                let duration = try await recording.duration()
                try Task.checkCancellation()
                lastSecond = duration - 0.1
                position = 0
                movie = recording
                seekID = UUID()
            } catch {
                if !Task.isCancelled { status = "Choose a readable portrait video at least half a second long." }
            }
            return
        }
        guard let bytes = try? await selection.loadTransferable(type:Data.self),
              let photo = UIImage(data:bytes), photo.imageOrientation == .up,
              let source = photo.cgImage, source.width >= 320, source.width <= 4096,
              source.height > source.width, source.height <= 3 * source.width else {
            if !Task.isCancelled { status = "Choose an upright portrait screenshot." }
            return
        }
        let prepared = await prepare(source)
        guard !Task.isCancelled else { return }
        frame = prepared
        image = photo
        status = prepared == nil ? "Couldn’t prepare the image." : ""
    }

    private func board(_ photo: UIImage) -> some View {
        let cue = placement
        return Image(uiImage:photo).resizable().scaledToFit().overlay {
            GeometryReader { geo in
                ZStack(alignment:.topLeading) {
                    Color.clear
                    ForEach(0..<6,id:\.self) { i in
                        let point = deck.points[i]
                        Circle().stroke(i == selected ? Color.cyan : Color.white,lineWidth:i == selected ? 3 : 1)
                            .frame(width:18,height:18).shadow(radius:2)
                            .position(x:point.x*geo.size.width,y:point.y*geo.size.height)
                    }
                    if cue.slot > 0 && rivalPoint == nil && !drill {
                        ReplayTarget(cue:cue,source:deck.points[cue.slot-1],size:geo.size)
                            .allowsHitTesting(false)
                    }
                    if let marker = rivalPoint {
                        Circle().stroke(Color.red,lineWidth:3).frame(width:24,height:24)
                            .position(x:marker.x*geo.size.width,y:marker.y*geo.size.height)
                    }
                    if let hit {
                        Circle().fill(Color.orange).frame(width:7,height:7)
                            .position(x:hit.x*geo.size.width,y:hit.y*geo.size.height)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace:.local) { p in
                    guard geo.size.width > 0, geo.size.height > 0 else { return }
                    let target = CGPoint(x:min(1,max(0,p.x/geo.size.width)),y:min(1,max(0,p.y/geo.size.height)))
                    if rivalPoint != nil && !drill { rivalPoint = target; return }
                    if drill {
                        hit = target
                        let pixels = CGSize(width:photo.size.width*photo.scale,height:photo.size.height*photo.scale)
                        aim.record(target,target:deck.points[selected],pixels:pixels)
                    } else { deck.points[selected] = target }
                }
            }
        }
    }

    private func errorText(_ tap: CGPoint, _ photo: UIImage) -> String {
        let p = deck.points[selected]
        let x = Int(((tap.x-p.x)*photo.size.width*photo.scale).rounded())
        let y = Int(((tap.y-p.y)*photo.size.height*photo.scale).rounded())
        return "Offset in pixels   X \(x)   Y \(y)   (+ right, + down)"
    }

    private func nudges(_ photo: UIImage) -> some View {
        HStack {
            Text("1 px").font(.caption)
            Spacer()
            ForEach(0..<4,id:\.self) { i in
                Button {
                    var p = deck.points[selected]
                    let delta: CGFloat = i.isMultiple(of:2) ? -1 : 1
                    if i < 2 { p.x = min(1,max(0,p.x + delta/(photo.size.width*photo.scale))) }
                    else { p.y = min(1,max(0,p.y + delta/(photo.size.height*photo.scale))) }
                    deck.points[selected] = p
                } label: {
                    Image(systemName:["arrow.left","arrow.right","arrow.up","arrow.down"][i])
                        .frame(minWidth:38,minHeight:40)
                }.buttonStyle(.borderless)
            }
        }
    }

    private var placement:ArenaCue {
        guard let frame, let reading = deck.read(frame) else { return .waiting }
        return deck.cue(reading,lanes:RivalSample.inspect(frame,samples:[]).0 & 3)
    }

    private func readout(_ r: PracticeReading) -> some View {
        VStack(alignment:.leading,spacing:6) {
            if let frame { Text(PracticeTaps.label(PracticeTaps.surface(frame))).font(.caption.bold()) }
            Text(r.elixir >= 0 ? "Estimated elixir · \(r.elixir)/10" : "Meter unclear · check both ends")
                .font(.subheadline.bold())
            Text(r.hand.map { $0?.name ?? "?" }.joined(separator:" · ")).font(.callout)
            let cue = placement
            Text(cue.slot > 0 ? cue.label + " · " + cue.location : "Hold · No confident affordable suggestion").foregroundStyle(.tint)
        }
    }
}

private struct ReplayTarget: View {
    let cue:ArenaCue
    let source:CGPoint
    let size:CGSize
    var body: some View {
        let a = CGPoint(x:source.x*size.width,y:source.y*size.height)
        let b = CGPoint(x:CGFloat(cue.x)*size.width,y:CGFloat(cue.y)*size.height)
        ZStack {
            Path { path in path.move(to:a); path.addLine(to:b) }
                .stroke(.yellow,style:StrokeStyle(lineWidth:2,dash:[5,4]))
            RoundedRectangle(cornerRadius:6).stroke(.cyan,lineWidth:3)
                .frame(width:size.width*0.17,height:size.height*0.09).position(a)
            Circle().stroke(.yellow,lineWidth:3).frame(width:24,height:24).position(b)
            Circle().fill(.yellow).frame(width:6,height:6).position(b)
            Text("Place \(cue.slot)").font(.caption2.bold()).foregroundStyle(.black)
                .padding(4).background(.yellow,in:Capsule()).position(x:b.x,y:b.y-25)
        }.shadow(radius:2)
    }
}
