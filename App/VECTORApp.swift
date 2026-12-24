import SwiftUI

@main
struct VECTORApp: App {
    @StateObject private var session = SessionManager()

    var body: some Scene {
        WindowGroup {
            VECTORInterface(session: session)
                .preferredColorScheme(.dark)
                .task {
                    await session.bootstrap()
                }
        }
    }
}
