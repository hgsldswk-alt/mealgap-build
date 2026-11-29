import StoreKit
import SwiftUI

enum MealTheme: String, CaseIterable, Identifiable {
    case original, sage, ocean
    var id: String { rawValue }
    var title: String { L.t("theme.\(rawValue)") }

    var accent: Color {
        switch self {
        case .original: Design.accent
        case .sage: Color(red: 0.26, green: 0.39, blue: 0.31)
        case .ocean: Color(red: 0.22, green: 0.35, blue: 0.48)
        }
    }

    var tint: Color {
        switch self {
        case .original: Design.tint
        case .sage: Color(red: 0.87, green: 0.92, blue: 0.86)
        case .ocean: Color(red: 0.87, green: 0.92, blue: 0.97)
        }
    }
}

struct PremiumIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 40, height: 40)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

extension View {
    @MainActor
    func premiumPreview(_ feature: Binding<PremiumPreview?>, model: AppModel,
                        use: @escaping (PremiumPreview) -> Void) -> some View {
        modifier(PremiumPreviewConfirmation(feature: feature, model: model, use: use))
    }
}

@MainActor
private struct PremiumPreviewConfirmation: ViewModifier {
    @Binding var feature: PremiumPreview?
    let model: AppModel
    let use: (PremiumPreview) -> Void
    @State private var confirmed: PremiumPreview?

    func body(content: Content) -> some View {
        content.sheet(item: $feature, onDismiss: useConfirmedFeature) { option in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(L.t("preview.title")).font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("preview.title")
                    Text(L.t(option == .theme ? "preview.theme" : "preview.detail"))
                        .foregroundStyle(Design.muted)
                    MealButton(key: "preview.use", id: "preview.\(option.rawValue).use",
                               primary: true, accent: model.theme.accent) {
                        confirmed = option
                        feature = nil
                    }
                    MealButton(key: "common.cancel", id: "preview.cancel", accent: model.theme.accent) {
                        feature = nil
                    }
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(Design.ink)
            .background(Design.paper.ignoresSafeArea())
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func useConfirmedFeature() {
        guard let option = confirmed else { return }
        confirmed = nil
        if model.hasPro || model.canPreview(option) { use(option) }
        else { model.paywall = true }
    }
}

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let model: AppModel
    var welcome = false

    private struct Benefit: Identifiable {
        let id: String
        let icon: String
        let color: Color
    }

    private let features = [
        Benefit(id: "pro.logs", icon: "clock.arrow.circlepath", color: Design.accent),
        Benefit(id: "pro.stats", icon: "chart.bar.xaxis", color: MealTheme.sage.accent),
        Benefit(id: "pro.exports", icon: "square.and.arrow.up", color: MealTheme.ocean.accent),
        Benefit(id: "pro.widgets", icon: "rectangle.grid.2x2", color: Design.accent),
        Benefit(id: "pro.alerts", icon: "bell.badge", color: MealTheme.sage.accent),
        Benefit(id: "pro.personal", icon: "paintpalette", color: MealTheme.ocean.accent),
        Benefit(id: "pro.books", icon: "books.vertical", color: Design.accent),
    ]
    private let tiers = [
        ("pro.records", "pro.recordLimit", "pro.unlimited"),
        ("history.title", "pro.recent", "history.full"),
        ("templates.title", "pro.templateLimit", "pro.unlimited"),
        ("widget.title", "widget.default", "pro.allWidgets"),
        ("settings.reminder", "pro.basic", "pro.multiple"),
        ("books.title", "pro.oneBook", "pro.multipleBooks"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                comparison
                VStack(spacing: 14) {
                    ForEach(features) { feature in
                        HStack(alignment: .center, spacing: 12) {
                            PremiumIcon(symbol: feature.icon, color: feature.color)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(L.t(feature.id)).font(.subheadline.bold())
                                Text(L.t("\(feature.id).detail")).font(.footnote).foregroundStyle(Design.muted)
                            }.accessibilityElement(children: .combine)
                            Spacer(minLength: 0)
                        }
                    }
                }.padding(16).background(Design.surface, in: RoundedRectangle(cornerRadius: 20))
                if textSize.isAccessibilitySize { purchaseControls }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Design.ink)
        .background(Design.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize {
                purchaseControls.padding(.horizontal, 20).padding(.top, 10)
                    .background(Design.paper)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if welcome { model.welcomePaywall = false }
                    else { dismiss() }
                } label: {
                    Label(L.t(welcome ? "pro.continue" : "common.close"), systemImage: "xmark")
                        .font(.subheadline.weight(.semibold)).padding(.vertical, 8)
                }.accessibilityIdentifier("pro.close")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadProducts() }
    }

