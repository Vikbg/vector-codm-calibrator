import SwiftUI

struct VECTORInterface: View {
    @ObservedObject var session: SessionManager

    var body: some View {
        TabView(selection: $session.selectedTab) {
            DashboardView(session: session)
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2") }
                .tag(VECTORTab.dashboard)
            LiveSessionView(session: session)
                .tabItem { Label("Session", systemImage: "record.circle") }
                .tag(VECTORTab.session)
            CalibrationView(session: session)
                .tabItem { Label("Calibration", systemImage: "slider.horizontal.3") }
                .tag(VECTORTab.calibration)
            OptimizerView(session: session)
                .tabItem { Label("Optimizer", systemImage: "chart.xyaxis.line") }
                .tag(VECTORTab.optimizer)
            PlayerProfileView(session: session)
                .tabItem { Label("Profil", systemImage: "person.crop.circle") }
                .tag(VECTORTab.profile)
        }
        .tint(VECTORTheme.accent)
        .background(VECTORTheme.background)
    }
}
