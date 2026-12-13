import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class MetadataDraft: ObservableObject {
  @Published var document: MediaEditorDocument?
  @Published var values = MediaEditorValues()
  @Published var overrides: Set<String> = []
  @Published var year = ""
  @Published var runtime = ""
  @Published var source: String?
  @Published var busy = false
  @Published var error: String?
  var uploads: [UUID] = []

  var dirty: Bool {
    guard let document else { return false }
    return values != document.values || overrides != Set(document.overrideFields)
      || source != nil || year != document.values.releaseYear.map(String.init) ?? ""
      || runtime != document.values.runtimeMinutes.map(String.init) ?? ""
  }
  var validationErrors: [String: String] {
    var errors: [String: String] = [:]
    if values.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      errors["title"] = "Enter a title."
    }
    if !year.isEmpty && Int(year).map({ (1800...3000).contains($0) }) != true {
      errors["releaseYear"] = "Enter a year from 1800 to 3000, or leave it empty."
    }
    if !runtime.isEmpty && Int(runtime).map({ (1...14400).contains($0) }) != true {
      errors["runtimeMinutes"] = "Enter 1–14,400 minutes, or leave it empty."
    }
    if values.credits.contains(where: { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }) {
      errors["credits"] = "Enter a name for every person, or remove the empty entry."
    }
    return errors
  }
  var valid: Bool { validationErrors.isEmpty }
  func load(_ document: MediaEditorDocument) {
    self.document = document
    values = document.values
    overrides = Set(document.overrideFields)
    year = values.releaseYear.map(String.init) ?? ""
    runtime = values.runtimeMinutes.map(String.init) ?? ""
    source = nil
    error = nil
  }
  func binding<Value>(_ key: WritableKeyPath<MediaEditorValues, Value>, field: String) -> Binding<
    Value
  > {
    Binding(
      get: { self.values[keyPath: key] },
      set: {
        self.values[keyPath: key] = $0
        self.overrides.insert(field)
      })
  }
  func text(_ key: WritableKeyPath<MediaEditorValues, String?>, field: String) -> Binding<String> {
    Binding(
      get: { self.values[keyPath: key] ?? "" },
      set: {
        self.values[keyPath: key] = $0
        self.overrides.insert(field)
      })
  }
  func automatic(_ field: String) {
    guard let value = document?.automaticValues else { return }
    switch field {
    case "title": values.title = value.title
    case "releaseYear":
      values.releaseYear = value.releaseYear
      year = value.releaseYear.map(String.init) ?? ""
    case "overview": values.overview = value.overview
    case "runtimeMinutes":
      values.runtimeMinutes = value.runtimeMinutes
      runtime = value.runtimeMinutes.map(String.init) ?? ""
    case "fsk": values.fskAge = value.fskAge
    case "genres": values.genres = value.genres
    case "studios": values.studios = value.studios
    case "country": values.country = value.country
    case "credits": values.credits = value.credits
    case "poster": values.poster = value.poster
    case "backdrop": values.backdrop = value.backdrop
    default: break
    }
    overrides.remove(field)
  }
}