    private var hero: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) { heroArt; heroText }
            } else {
                HStack(alignment: .center, spacing: 16) { heroText; Spacer(minLength: 0); heroArt }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(colors: [Design.accent, Color(red: 0.53, green: 0.31, blue: 0.22)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Design.accent.opacity(0.15), radius: 12, y: 4)
        }
        .foregroundStyle(.white)
    }

    private var heroText: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("pro.title")).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(L.t("pro.headline")).font(.subheadline)
            if model.legacyDays > 0 {
                Text(L.f("pro.remaining", model.legacyDays)).font(.footnote.weight(.semibold))
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var heroArt: some View {
        ZStack(alignment: .bottomTrailing) {
            Circle().fill(Color.white.opacity(0.13)).frame(width: 74, height: 74)
                .overlay {
                    Circle().trim(from: 0, to: 0.73).stroke(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(5)
                    Image(systemName: "fork.knife").font(.system(size: 27, weight: .medium))
                }
            Image(systemName: "clock.fill").font(.system(size: 20))
                .padding(7).background(Design.accent, in: Circle()).offset(x: 6, y: 5)
        }.accessibilityHidden(true)
    }

    private var comparison: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(tiers.indices, id: \.self) { index in
                        let (title, free, premium) = tiers[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L.t(title)).fontWeight(.bold)
                            LabeledContent(L.t("pro.free"), value: L.t(free))
                            LabeledContent(L.t("pro.premium"), value: L.t(premium)).foregroundStyle(Design.accent)
                        }
                    }
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: 9, verticalSpacing: 10) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                        Text(L.t("pro.free")).fontWeight(.semibold)
                        Text(L.t("pro.premium")).fontWeight(.bold).foregroundStyle(Design.accent)
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(tiers.indices, id: \.self) { index in
                        let (title, free, premium) = tiers[index]
                        GridRow {
                            Text(L.t(title)).fontWeight(.semibold)
                            Text(L.t(free)).foregroundStyle(Design.muted)
                            Text(L.t(premium)).foregroundStyle(Design.accent)
                        }
                    }
                }
            }
        }
        .font(.footnote)
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Design.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Design.line))
    }

    private var purchaseControls: some View {
        VStack(spacing: 5) {
            if model.entitlement?.purchasedPro == true {
                Label(L.t("pro.owned"), systemImage: "checkmark.seal.fill").font(.headline).frame(minHeight: 52)
            } else if let product = model.product {
                Button { Task { await model.purchase(product) } } label: { buyLabel(product.displayPrice) }
                    .buttonStyle(.plain).accessibilityIdentifier("pro.buy").disabled(model.storeBusy)
            } else if Launch.testing {
                buyLabel("$2.99")
            } else if model.storeBusy {
                ProgressView().frame(minHeight: 52)
            } else {
                Button(L.t("pro.retry")) { Task { await model.loadProducts() } }
                    .font(.headline).frame(minHeight: 52).accessibilityIdentifier("pro.retry")
            }
            Text(L.t("pro.noSubscription")).font(.caption).foregroundStyle(Design.muted)
            Button(L.t("pro.restore")) { Task { await model.restore() } }
                .font(.footnote.weight(.semibold)).frame(minHeight: 44)
                .accessibilityIdentifier("pro.restore").disabled(model.storeBusy)
            if let notice = model.notice { Text(notice).font(.footnote).foregroundStyle(Design.muted) }
            if let fault = model.error { Text(fault).font(.footnote).foregroundStyle(Design.accent) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private func buyLabel(_ price: String) -> some View {
        VStack(spacing: 3) {
            Label(L.f("pro.buy", price), systemImage: "lock.open").font(.headline)
                .accessibilityIdentifier(Launch.testing ? "pro.testPrice" : "pro.price")
            Text(L.t("pro.forever")).font(.caption.weight(.medium))
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 52)
        .foregroundStyle(.white)
        .background(Design.accent, in: RoundedRectangle(cornerRadius: 14))
    }
}
