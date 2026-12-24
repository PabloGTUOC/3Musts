import SwiftUI
import ThreeMustsKit

struct SwapExerciseSheet: View {
    let date: String
    let block: Block
    let currentExercise: CatalogueExercise
    let accentColor: Color
    let onSwapped: (CatalogueExercise) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var standingOnly = false
    @State private var alternatives: [SwapAlternativeItem] = []
    @State private var isLoading = true

    private var accentTextColor: Color {
        Theme.Colors.textColor(for: block)
    }

    var body: some View {
        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    headerRow

                    standingToggleCard

                    if isLoading {
                        VStack(spacing: Theme.Spacing.md) {
                            ProgressView()
                                .tint(accentColor)
                            Text("Finding alternatives…")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Theme.Colors.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Theme.Spacing.xxl)
                        .threeMustsCard()
                    } else if alternatives.isEmpty {
                        VStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "figure.stand")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(accentColor)
                            Text("No matching alternatives")
                                .font(Theme.Typography.cardTitle)
                                .foregroundStyle(Theme.Colors.primaryText)
                            Group {
                                if standingOnly {
                                    Text("Turn off Standing only to see all \(block.displayName(language: store.language).lowercased()) options.")
                                } else {
                                    Text("Try again after syncing the catalogue.")
                                }
                            }
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Theme.Colors.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Theme.Spacing.xl)
                        .threeMustsCard()
                    } else {
                        VStack(spacing: Theme.Spacing.md) {
                            ForEach(alternatives) { item in
                                alternativeCard(item)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.xxl)
            }
        }
        .task(id: standingOnly) {
            await loadAlternatives()
        }
    }

    private var headerRow: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Swap \(block.displayName(language: store.language))")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.Colors.primaryText)
                    .accessibilityIdentifier("swap_sheet_title")

                Text("Replacing \(currentExercise.localizedName(language: store.language))")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.Colors.primaryText)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.Colors.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close swap sheet"))
            .accessibilityIdentifier("swap_sheet_close_button")
        }
    }

    private var standingToggleCard: some View {
        Toggle(isOn: $standingOnly) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "figure.stand")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Standing only")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.Colors.primaryText)
                    Text("Skip floor exercises during the workday")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }
        }
        .tint(accentColor)
        .accessibilityIdentifier("swap_standing_only_toggle")
        .threeMustsCard()
    }

    private func alternativeCard(_ item: SwapAlternativeItem) -> some View {
        let ex = item.exercise
        let name = ex.localizedName(language: store.language)

        return Button {
            Haptics.impact(.medium)
            store.swapExercise(
                date: date,
                block: block,
                exerciseId: ex.id,
                standingOnly: standingOnly
            )
            onSwapped(ex)
            dismiss()
        } label: {
            HStack(spacing: Theme.Spacing.md) {
                CachedExerciseImage(
                    relativePath: ex.primaryThumbnailPath,
                    fallbackSymbol: Theme.Symbols.move,
                    accentColor: accentColor,
                    contentMode: .fill
                )
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text(name)
                        .font(.system(.headline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.Colors.primaryText)
                        .multilineTextAlignment(.leading)

                    WrappingFlowLayout(spacing: 6) {
                        if let load = ex.loadLabel(language: store.language) {
                            chip(text: load, foreground: accentTextColor, background: accentColor.opacity(0.14))
                        }
                        if ex.standing == true {
                            chip(text: L10n.string("Standing", language: store.language), foreground: Theme.Colors.primaryText, background: Theme.Colors.surfaceSubtle)
                        }
                        if ex.isUnilateral {
                            chip(text: L10n.string("L+R", language: store.language), foreground: Theme.Colors.primaryText, background: Theme.Colors.surfaceSubtle)
                        }
                    }

                    Text(item.reasonHint)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.Colors.secondaryText)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.Colors.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .threeMustsCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("swap_option_\(ex.id)")
    }

    private func chip(text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(background))
    }

    private func loadAlternatives() async {
        isLoading = true
        alternatives = await store.loadSwapAlternatives(
            date: date,
            block: block,
            standingOnly: standingOnly
        )
        isLoading = false
    }
}
