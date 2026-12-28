import SwiftUI

struct SidebarView: View {
    @Environment(DevicesViewModel.self) private var devices
    @Binding var section: AppSection?

    var body: some View {
        List(selection: $section) {
            Label("Dashboard", systemImage: "rectangle.grid.1x2").tag(AppSection.dashboard)
            Label("Settings", systemImage: "gearshape").tag(AppSection.settings)
        }
        .safeAreaInset(edge: .top, spacing: 8) {
            HStack(spacing: 10) {
                BrandMark().frame(width: 30, height: 30)
                Text("DroidLink").font(.title3.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .accessibilityElement(children: .combine)
        }
        .safeAreaInset(edge: .bottom) {
            StatusBadge(summary: devices.summary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
    }
}