struct MetadataEditorSheet: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @StateObject private var draft = MetadataDraft()
  let metadata: MediaMetadataSummary
  let onSaved: () async -> Void
  @State private var discard = false
  @State private var reloadConfirmation = false
  @State private var filePicker = false
  @State private var cropTarget: MetadataCropTarget?
  @State private var matchMetadata: MediaMetadataSummary?
  @State private var matchConfirmation = false
  // A series lists everyone who ever worked on it (Better Call Saul: about 600). The editor shows
  // the first 50 and finds anyone by name; each row loads its photo only when it is built (audit M1).
  @State private var peopleShown = MetadataEditorSheet.peoplePage
  @State private var personQuery = ""
  /// The person whose card is being dragged by its handle.
  @State private var draggedPerson: UUID?
  static let peoplePage = 50
  init(
    metadata: MediaMetadataSummary, onSaved: @escaping () async -> Void,
    previewDocument: MediaEditorDocument? = nil
  ) {
    self.metadata = metadata
    self.onSaved = onSaved
    let state = MetadataDraft()
    if let previewDocument { state.load(previewDocument) }
    _draft = StateObject(wrappedValue: state)
  }
  private var client: APIClient? { model.profile.map(APIClient.init(profile:)) }

  var body: some View {
    VStack(spacing: 0) {
      editorHeader
      if draft.document != nil {
        ScrollView {
          MetadataEditorSectionsView(
            draft: draft,
            metadata: metadata,
            client: client,
            peopleShown: $peopleShown,
            personQuery: $personQuery,
            draggedPerson: $draggedPerson,
            filePicker: $filePicker,
            matchConfirmation: $matchConfirmation,
            onOpenMatchEditor: { Task { await openMatchEditor() } },
            onChooseImage: { field, person in
              Task { await chooseImage(field: field, person: person) }
            },
            onRecrop: { selection, field, person in
              Task { await recrop(selection, field: field, person: person) }
            },
            onSetArtwork: { selection, field, person in
              setArtwork(selection, field: field, person: person)
            }
          )
          .padding(24)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic, axes: .vertical)
        .accessibilityIdentifier("metadata-editor-scroll")
        .tarvenOverlayScrollbars()
        .disabled(draft.busy)
      } else {
        TarvenDelayedProgress()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityLabel("Loading editor")
      }
      if let error = draft.error {
        ErrorBanner(
          message: error,
          retry: {
            if draft.dirty { reloadConfirmation = true } else { Task { await load() } }
          },
          retryLabel: "Reload",
          retryDisabled: draft.busy,
          inline: true
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
      }
      Divider()
      HStack(spacing: 10) {
        Text("Manual changes survive scans and provider refreshes.").font(.tarven(.caption))
          .foregroundStyle(
            .secondary)
        Spacer()
        if draft.busy { ProgressView().controlSize(.small) }
        Button("Cancel", action: cancel)
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .keyboardShortcut(.cancelAction).disabled(draft.busy)
        Button("Save") { Task { await save() } }.keyboardShortcut(.defaultAction)
          .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true)).disabled(
            !draft.valid || draft.busy || draft.document == nil)
      }.padding(16)
    }
    .frame(
      minWidth: 720, idealWidth: 940, maxWidth: .infinity,
      minHeight: 520,
      idealHeight: TarvenSheetLayout.clampedHeight(
        ideal: 720, minimum: 520, visibleScreenHeight: TarvenSheetLayout.currentVisibleScreenHeight
      ),
      maxHeight: .infinity
    )
    .background(TarvenDesign.canvas)
    .interactiveDismissDisabled(draft.dirty || draft.busy)
    // A container, so the editor's own controls keep their identifiers.
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("metadata-editor")
    .task { if draft.document == nil { await load() } }
    .modifier(
      MetadataEditorDialogsModifier(
        draft: draft,
        metadata: metadata,
        client: client,
        discard: $discard,
        reloadConfirmation: $reloadConfirmation,
        matchConfirmation: $matchConfirmation,
        matchMetadata: $matchMetadata,
        filePicker: $filePicker,
        cropTarget: $cropTarget,
        onDiscardUploads: discardUploads,
        onDismiss: { dismiss() },
        onReload: { await load() },
        onOpenMatchEditor: { await openMatchEditor() },
        onSetArtwork: { selection, field, person in
          setArtwork(selection, field: field, person: person)
        }))
  }

  private var editorHeader: some View {
    HStack(alignment: .center, spacing: 20) {
      EditorImagePreview(
        client: client, mediaId: metadata.mediaId, selection: draft.values.poster,
        width: 64, height: 96
      )
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 7) {
        Text("Edit metadata").font(.tarven(.title2, emphasized: true))
        Text(draft.values.title.isEmpty ? metadata.title : draft.values.title)
          .font(.tarven(.headline)).lineLimit(2)
        Text("Changes apply to this title. Your video files stay in place.")
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
      }
      Spacer(minLength: 12)
      if draft.dirty {
        Label("Unsaved changes", systemImage: "circle.fill")
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      }
    }
    .padding(24)
  }

  private func setArtwork(_ selection: EditorArtwork?, field: String, person: UUID? = nil) {
    if let person, let index = draft.values.credits.firstIndex(where: { $0.id == person }) {
      draft.values.credits[index].profile = selection
    } else if field == "poster" {
      draft.values.poster = selection
    } else if field == "backdrop" {
      draft.values.backdrop = selection
    }
    draft.overrides.insert(field)
  }
  private func chooseImage(field: String, person: UUID? = nil) async {
    guard let client else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.jpeg, .png, .heic]
    panel.allowsMultipleSelection = false
    guard await panel.begin() == .OK, let url = panel.url else { return }
    draft.busy = true
    defer { draft.busy = false }
    do {
      let bytes = try EditorImageImport.png(url: url)
      let upload = try await client.uploadEditorImage(id: metadata.mediaId, png: bytes)
      draft.uploads.append(upload.id)
      guard let image = NSImage(data: bytes) else { throw APIClientError.invalidResponse }
      cropTarget = MetadataCropTarget(
        field: field, person: person, selection: EditorArtwork(uploadId: upload.id), image: image)
    } catch { draft.error = error.localizedDescription }
  }
  private func recrop(_ selection: EditorArtwork?, field: String, person: UUID? = nil) async {
    guard let client, let selection else { return }
    draft.busy = true
    defer { draft.busy = false }
    do {
      guard
        let image = NSImage(
          data: try await client.editorImage(id: metadata.mediaId, selection: selection))
      else { throw APIClientError.invalidResponse }
      cropTarget = MetadataCropTarget(
        field: field, person: person, selection: selection, image: image)
    } catch { draft.error = error.localizedDescription }
  }
  private func openMatchEditor() async {
    guard model.canEditMetadata, let profile = model.profile else { return }
    draft.busy = true
    defer { draft.busy = false }
    do {
      let current = try await APIClient(profile: profile).mediaMetadata(id: metadata.mediaId)
      guard model.profile == profile, model.canEditMetadata else { return }
      matchMetadata = current
    } catch {
      guard model.profile == profile, !(error is CancellationError) else { return }
      draft.error = error.localizedDescription
    }
  }
  private func load() async {
    guard let client else { return }
    draft.busy = true
    defer { draft.busy = false }
    do { draft.load(try await client.mediaEditor(id: metadata.mediaId)) } catch {
      draft.error = error.localizedDescription
    }
  }
  private func save() async {
    guard draft.valid, model.canEditMetadata, let client, let document = draft.document else {
      return
    }
    draft.busy = true
    defer { draft.busy = false }
    do {
      let saved = try await client.saveMediaEditor(
        id: metadata.mediaId,
        request: SaveMediaEditorRequest(
          revision: document.revision, values: draft.values,
          overrideFields: draft.overrides.sorted(), relativeSourcePath: draft.source))
      draft.load(saved)
    } catch {
      draft.error = error.localizedDescription
      return
    }
    // The server has the changes now: a library refresh failing afterwards is no save failure,
    // so the sheet closes and the library's own banner offers Try Again.
    do {
      try await model.refresh()
    } catch is CancellationError {
    } catch {
      model.errorMessage = "Saved. The library couldn't be updated. \(error.localizedDescription)"
    }
    await onSaved()
    discardUploads()
    dismiss()
  }
  private func cancel() {
    if draft.dirty {
      discard = true
    } else {
      discardUploads()
      dismiss()
    }
  }
  private func discardUploads() {
    guard let client else { return }
    let uploads = draft.uploads
    Task {
      for id in uploads { try? await client.discardEditorImage(id: metadata.mediaId, upload: id) }
    }
  }
}

