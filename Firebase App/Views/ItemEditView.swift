import SwiftUI
import PhotosUI

/// Used for both Create (item == nil) and Update (item != nil).
/// How the sheet works, step by step:
/// 1. ItemListView presents the sheet with `item: nil` (add) or an existing item (edit).
/// 2. `onAppear` pre-fills title and notes when editing.
/// 3. The user types in the fields, which are bound to `title` and `notes`.
/// 4. Choosing a photo in `PhotosPicker` sets `pickerItem`, which triggers the `.task(id:)` below.
/// 5. That task loads, shrinks and compresses the photo into `newImageData`, and `imagePreview` shows it.
/// 6. Save is disabled until the title is non-empty; tapping it runs `save()`.
/// 7. `save()` calls `store.add` or `store.update`, which upload the image (if any) and write to Firestore.
/// 8. On success the sheet dismisses; on failure the store sets an error that the list view shows.
struct ItemEditView: View {
    let store: ItemStore
    let userId: String
    /// The item being edited, or nil when creating a new one.
    let item: Item?

    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var notes = ""
    /// The photo selected in the picker (not yet loaded into memory).
    @State private var pickerItem: PhotosPickerItem?
    /// Resized JPEG of a newly chosen photo; nil means "keep the existing image".
    @State private var newImageData: Data?
    @State private var isSaving = false

    private var isEditing: Bool { item != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("Title", text: $title)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("Image") {
                    imagePreview
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(hasImage ? "Change photo" : "Choose photo",
                              systemImage: "photo.on.rectangle")
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Item" : "New Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            // Prevent swiping the sheet away mid-upload.
            .interactiveDismissDisabled(isSaving)
            .onAppear {
                // Pre-fill the form when editing.
                if let item {
                    title = item.title
                    notes = item.notes
                }
            }
            .task(id: pickerItem) {
                // Photo selection, step by step (re-runs whenever `pickerItem` changes):
                // 1. Stop if nothing is picked, 2. load the raw bytes, 3. decode into a UIImage (stop on failure).
                guard let pickerItem,
                      let data = try? await pickerItem.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                // 4. Shrink to max 1024pt, 5. compress to JPEG, 6. store it for the preview and the upload.
                newImageData = image.resized(maxDimension: 1024).jpegData(compressionQuality: 0.7)
            }
        }
    }

    /// True if there's either a newly picked photo or one already saved on the item.
    private var hasImage: Bool { newImageData != nil || item?.imageURL != nil }

    /// Shows, in priority order: the newly picked photo, the saved remote image, or a placeholder.
    @ViewBuilder
    private var imagePreview: some View {
        if let newImageData, let uiImage = UIImage(data: newImageData) {
            Image(uiImage: uiImage).resizable().scaledToFill()
        } else if let urlString = item?.imageURL, let url = URL(string: urlString) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ProgressView()
            }
        } else {
            ZStack {
                Rectangle().fill(.quaternary)
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
            }
        }
    }

    /// Creates or updates the item via the store, and closes the sheet only if it succeeded.
    private func save() async {
        // 1. Show the spinner and block dismissal; `defer` resets it however we exit.
        isSaving = true
        defer { isSaving = false }

        // 2. Trim whitespace from the title.
        let cleanTitle = title.trimmingCharacters(in: .whitespaces)
        let success: Bool

        // 3. Editing: copy the item, apply the form values, and update. Otherwise: create new.
        //    Both upload `newImageData` first when it's non-nil.
        if var existing = item {
            existing.title = cleanTitle
            existing.notes = notes
            success = await store.update(existing, newImageData: newImageData, userId: userId)
        } else {
            success = await store.add(title: cleanTitle, notes: notes,
                                      imageData: newImageData, userId: userId)
        }

        // 4. Close the sheet only if saving worked, so the user doesn't lose their input on failure.
        if success { dismiss() }
    }
}

private extension UIImage {
    /// Scales the image down so its longest side is at most `maxDimension` points.
    func resized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: newSize).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
