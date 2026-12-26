import SwiftUI

struct SkydiveEmblem: View {
    let size: CGFloat
    var compact = false
    var body: some View {
        Image("SkydiveIcon").resizable()
            .frame(width:size,height:size)
            .clipShape(RoundedRectangle(cornerRadius:size * 0.24,style:.continuous))
            .accessibilityLabel("Crownline")
    }
}