private struct EditorTagList: View {
  @Binding var values: [String]
  let placeholder: String
  @State private var entry = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(Array(values.enumerated()), id: \.offset) { index, value in
        HStack {
          TextField(
            placeholder,
            text: Binding(
              get: { index < values.count ? values[index] : "" },
              set: { if index < values.count { values[index] = $0 } }))
          Button(role: .destructive) {
            guard values.indices.contains(index) else { return }
            values.remove(at: index)
          } label: {
            Image(systemName: "minus.circle")
          }
          .buttonStyle(.borderless)
          .help("Remove \(value)")
          .accessibilityLabel("Remove \(value)")
        }
      }
      HStack {
        TextField(placeholder, text: $entry).onSubmit(add)
        Button("Add", action: add).disabled(
          entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.textFieldStyle(.roundedBorder)
  }
  private func add() {
    let clean = entry.trimmingCharacters(in: .whitespacesAndNewlines)
    if !clean.isEmpty
      && !values.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame })
    {
      values.append(clean)
    }
    entry = ""
  }
}

enum EditorImageImport {
  static func png(url: URL) throws -> Data {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let info = try url.resourceValues(forKeys: [.fileSizeKey])
    guard (info.fileSize ?? Int.max) <= 20 * 1024 * 1024,
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetCount(source) == 1,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0, Int64(width) * Int64(height) <= 24_000_000,
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ] as CFDictionary)
    else {
      throw APIClientError.serverRejected(
        code: "invalid_image",
        message: "Choose a JPEG, PNG or HEIC image up to 20 MB and 24 megapixels.")
    }
    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        data, UTType.png.identifier as CFString, 1, nil)
    else { throw APIClientError.invalidResponse }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination), data.length <= 20 * 1024 * 1024 else {
      throw APIClientError.serverRejected(
        code: "image_too_large", message: "The decoded image is too large. Select a smaller image.")
    }
    return data as Data
  }
}

