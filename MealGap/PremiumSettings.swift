import SwiftUI
import ActivityKit

struct ThemeSettingsView: View {
    let model: AppModel
    @State private var pendingTheme: MealTheme?
    @State private var preview: PremiumPreview?

    var body: some View {
        List(MealTheme.allCases) { theme in
            Button {
                if theme == .original || model.hasPro { model.setTheme(theme) }
                else if model.canPreview(.theme) { pendingTheme = theme; preview = .theme }
                else { model.paywall = true }
            } label: {
                HStack(spacing: 12) {
                    PremiumIcon(symbol: "paintpalette.fill", color: theme.accent)
                    Text(theme.title).foregroundStyle(Design.ink)
                    Spacer()
                    if model.theme == theme { Image(systemName: "checkmark").accessibilityHidden(true) }
                }
            }.accessibilityAddTraits(model.theme == theme ? .isSelected : [])
             .accessibilityIdentifier("theme.\(theme.rawValue)")
        }
        .navigationTitle(L.t("theme.title"))
        .premiumPreview($preview, model: model) { _ in
            if let pendingTheme { model.setTheme(pendingTheme) }
        }
    }
}

struct WidgetOptionsView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    var canDismiss = false
    @State private var preview: PremiumPreview?
    @State private var notice: String?

    var body: some View {
        List {
            Section {
                widgetRow("widget.default", symbol: "square", color: Design.accent)
                widgetOption(.home, key: "widget.home", symbol: "rectangle.grid.2x2", color: MealTheme.sage.accent)
                widgetOption(.lock, key: "widget.lock", symbol: "lock.rectangle", color: MealTheme.ocean.accent)
                widgetOption(.live, key: "widget.live", symbol: "timer", color: Design.accent)
            } footer: {
                Text(L.t("widget.instructions"))
            }
            if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle(L.t("widget.title"))
        .toolbar {
            if canDismiss {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("common.close")) { dismiss() } }
            }
        }
        .premiumPreview($preview, model: model) { feature in enablePreview(feature) }
    }

    private func widgetOption(_ widget: ExtraWidget, key: String, symbol: String, color: Color) -> some View {
        Button {
            if model.hasPro { notice = L.t(widget == .live ? "widget.liveDetail" : "widget.instructions") }
            else if model.canPreview(widget.feature) { preview = widget.feature }
            else { model.paywall = true }
        } label: { widgetRow(key, symbol: symbol, color: color) }
        .accessibilityIdentifier(key)
    }

    private func widgetRow(_ key: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
            PremiumIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 3) {
                Text(L.t(key)).font(.subheadline.weight(.semibold)).foregroundStyle(Design.ink)
                Text(L.t("\(key)Detail")).font(.footnote).foregroundStyle(Design.muted)
            }
        }.accessibilityElement(children: .combine)
    }

    private func enablePreview(_ feature: PremiumPreview) {
        if model.hasPro { notice = L.t("widget.instructions"); return }
        let widget: ExtraWidget
        switch feature {
        case .homeWidget: widget = .home
        case .lockWidget: widget = .lock
        case .liveActivity: widget = .live
        default: return
        }
        if widget == .live, !Launch.testing, !ActivityAuthorizationInfo().areActivitiesEnabled {
            notice = L.t("widget.liveDisabled")
            return
        }
        let now = Launch.now()
        guard let active = model.state.active, active.start <= now, now.timeIntervalSince(active.start) < 8 * 3600 else {
            notice = L.t("widget.previewNeedsTimer")
            return
        }
        Task {
            do {
                try await model.change(.previewWidget(widget, interval: active.id))
                model.consumePreview(feature)
                notice = L.t("widget.previewOn")
            } catch { notice = message(error) }
        }
    }
}

struct BooksView: View {
    let model: AppModel
    @State private var name = ""

    var body: some View {
        Form {
            Section {
                bookOption(nil, title: L.t("books.main"))
                ForEach(model.state.books ?? []) { book in bookOption(book.id, title: book.name) }
            } footer: {
                Text(L.t("books.detail"))
            }
            Section {
                if model.hasPro { TextField(L.t("books.name"), text: $name).accessibilityIdentifier("books.name") }
                Button(L.t("books.add")) { addBook() }.accessibilityIdentifier("books.add").disabled(model.busy)
            }
            if let fault = model.error { Text(fault).foregroundStyle(Design.accent) }
        }
        .navigationTitle(L.t("books.title"))
    }

    private func bookOption(_ id: UUID?, title: String) -> some View {
        let selected = model.state.selectedBook == id
        return Button { model.perform(.selectBook(id)) } label: {
            HStack {
                Text(title)
                Spacer()
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func addBook() {
        guard model.hasPro else { model.paywall = true; return }
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !title.isEmpty else { model.error = L.t("books.nameRequired"); return }
        Task {
            do {
                try await model.change(.createBook(MealBook(name: title)))
                name = ""
            } catch MealError.pro {}
            catch { model.error = message(error) }
        }
    }
}
