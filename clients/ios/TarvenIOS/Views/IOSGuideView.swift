import SwiftUI

/// Settings › About › Tarven Tour: the tour's pages, swiped through.
struct IOSGuideView: View {
  @EnvironmentObject private var model: IOSAppModel
  @State private var index = 0

  private var pages: [IOSGuidePage] { IOSGuide.pages(owner: model.session?.user.role == "owner") }

  var body: some View {
    TabView(selection: $index) {
      ForEach(Array(pages.enumerated()), id: \.element.id) { offset, page in
        VStack(spacing: 18) {
          Image(systemName: page.symbol)
            .font(.system(size: 52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 108, height: 108)
            .background(
              LinearGradient(
                colors: [
                  Color(red: 0.2, green: 0.26, blue: 0.62),
                  Color(red: 0.05, green: 0.38, blue: 0.44),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing),
              in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .accessibilityHidden(true)
          Text(page.title).font(.title2.weight(.bold)).multilineTextAlignment(.center)
          Text(page.text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .frame(maxWidth: 420)
        }
        .padding(28)
        .tag(offset)
      }
    }
    .tabViewStyle(.page(indexDisplayMode: .always))
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle("Tarven Tour")
    .accessibilityIdentifier("tarven-guide")
  }
}
