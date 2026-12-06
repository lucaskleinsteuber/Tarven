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
      Image(systemName: page.symbol)
        .font(.system(size: 96, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 200, height: 200)
        .background(
          LinearGradient(
            colors: [
              Color(red: 0.2, green: 0.26, blue: 0.62), Color(red: 0.05, green: 0.38, blue: 0.44),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing),
          in: RoundedRectangle(cornerRadius: 48, style: .continuous)
        )
        .accessibilityHidden(true)
      Text(page.title).font(.system(size: 48, weight: .bold)).multilineTextAlignment(.center)
      Text(page.text).font(.system(size: 28)).foregroundStyle(.secondary)
        .multilineTextAlignment(.center).frame(maxWidth: 1100)
      Text("\(index + 1) of \(pages.count)").font(.system(size: 24)).foregroundStyle(.secondary)
      HStack(spacing: 30) {
        Button("Back") {
          index = max(0, index - 1)
          if index == 0 { focusedButton = .next }
        }
        .disabled(index == 0)
        .focused($focusedButton, equals: .back)
        .accessibilityIdentifier("guide-back")
        Button(index == pages.count - 1 ? "Done" : "Next") {
          if index == pages.count - 1 { dismiss() } else { index += 1 }
        }
        .focused($focusedButton, equals: .next)
        .accessibilityIdentifier("guide-next")
      }
      .buttonStyle(TVButtonStyle())
      .focusSection()
    }
    .padding(80)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(TVDesign.canvas.ignoresSafeArea())
    .defaultFocus($focusedButton, .next)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("tarven-guide")
  }
}
