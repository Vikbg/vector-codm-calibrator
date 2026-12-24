import SwiftUI

enum VECTORTheme {
    static let background = Color(red: 0.035, green: 0.047, blue: 0.071)
    static let card = Color.white.opacity(0.06)
    static let accent = Color.cyan
    static let warning = Color.orange
    static let good = Color.green
}

struct VECTORCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(VECTORTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct StatusBadge: View {
    var text: String
    var tone: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tone.opacity(0.18), in: Capsule())
            .foregroundStyle(tone)
    }
}

struct DisclaimerBanner: View {
    var body: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Indépendance et usage")
                    .font(.headline)
                Text("VECTOR est un laboratoire indépendant. Il n’est ni affilié ni approuvé par Activision ou Tencent. L’analyse est passive : aucune lecture mémoire, aucune injection, aucune simulation tactile et aucun overlay en partie.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("La politique de CODM peut restreindre certains logiciels tiers. VECTOR ne garantit aucune absence de sanction.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
