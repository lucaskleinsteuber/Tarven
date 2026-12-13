import AppKit
import SwiftUI

struct EditorDescriptionInput: View {
  @Environment(\.tarvenCorners) private var corners
  @Binding var text: String
  @State private var focused = false
  @Environment(\.tarvenContrast) private var contrast

  var body: some View {
    TextArea(text: $text, onFocus: { focused = $0 })
      .background(Color(nsColor: .textBackgroundColor))
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .overlay {
        RoundedRectangle(cornerRadius: corners.control)
          .stroke(
            focused ? Color.accentColor.opacity(0.8) : TarvenDesign.controlBorder(for: contrast),
            lineWidth: focused || contrast == .increased ? 1.5 : 0.5)
      }
  }

  private struct TextArea: NSViewRepresentable {
    @Binding var text: String
    let onFocus: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
      let scroll = NSScrollView()
      scroll.borderType = .noBorder
      scroll.drawsBackground = false
      scroll.hasVerticalScroller = true
      scroll.hasHorizontalScroller = false
      scroll.scrollerStyle = .overlay
      scroll.verticalScroller?.controlSize = .small
      let view = TextView()
      view.onFocus = onFocus
      view.delegate = context.coordinator
      view.isRichText = false
      view.allowsUndo = true
      view.drawsBackground = false
      view.font = .preferredFont(forTextStyle: .body)
      view.textColor = .labelColor
      view.textContainerInset = NSSize(width: 12, height: 12)
      view.isVerticallyResizable = true
      view.isHorizontallyResizable = false
      view.autoresizingMask = [.width]
      view.maxSize = NSSize(
        width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
      view.textContainer?.widthTracksTextView = true
      view.textContainer?.containerSize = NSSize(
        width: scroll.contentSize.width, height: .greatestFiniteMagnitude)
      let paragraph = NSMutableParagraphStyle()
      paragraph.lineSpacing = 4
      view.defaultParagraphStyle = paragraph
      view.setAccessibilityLabel("Description")
      view.setAccessibilityIdentifier("metadata-description")
      view.string = text
      scroll.documentView = view
      return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
      context.coordinator.text = $text
      guard let view = scroll.documentView as? TextView else { return }
      view.onFocus = onFocus
      // Preserve selection and native undo for ordinary typing; only replace external changes.
      if view.string != text { view.string = text }
    }

    final class TextView: NSTextView {
      var onFocus: ((Bool) -> Void)?
      override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result { onFocus?(true) }
        return result
      }
      override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        if result { onFocus?(false) }
        return result
      }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
      var text: Binding<String>
      init(text: Binding<String>) { self.text = text }
      func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView else { return }
        text.wrappedValue = view.string
      }
    }
  }
}

struct EditorImagePreview: View {
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenContrast) private var contrast
  let client: APIClient?
  let mediaId: UUID
  let selection: EditorArtwork?
  let width: CGFloat
  let height: CGFloat
  var circular = false
  @State private var image: NSImage?
  @State private var loading = false
  @State private var failed = false

  var body: some View {
    ZStack {
      TarvenDesign.canvasTop
      if let image {
        Image(nsImage: image).resizable().scaledToFill()
          .frame(width: width, height: height)
      } else if loading {
        ProgressView().controlSize(.small).accessibilityLabel("Loading image")
      } else if failed {
        VStack(spacing: 8) {
          Image(systemName: "exclamationmark.triangle").foregroundStyle(.tarvenTextMuted)
          Button("Retry") { Task { await load() } }.font(.tarven(.caption))
        }.accessibilityLabel("Image unavailable")
      } else {
        Image(systemName: circular ? "person.fill" : "photo")
          .font(.system(size: 28, weight: .light)).foregroundStyle(.tarvenTextMuted)
          .accessibilityLabel("No image selected")
      }
    }
    .frame(width: width, height: height)
    .clipShape(
      circular
        ? AnyShape(Circle())
        : AnyShape(RoundedRectangle(cornerRadius: corners.control, style: .continuous))
    )
    .overlay {
      if circular {
        Circle().stroke(
          TarvenDesign.cardStroke(for: contrast),
          lineWidth: TarvenDesign.strokeWidth(for: contrast))
      } else {
        RoundedRectangle(cornerRadius: corners.control, style: .continuous)
          .stroke(
            TarvenDesign.cardStroke(for: contrast),
            lineWidth: TarvenDesign.strokeWidth(for: contrast))
      }
    }
    .task(id: selection) { await load() }
  }

  private func load() async {
    image = nil
    failed = false
    guard let selection, let client else {
      loading = false
      return
    }
    loading = true
    do {
      let bytes = try await client.editorImage(id: mediaId, selection: selection)
      try Task.checkCancellation()
      guard let original = NSImage(data: bytes) else { throw APIClientError.invalidResponse }
      image = CropImage.render(original, crop: selection.crop, maximumDimension: 1024)
      loading = false
    } catch is CancellationError {
      return
    } catch {
      if !Task.isCancelled {
        loading = false
        failed = true
      }
    }
  }
}
