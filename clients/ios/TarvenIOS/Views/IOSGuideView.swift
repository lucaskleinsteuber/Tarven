import SwiftUI

/// Settings › About › Tarven tour: the tour's pages, swiped through.
struct IOSGuideView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.tarvenCorners) private var corners
  @State private var index = 0

  private var pages: [IOSGuidePage] { IOSGuide.pages(owner: model.session?.user.role == "owner") }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    TabView(selection: $index) {
      ForEach(Array(pages.enumerated()), id: \.element.id) { offset, page in
        IOSCenteredScrollView {
          VStack(spacing: 18) {
            TarvenIcon(page.symbol, size: 48)
              .foregroundStyle(.tarvenAccentText)
              .frame(width: 108, height: 108)
              .background(.tarvenField, in: shape)
              .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
              .accessibilityHidden(true)
            Text(page.title).font(IOSType.section).foregroundStyle(.tarvenText)
              .multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true)
            Text(page.text).font(IOSType.body).foregroundStyle(.tarvenTextMuted)
              .multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: 420)
          }
          .padding(.horizontal, 28)
          .padding(.top, 28)
          .padding(.bottom, 56)
        }
        .tag(offset)
      }
    }
    .tabViewStyle(.page(indexDisplayMode: .always))
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle("Tarven tour")
    .accessibilityIdentifier("tarven-guide")
  }
}