enum CropImage {
  @MainActor static func rotated(_ image: NSImage, degrees: Int) -> NSImage {
    guard degrees != 0 else { return image }
    guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
      return image
    }
    let width = degrees % 180 == 0 ? source.width : source.height
    let height = degrees % 180 == 0 ? source.height : source.width
    guard let context = bitmap(width: width, height: height) else { return image }
    context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
    context.rotate(by: -CGFloat(degrees) * .pi / 180)
    context.draw(
      source,
      in: CGRect(
        x: -CGFloat(source.width) / 2, y: -CGFloat(source.height) / 2,
        width: CGFloat(source.width), height: CGFloat(source.height)))
    guard let result = context.makeImage() else { return image }
    let logicalSize =
      degrees % 180 == 0
      ? image.size
      : CGSize(width: image.size.height, height: image.size.width)
    return NSImage(cgImage: result, size: logicalSize)
  }
  @MainActor static func render(_ image: NSImage, crop: ArtworkCrop?, maximumDimension: Int? = nil)
    -> NSImage
  {
    let oriented = rotated(image, degrees: crop?.rotation ?? 0)
    var logicalSize = CGSize(
      width: oriented.size.width * (crop?.width ?? 1),
      height: oriented.size.height * (crop?.height ?? 1))
    guard var result = oriented.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
      return image
    }
    if let crop {
      let rect = CGRect(
        x: CGFloat(result.width) * crop.x, y: CGFloat(result.height) * crop.y,
        width: CGFloat(result.width) * crop.width, height: CGFloat(result.height) * crop.height)
      guard let selected = result.cropping(to: rect) else { return image }
      result = selected
    }
    if let maximumDimension, max(result.width, result.height) > maximumDimension {
      let scale = Double(maximumDimension) / Double(max(result.width, result.height))
      let width = max(1, Int(Double(result.width) * scale))
      let height = max(1, Int(Double(result.height) * scale))
      if let context = bitmap(width: width, height: height) {
        context.interpolationQuality = .high
        context.draw(result, in: CGRect(x: 0, y: 0, width: width, height: height))
        if let small = context.makeImage() { result = small }
      }
    }
    if let maximumDimension, max(logicalSize.width, logicalSize.height) > CGFloat(maximumDimension)
    {
      let scale = CGFloat(maximumDimension) / max(logicalSize.width, logicalSize.height)
      logicalSize = CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
    }
    return NSImage(cgImage: result, size: logicalSize)
  }
  private static func bitmap(width: Int, height: Int) -> CGContext? {
    CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }
}

private struct ServerVideoPicker: View {
  private struct ListingKey: Equatable {
    let path: String
    let attempt: Int
  }

  @Environment(\.dismiss) private var dismiss
  let client: APIClient
  let mediaId: UUID
  let onSelect: (String) -> Void
  @State private var listing: ServerFileListing?
  @State private var error: String?
  @State private var path = "."
  @State private var attempt = 0
  var body: some View {
    TarvenSheet(
      title: "Choose server video",
      subtitle: "Pick the file on the server that this title plays.",
      symbol: "film",
      errorMessage: error,
      retry: { attempt += 1 },
      onCancel: { dismiss() },
      leading: {
        Text("Only files in this title's server storage are available.").font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
      }
    ) {
      VStack(alignment: .leading, spacing: 16) {
        Text("Storage location / \(path)").font(TarvenType.mono)
        Button("Parent folder", systemImage: "arrow.up") {
          path = (path as NSString).deletingLastPathComponent
          if path.isEmpty { path = "." }
        }.disabled(path == ".")
        List(listing?.entries ?? []) { entry in
          Button {
            if entry.isDirectory { path = entry.relativePath } else { onSelect(entry.relativePath) }
          } label: {
            Label(entry.name, systemImage: entry.isDirectory ? "folder" : "film").frame(
              maxWidth: .infinity, alignment: .leading)
          }.buttonStyle(.plain)
        }
        .scrollContentBackground(.hidden)
      }
      .padding(20)
    }
    .tarvenSheetFrame(minWidth: 580, idealWidth: 650, minHeight: 460, idealHeight: 550)
    .task(id: ListingKey(path: path, attempt: attempt)) {
      do {
        listing = try await client.editorFiles(id: mediaId, path: path)
        error = nil
      } catch is CancellationError {
      } catch {
        listing = nil
        self.error = error.localizedDescription
      }
    }
  }
}

/// Moves the dragged person's card as the pointer passes the others in Edit Metadata › Cast & Crew.
private struct CreditDropDelegate: DropDelegate {
  let target: UUID
  @Binding var credits: [EditorCredit]
  @Binding var dragged: UUID?
  var reduceMotion: Bool = false
  let changed: () -> Void

  func dropEntered(info: DropInfo) {
    guard let dragged, dragged != target,
      let from = credits.firstIndex(where: { $0.id == dragged }),
      let to = credits.firstIndex(where: { $0.id == target })
    else { return }
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
      credits.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
    }
    changed()
  }

  func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

  func performDrop(info: DropInfo) -> Bool {
    dragged = nil
    return true
  }
}

