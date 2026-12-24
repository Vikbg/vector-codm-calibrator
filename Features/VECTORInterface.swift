import SwiftUI

struct VECTORInterface: View {
    @ObservedObject var session: SessionManager

    var body: some View {
        TabView {
            DashboardView(session: session)
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2") }
            LiveSessionView(session: session)
                .tabItem { Label("Session", systemImage: "record.circle") }
            CalibrationView(session: session)
                .tabItem { Label("Calibration", systemImage: "slider.horizontal.3") }
            OptimizerView(session: session)
                .tabItem { Label("Optimizer", systemImage: "chart.xyaxis.line") }
            PlayerProfileView(session: session)
                .tabItem { Label("Profil", systemImage: "person.crop.circle") }
        }
        .tint(VECTORTheme.accent)
        .background(VECTORTheme.background)
    }
}
