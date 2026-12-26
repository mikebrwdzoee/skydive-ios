// Modified for optional view-only replay practice.
import ActivityKit
import SwiftUI
import WidgetKit

private struct Badge: View {
    let size: CGFloat
    var turns = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            SkydiveEmblem(size:size,compact:true)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(turns)*36))
                .animation(reduceMotion ? nil : .smooth(duration:0.46),value:turns)
            // Keep the original center aligned. Blend outside the cursor's
            // full radius so no rotated cursor edges peek through.
            SkydiveEmblem(size:size,compact:true)
                .mask {
                    RadialGradient(colors:[.black,.clear],center:.center,
                                   startRadius:size*0.29,endRadius:size*0.36)
                }
                .accessibilityHidden(true)
        }
    }
}

@main struct SkydiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:SkydiveAttributes.self) { context in
            if let cue = context.state.placement {
                ArenaPanel(cue:context.isStale ? .waiting : cue).padding()
            } else {
            HStack(spacing:14) {
                Badge(size:48,turns:context.state.turns)
                VStack(alignment:.leading,spacing:3) {
                    HStack(spacing:6) {
                        Text("Crownline").font(.headline)
                        if let note = context.state.feedbackNote, note.needsAlert || note.practiceTip {
                            Text(context.state.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                    if let issue = context.state.issue {
                        Text(issue.title).font(.subheadline).foregroundStyle(.secondary)
                    } else if let note = context.state.feedbackNote, note.needsAlert || note.practiceTip {
                        Text(verbatim:note.text).font(.subheadline).lineLimit(3).privacySensitive()
                    } else {
                        Text(context.state.sharingActive ? "Sharing screen and microphone" : context.state.title)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(.secondary)
            }.padding(18)
            }
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Badge(size:40,turns:context.state.turns) }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing:3) {
                        Text("Crownline").font(.headline)
                        Text(context.state.placement == nil ? context.state.title : "Royale Coach").font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let cue = context.state.placement {
                        ArenaPanel(cue:context.isStale ? .waiting : cue)
                    } else {
                    VStack(alignment:.leading,spacing:4) {
                        if let issue = context.state.issue {
                            Text(issue.hint).font(.caption).foregroundStyle(.secondary)
                        }
                        if case .feedback(let note) = context.state.phase {
                            Text(verbatim:note.text)
                                .font(.subheadline).lineLimit(5).privacySensitive()
                                .fixedSize(horizontal:false,vertical:true)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                    .padding(.horizontal,8).padding(.bottom,6)
                    }
                }
            } compactLeading: {
                Badge(size:22,turns:context.state.turns)
            } compactTrailing: {
                if let cue = context.state.placement {
                    Text(context.isStale ? "–" : cue.short).font(.caption.bold()).foregroundStyle(.cyan)
                } else if context.state.issue != nil {
                    Image(systemName:"exclamationmark.circle").foregroundStyle(.orange)
                        .accessibilityLabel(context.state.title)
                } else if let note = context.state.feedbackNote, note.needsAlert || note.practiceTip {
                    HStack(spacing:3) {
                        if note.kind == .done {
                            Image(systemName:"checkmark.circle.fill")
                                .font(.caption2).foregroundStyle(Color.green)
                        } else if note.kind == .help {
                            Image(systemName:"exclamationmark.circle.fill")
                                .font(.caption2).foregroundStyle(Color.orange)
                        }
                        Text(verbatim:note.islandText)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .privacySensitive()
                    }
                    .accessibilityLabel(note.text)
                } else if context.state.sharingActive {
                    VoiceBars(levels:context.state.levels)
                } else if context.state.phase == .ready {
                    Image(systemName:"ellipsis")
                } else {
                    Image(systemName:"pause.fill").font(.caption2).foregroundStyle(.secondary)
                }
            } minimal: {
                if let note = context.state.feedbackNote, note.needsAlert || note.practiceTip {
                    let symbol = note.kind == .done ? "checkmark.circle.fill"
                        : (note.kind == .help ? "exclamationmark.circle.fill" : "bubble.left.fill")
                    let tint: Color = note.kind == .done ? .green
                        : (note.kind == .help ? .orange : .cyan)
                    Image(systemName:symbol)
                        .font(.caption2)
                        .foregroundStyle(tint)
                        .accessibilityLabel(note.text)
                } else {
                    Badge(size:22,turns:context.state.turns)
                }
            }
        }
    }
}

private struct VoiceBars: View {
    let levels: [Int]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing:2) {
            ForEach(levels.indices,id:\.self) { i in
                let taper = 1 - CGFloat(abs(i-2))*0.16
                Capsule()
                    .fill(LinearGradient(colors:[Color(red:0.72,green:0.98,blue:1),.cyan,.blue],
                                         startPoint:.top,endPoint:.bottom))
                    .frame(width:3,height:3+CGFloat(levels[i])*2*taper)
            }
        }
        .frame(width:27,height:20)
        .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:levels)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(levels.max() ?? 0) of 8")
    }
}

private struct ArenaPanel: View {
    let cue: ArenaCue
    var body: some View {
        HStack(spacing:14) {
            if cue.slot > 0 {
                Canvas { ctx,size in
                    let w = size.width, h = size.height
                    ctx.fill(Path(roundedRect:CGRect(origin:.zero,size:size),cornerRadius:7),with:.color(Color(red:0.09,green:0.23,blue:0.24)))
                    ctx.fill(Path(CGRect(x:0,y:0,width:w,height:5)),with:.color(.blue))
                    for point in [CGPoint(x:0.21,y:0.55),CGPoint(x:0.79,y:0.55),CGPoint(x:0.5,y:0.8)] {
                        ctx.fill(Path(roundedRect:CGRect(x:point.x*w-6,y:point.y*h-5,width:12,height:10),cornerRadius:2),with:.color(.white.opacity(0.7)))
                    }
                    let x = CGFloat(cue.x)*w, y = CGFloat((cue.y-0.47)/0.30)*h
                    ctx.stroke(Path(ellipseIn:CGRect(x:x-7,y:y-7,width:14,height:14)),with:.color(.yellow),lineWidth:2)
                    ctx.fill(Path(ellipseIn:CGRect(x:x-3,y:y-3,width:6,height:6)),with:.color(.yellow))
                }.frame(width:114,height:76)
            }
            VStack(alignment:.leading,spacing:3) {
                Text(cue.label).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                Text(cue.location).font(.caption).lineLimit(3)
            }
            Spacer(minLength:0)
        }.padding(.horizontal,6)
    }
}
