import AppCore
import PlateKit
import SwiftUI

/// The states whose plates have been met so far, on a tile map.
struct StatesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var collected: [String: Int] = [:]
    @State private var chosen: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(collected.keys.filter { StateTiles.positions[$0] != nil }.count) of 51").font(.system(size: 40, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(theme.accent)).accessibilityIdentifier("statesCount")
                    Text("states and DC seen on a plate").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                }
                GeometryReader { proxy in
                    let gap: CGFloat = 4
                    let side = (proxy.size.width - gap * CGFloat(StateTiles.columns - 1)) / CGFloat(StateTiles.columns)
                    ZStack(alignment: .topLeading) {
                        ForEach(USState.all, id: \.code) { state in
                            if let place = StateTiles.positions[state.code] {
                                let count = collected[state.code] ?? 0
                                Button { chosen = state.code } label: {
                                    Text(state.code)
                                        .font(.system(size: max(9, side * 0.36), weight: count > 0 ? .bold : .regular, design: .monospaced))
                                        .foregroundStyle(Color(count > 0 ? theme.onAccent : theme.secondaryText))
                                        .frame(width: side, height: side)
                                        .background(Color(count > 0 ? theme.accent : theme.panel), in: RoundedRectangle(cornerRadius: side * 0.2))
                                        .overlay(RoundedRectangle(cornerRadius: side * 0.2).strokeBorder(Color(theme.primaryText), lineWidth: chosen == state.code ? 2 : 0))
                                }
                                .buttonStyle(.plain)
                                .offset(x: CGFloat(place.column) * (side + gap), y: CGFloat(place.row) * (side + gap))
                                .accessibilityLabel(Text(count > 0 ? "\(state.name), \(count) plates" : "\(state.name), not seen yet"))
                                .accessibilityIdentifier("state-\(state.code)")
                            }
                        }
                    }
                }
                .aspectRatio(CGFloat(StateTiles.columns) / CGFloat(StateTiles.rows), contentMode: .fit)

                if let chosen, let state = USState.named(chosen) {
                    let count = collected[chosen] ?? 0
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.name).font(.headline).foregroundStyle(Color(theme.primaryText))
                        Text(count > 0 ? "\(count) plates" : "Not seen yet").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                    }
                }
                Text("A state counts once its name, or a slogan only it uses, has been read on a recorded plate. The print is small, so this happens mostly with cars close ahead.")
                    .font(.footnote).foregroundStyle(Color(theme.secondaryText))
            }
            .padding(20)
        }
        .background(Color(theme.background))
        .navigationTitle("States")
        .navigationBarTitleDisplayMode(.inline)
        .task { collected = await model.statesCollected() }
    }
}