private struct MetadataCropTarget: Identifiable {
  let id = UUID()
  let field: String
  let person: UUID?
  let selection: EditorArtwork
  let image: NSImage
  var ratio: Double { person != nil ? 1 : field == "poster" ? 2.0 / 3 : 16.0 / 9 }
}

private struct MetadataEditorDialogsModifier: ViewModifier {
  @EnvironmentObject private var model: AppModel
  @ObservedObject var draft: MetadataDraft
  let metadata: MediaMetadataSummary
  let client: APIClient?
  @Binding var discard: Bool
  @Binding var reloadConfirmation: Bool
  @Binding var matchConfirmation: Bool
  @Binding var matchMetadata: MediaMetadataSummary?
  @Binding var filePicker: Bool
  @Binding var cropTarget: MetadataCropTarget?
  let onDiscardUploads: () -> Void
  let onDismiss: () -> Void
  let onReload: () async -> Void
  let onOpenMatchEditor: () async -> Void
  let onSetArtwork: (EditorArtwork?, String, UUID?) -> Void

  func body(content: Content) -> some View {
    content
      .alert("Discard unsaved changes?", isPresented: $discard) {
        Button("Keep editing", role: .cancel) {}
        Button("Discard", role: .destructive) {
          onDiscardUploads()
          onDismiss()
        }
      } message: {
        Text("Your existing metadata and images have not been changed.")
      }
      .alert("Reload and discard this draft?", isPresented: $reloadConfirmation) {
        Button("Keep editing", role: .cancel) {}
        Button("Reload", role: .destructive) { Task { await onReload() } }
      } message: {
        Text(
          "Another device may have changed this title. Copy any changes you want to keep before reloading."
        )
      }
      .alert("Discard this draft to find a match?", isPresented: $matchConfirmation) {
        Button("Keep editing", role: .cancel) {}
        Button("Discard draft and find match", role: .destructive) {
          if let document = draft.document { draft.load(document) }
          Task { await onOpenMatchEditor() }
        }
      } message: {
        Text("Saved manual changes stay in place. Unsaved changes in this form will be discarded.")
      }
      .sheet(item: $matchMetadata) { current in
        MetadataMatchSheet(metadata: current) { await onReload() }.environmentObject(model)
      }
      .sheet(isPresented: $filePicker) {
        if let client {
          ServerVideoPicker(client: client, mediaId: metadata.mediaId) {
            draft.source = $0
            filePicker = false
          }
        }
      }
      .sheet(item: $cropTarget) { target in
        ArtworkCropSheet(
          image: target.image, ratio: target.ratio, roundPreview: target.person != nil,
          initial: target.selection.crop
        ) { crop in
          var selection = target.selection
          selection.crop = crop
          onSetArtwork(selection, target.field, target.person)
          cropTarget = nil
        }
      }
  }
}

private struct MetadataEditorSectionsView: View {
  @ObservedObject var draft: MetadataDraft
  let metadata: MediaMetadataSummary
  let client: APIClient?
  @Binding var peopleShown: Int
  @Binding var personQuery: String
  @Binding var draggedPerson: UUID?
  @Binding var filePicker: Bool
  @Binding var matchConfirmation: Bool
  let onOpenMatchEditor: () -> Void
  let onChooseImage: (String, UUID?) -> Void
  let onRecrop: (EditorArtwork?, String, UUID?) -> Void
  let onSetArtwork: (EditorArtwork?, String, UUID?) -> Void

  var body: some View {
    LazyVStack(alignment: .leading, spacing: TarvenDesign.sectionSpacing) {
      MetadataBasicsSectionsView(draft: draft)
      MetadataPeopleSectionView(
        draft: draft,
        metadata: metadata,
        client: client,
        peopleShown: $peopleShown,
        personQuery: $personQuery,
        draggedPerson: $draggedPerson,
        onChooseImage: onChooseImage,
        onRecrop: onRecrop,
        onSetArtwork: onSetArtwork
      )
      MetadataMediaAndSourceSectionsView(
        draft: draft,
        metadata: metadata,
        client: client,
        filePicker: $filePicker,
        matchConfirmation: $matchConfirmation,
        onOpenMatchEditor: onOpenMatchEditor,
        onChooseImage: onChooseImage,
        onRecrop: onRecrop,
        onSetArtwork: onSetArtwork
      )
    }
  }
}

private struct MetadataAutomaticButton: View {
  @Environment(\.tarvenContrast) private var contrast
  @ObservedObject var draft: MetadataDraft
  let field: String

  var body: some View {
    let isOverridden = draft.overrides.contains(field)
    Button("Use automatic value") { draft.automatic(field) }
      .font(.tarven(.caption))
      .buttonStyle(.borderless)
      .foregroundStyle(isOverridden ? Color.accentColor : TarvenDesign.subtleText(for: contrast))
      .disabled(!isOverridden)
  }
}

