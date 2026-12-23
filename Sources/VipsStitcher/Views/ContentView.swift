import SwiftUI

struct ContentView: View {
    @State private var vipsStatus = "正在初始化 libvips…"

    var body: some View {
        VStack(spacing: 16) {
            Text("VipsStitcher")
                .font(.largeTitle.weight(.semibold))

            Text(vipsStatus)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .task {
            vipsStatus = await VipsRuntime.start()
        }
    }
}
