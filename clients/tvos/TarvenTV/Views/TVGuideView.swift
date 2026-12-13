import SwiftUI

/// Settings › About › Tarven Tour: the tour's pages, one at a time with Back and Next.
struct TVGuideView: View {
  @EnvironmentObject private var model: TVAppModel
  @Environment(\.dismiss) private var dismiss
  @State private var index = 0
  @FocusState private var focusedButton: GuideButton?

  private enum GuideButton: Hashable { case back, next }

  private var pages: [TVGuidePage] { TVGuide.pages(owner: model.session?.user.role == "owner") }

  var body: some View {
    let page = pages[min(index, pages.count - 1)]
    VStack(spacing: 34) {
      TarvenIcon(page.symbol, size: 84)
        .foregroundStyle(.tarvenAccentText)
        .frame(width: 180, height: 180)
        .background(
          .tarvenField,
          in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
            .strokeBorder(.tarvenLine, lineWidth: 1)
        }
        .accessibilityHidden(true)
      Text(page.title).font(TVType.pageTitle).foregroundStyle(.tarvenText).multilineTextAlignment(
        .center)
      Text(page.text).font(TVType.body).foregroundStyle(.tarvenTextMuted)
        .multilineTextAlignment(.center).frame(maxWidth: 1100)
      Text("\(index + 1) of \(pages.count)").font(TVType.caption).foregroundStyle(.tarvenTextMuted)
      HStack(spacing: 30) {
        Button("Back") {
          index = max(0, index - 1)
          if index == 0 { focusedButton = .next }
        }
        .buttonStyle(TVButtonStyle())
        .focusEffectDisabled()
        .disabled(index == 0)
        .focused($focusedButton, equals: .back)
        .accessibilityIdentifier("guide-back")
        Button(index == pages.count - 1 ? "Done" : "Next") {
          if index == pages.count - 1 { dismiss() } else { index += 1 }
        }
        .buttonStyle(TVButtonStyle(kind: .primary))
        .focusEffectDisabled()
        .focused($focusedButton, equals: .next)
        .accessibilityIdentifier("guide-next")
      }
      .focusSection()
    }
    .padding(TVDesign.pagePadding)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(TVDesign.canvas.ignoresSafeArea())
    .defaultFocus($focusedButton, .next)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("tarven-guide")
  }
}