private struct MetadataFieldBox<Content: View>: View {
  @ObservedObject var draft: MetadataDraft
  let title: String
  let key: String
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(title).font(.tarven(.headline))
        Spacer()
        MetadataAutomaticButton(draft: draft, field: key)
      }
      content()
      if let error = draft.validationErrors[key] {
        Label(error, systemImage: "exclamationmark.circle")
          .font(.tarven(.caption)).foregroundStyle(.red).fixedSize(
            horizontal: false, vertical: true)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct MetadataBasicsSectionsView: View {
  @ObservedObject var draft: MetadataDraft

  var body: some View {
    Group {
      TarvenSettingsSection("Title and year", symbol: "textformat") {
        VStack(alignment: .leading, spacing: 18) {
          MetadataFieldBox(draft: draft, title: "Title", key: "title") {
            TextField("Title", text: draft.binding(\.title, field: "title"))
              .accessibilityIdentifier("metadata-title")
          }
          HStack(alignment: .top, spacing: 24) {
            MetadataFieldBox(draft: draft, title: "Release year", key: "releaseYear") {
              TextField(
                "Not specified",
                text: Binding(
                  get: { draft.year },
                  set: {
                    draft.year = $0
                    draft.values.releaseYear = Int($0)
                    draft.overrides.insert("releaseYear")
                  }))
            }
            MetadataFieldBox(draft: draft, title: "FSK", key: "fsk") {
              Picker("FSK", selection: draft.binding(\.fskAge, field: "fsk")) {
                Text("Not specified").tag(Int?.none)
                ForEach([0, 6, 12, 16, 18], id: \.self) { Text("FSK \($0)").tag(Optional($0)) }
              }.labelsHidden()
            }
            if draft.document?.kind == .movie {
              MetadataFieldBox(draft: draft, title: "Runtime in minutes", key: "runtimeMinutes") {
                TextField(
                  "Not specified",
                  text: Binding(
                    get: { draft.runtime },
                    set: {
                      draft.runtime = $0
                      draft.values.runtimeMinutes = Int($0)
                      draft.overrides.insert("runtimeMinutes")
                    }))
              }
            }
          }
        }.textFieldStyle(.roundedBorder)
      }
      TarvenSettingsSection("Overview", symbol: "text.alignleft") {
        MetadataFieldBox(draft: draft, title: "Overview", key: "overview") {
          EditorDescriptionInput(text: draft.text(\.overview, field: "overview"))
            .frame(minHeight: 150, idealHeight: 180, maxHeight: 230)
        }
      }
      TarvenSettingsSection("Genres", symbol: "tag") {
        MetadataFieldBox(draft: draft, title: "Genres", key: "genres") {
          EditorTagList(values: draft.binding(\.genres, field: "genres"), placeholder: "Add genre")
        }
      }
      TarvenSettingsSection("Production and release", symbol: "building.2") {
        VStack(alignment: .leading, spacing: 24) {
          MetadataFieldBox(draft: draft, title: "Studios", key: "studios") {
            EditorTagList(
              values: draft.binding(\.studios, field: "studios"), placeholder: "Add studio")
          }
          MetadataFieldBox(draft: draft, title: "Country of origin", key: "country") {
            TextField("One country", text: draft.text(\.country, field: "country"))
          }
          Text(
            "Choose one country. Foreign content ratings are not automatically converted to FSK."
          )
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
        }.textFieldStyle(.roundedBorder)
      }
    }
  }
}

private struct MetadataPeopleSectionView: View {
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenContrast) private var contrast
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @ObservedObject var draft: MetadataDraft
  let metadata: MediaMetadataSummary
  let client: APIClient?
  @Binding var peopleShown: Int
  @Binding var personQuery: String
  @Binding var draggedPerson: UUID?
  let onChooseImage: (String, UUID?) -> Void
  let onRecrop: (EditorArtwork?, String, UUID?) -> Void
  let onSetArtwork: (EditorArtwork?, String, UUID?) -> Void

  private var shownPeople: [(offset: Int, element: EditorCredit)] {
    let all = Array(draft.values.credits.enumerated())
    let query = personQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    guard query.isEmpty else {
      return all.filter { entry in
        [entry.element.name, entry.element.character ?? "", entry.element.job ?? ""]
          .contains { $0.localizedCaseInsensitiveContains(query) }
      }
    }
    return Array(all.prefix(peopleShown))
  }

  var body: some View {
    TarvenSettingsSection("Cast and crew", symbol: "person.2") {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text("Changes apply to this title only.").foregroundStyle(.tarvenTextMuted)
          Spacer()
          MetadataAutomaticButton(draft: draft, field: "credits")
          Button("Add person", systemImage: "plus") {
            draft.values.credits.append(EditorCredit(id: UUID(), name: "", department: "Acting"))
            draft.overrides.insert("credits")
            personQuery = ""
            peopleShown = max(peopleShown, draft.values.credits.count)
          }
        }
        if draft.values.credits.count > MetadataEditorSheet.peoplePage {
          TextField(
            "Find a person", text: $personQuery, prompt: Text("Find a person by name or role")
          )
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("metadata-person-search")
        }
        ForEach(shownPeople, id: \.element.id) { index, person in
          HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 12) {
              EditorImagePreview(
                client: client, mediaId: metadata.mediaId, selection: person.profile,
                width: 96, height: 96, circular: true
              )
              Menu("Photo") {
                Button("Choose image…") { onChooseImage("credits", person.id) }
                Button("Crop…") { onRecrop(person.profile, "credits", person.id) }
                  .disabled(person.profile == nil)
                Button("Remove image", role: .destructive) {
                  onSetArtwork(nil, "credits", person.id)
                }
              }
            }
            VStack(alignment: .leading, spacing: 12) {
              personField("Name", text: personText(person.id, key: \.name))
              HStack(alignment: .top, spacing: 16) {
                personField("Department", text: personText(person.id, key: \.department))
                personField("Job / role", text: personOptionalText(person.id, key: \.job))
              }
              personField(
                "Character / name in film", text: personOptionalText(person.id, key: \.character))
            }.textFieldStyle(.roundedBorder)
            VStack(spacing: 10) {
              TarvenReorderHandle(payload: person.id.uuidString) { draggedPerson = person.id }
              Button(role: .destructive) {
                draft.values.credits.removeAll { $0.id == person.id }
                draft.overrides.insert("credits")
              } label: {
                Image(systemName: "trash")
              }
              .accessibilityLabel("Remove \(person.name)")
            }.buttonStyle(.borderless)
          }.padding(16)
            .background(
              TarvenDesign.surface, in: RoundedRectangle(cornerRadius: corners.control)
            )
            .overlay {
              RoundedRectangle(cornerRadius: corners.control)
                .stroke(
                  TarvenDesign.cardStroke(for: contrast),
                  lineWidth: TarvenDesign.strokeWidth(for: contrast))
            }
            .opacity(draggedPerson == person.id ? 0.55 : 1)
            .onDrop(
              of: [.text],
              delegate: CreditDropDelegate(
                target: person.id, credits: $draft.values.credits, dragged: $draggedPerson,
                reduceMotion: reduceMotion
              ) { draft.overrides.insert("credits") }
            )
            .accessibilityAction(named: "Move up") { movePerson(index, by: -1) }
            .accessibilityAction(named: "Move down") { movePerson(index, by: 1) }
        }
        if draft.values.credits.isEmpty {
          Text("No cast or crew. Add a person to begin.").foregroundStyle(.tarvenTextMuted).padding(
            .vertical, 30)
        } else if !personQuery.isEmpty, shownPeople.isEmpty {
          Text("Nobody matches “\(personQuery)”.").foregroundStyle(.tarvenTextMuted)
        } else if personQuery.isEmpty, draft.values.credits.count > peopleShown {
          let rest = draft.values.credits.count - peopleShown
          HStack(spacing: 12) {
            Button("Show \(min(rest, MetadataEditorSheet.peoplePage)) More") {
              peopleShown += MetadataEditorSheet.peoplePage
            }
            Button("Show All \(draft.values.credits.count)") {
              peopleShown = draft.values.credits.count
            }
            Text("\(rest) more not shown").font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
          }
        }
      }
      .onDrop(of: [.text], isTargeted: nil) { _ in
        guard draggedPerson != nil else { return false }
        draggedPerson = nil
        return true
      }
      .onDisappear { draggedPerson = nil }
      if let error = draft.validationErrors["credits"] {
        Label(error, systemImage: "exclamationmark.circle")
          .font(.tarven(.caption)).foregroundStyle(.red).fixedSize(
            horizontal: false, vertical: true)
      }
    }
  }

  private func personField(_ label: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      TextField(label, text: text).textFieldStyle(.roundedBorder)
    }
  }

  private func personText(_ id: UUID, key: WritableKeyPath<EditorCredit, String>) -> Binding<String>
  {
    Binding(
      get: { draft.values.credits.first { $0.id == id }?[keyPath: key] ?? "" },
      set: { value in
        if let index = draft.values.credits.firstIndex(where: { $0.id == id }) {
          draft.values.credits[index][keyPath: key] = value
          draft.overrides.insert("credits")
        }
      })
  }

  private func personOptionalText(_ id: UUID, key: WritableKeyPath<EditorCredit, String?>)
    -> Binding<String>
  {
    Binding(
      get: { draft.values.credits.first { $0.id == id }?[keyPath: key] ?? "" },
      set: { value in
        if let index = draft.values.credits.firstIndex(where: { $0.id == id }) {
          draft.values.credits[index][keyPath: key] = value
          draft.overrides.insert("credits")
        }
      })
  }

  private func movePerson(_ index: Int, by offset: Int) {
    guard draft.values.credits.indices.contains(index),
      draft.values.credits.indices.contains(index + offset)
    else { return }
    draft.values.credits.swapAt(index, index + offset)
    draft.overrides.insert("credits")
  }
}

private struct MetadataMediaAndSourceSectionsView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject var draft: MetadataDraft
  let metadata: MediaMetadataSummary
  let client: APIClient?
  @Binding var filePicker: Bool
  @Binding var matchConfirmation: Bool
  let onOpenMatchEditor: () -> Void
  let onChooseImage: (String, UUID?) -> Void
  let onRecrop: (EditorArtwork?, String, UUID?) -> Void
  let onSetArtwork: (EditorArtwork?, String, UUID?) -> Void

  var body: some View {
    Group {
      TarvenSettingsSection("Artwork", symbol: "photo.on.rectangle") {
        VStack(alignment: .leading, spacing: 24) {
          ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 32) { artworkPreviews }
              .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 28) { artworkPreviews }
          }
        }
      }
      TarvenSettingsSection("Match with TMDB", symbol: "magnifyingglass") {
        Text("Find the correct movie or series. Saved manual changes stay in place.")
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
        Button("Find metadata match…") {
          if draft.dirty { matchConfirmation = true } else { onOpenMatchEditor() }
        }
        .disabled(draft.document?.kind != .movie && draft.document?.kind != .series)
      }
      if draft.document?.kind == .movie || draft.document?.kind == .episode {
        TarvenSettingsSection("Subtitles", symbol: "captions.bubble") {
          SubtitleDownloadPanel(mediaId: metadata.mediaId)
          if model.libraryCapabilities.contains(ServerFeatureNames.subtitleTranslation) {
            Divider()
            SubtitleTranslationPanel(mediaId: metadata.mediaId)
          }
        }
      }
      if model.supportsMediaSegments,
        draft.document?.kind == .episode || draft.document?.kind == .series
          || draft.document?.kind == .movie
      {
        TarvenSettingsSection("Intro and credits", symbol: "forward.end") {
          MediaSegmentsPanel(
            mediaId: metadata.mediaId, isSeries: draft.document?.kind == .series,
            isMovie: draft.document?.kind == .movie)
        }
      }
      TarvenSettingsSection("Source", symbol: "doc") {
        VStack(alignment: .leading, spacing: 12) {
          Text(draft.document?.kind == .series ? "Series folder" : "Video file").font(
            .tarven(.headline))
          Text(draft.source ?? draft.document?.sourcePath ?? "").font(TarvenType.mono)
            .textSelection(.enabled)
          if draft.document?.kind == .movie || draft.document?.kind == .episode {
            Button("Choose server file…") { filePicker = true }
            Text(
              "Select an existing video in this title's storage location. No video is uploaded, moved or modified."
            ).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          } else {
            Text("Edit an individual episode to change its video file.").font(.tarven(.caption))
              .foregroundStyle(.tarvenTextMuted)
          }
        }
      }
    }
  }

  @ViewBuilder private var artworkPreviews: some View {
    artworkControl(
      "Cover", field: "poster", selection: draft.values.poster, width: 180, height: 270)
    artworkControl(
      "Background", field: "backdrop", selection: draft.values.backdrop, width: 420, height: 236.25)
  }

  private func artworkControl(
    _ title: String, field: String, selection: EditorArtwork?, width: CGFloat, height: CGFloat
  ) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.tarven(.headline))
      EditorImagePreview(
        client: client, mediaId: metadata.mediaId, selection: selection, width: width,
        height: height)
      HStack(spacing: 8) {
        Button("Choose…") { onChooseImage(field, nil) }
        Button("Crop…") { onRecrop(selection, field, nil) }.disabled(selection == nil)
          .accessibilityIdentifier("metadata-crop-\(field)")
        Menu {
          Button("Remove image", role: .destructive) { onSetArtwork(nil, field, nil) }
            .disabled(selection == nil)
        } label: {
          Image(systemName: "ellipsis")
        }
        .menuIndicator(.hidden).fixedSize().accessibilityLabel("\(title) Image Actions")
      }
      MetadataAutomaticButton(draft: draft, field: field)
    }
  }
}
