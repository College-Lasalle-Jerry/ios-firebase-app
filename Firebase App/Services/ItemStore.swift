import Foundation
import FirebaseFirestore
import FirebaseStorage
import Observation

/// All Firestore CRUD + Storage uploads for the signed-in user's items.
@MainActor
@Observable
final class ItemStore {
    /// Live list of items, kept in sync by the Firestore snapshot listener (newest first).
    private(set) var items: [Item] = []
    /// Set when any operation fails; the list view shows it in an alert.
    var errorMessage: String?

    // Firebase handles aren't UI state, so they're excluded from observation.
    @ObservationIgnored private let db = Firestore.firestore()
    @ObservationIgnored private let storage = Storage.storage()
    @ObservationIgnored private var listener: ListenerRegistration?

    /// The user's items collection: users/{userId}/items.
    private func itemsRef(_ userId: String) -> CollectionReference {
        db.collection("users").document(userId).collection("items")
    }

    // MARK: - Read (real-time)

    /// Starts a real-time listener; `items` updates whenever the collection changes.
    func startListening(userId: String) {
        stopListening() // avoid stacking listeners if called twice
        listener = itemsRef(userId)
            .order(by: "createdAt", descending: true)
            .addSnapshotListener { [weak self] snapshot, error in
                // Snapshot listeners are delivered on the main thread by default.
                // Decode each document into an Item, silently skipping any that fail to decode.
                let items = snapshot?.documents.compactMap { try? $0.data(as: Item.self) } ?? []
                MainActor.assumeIsolated {
                    if let error {
                        self?.errorMessage = error.localizedDescription
                        return
                    }
                    self?.items = items
                }
            }
    }

    /// Detaches the listener and clears local data (e.g. on sign out).
    func stopListening() {
        listener?.remove()
        listener = nil
        items = []
    }

    // MARK: - Create

    /// Creates an item, uploading the image first if one was chosen. Returns true on success.
    func add(title: String, notes: String, imageData: Data?, userId: String) async -> Bool {
        do {
            var item = Item(title: title, notes: notes)
            if let imageData {
                // Upload first so the document is written with the image URL already set.
                let upload = try await uploadImage(imageData, userId: userId)
                item.imageURL = upload.url
                item.imagePath = upload.path
            }
            try itemsRef(userId).addDocument(from: item)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Update

    /// Saves edits to an existing item, optionally replacing its image. Returns true on success.
    func update(_ item: Item, newImageData: Data?, userId: String) async -> Bool {
        guard let id = item.id else { return false } // can't update a document that was never saved
        do {
            var updated = item
            let oldPath = item.imagePath
            if let newImageData {
                let upload = try await uploadImage(newImageData, userId: userId)
                updated.imageURL = upload.url
                updated.imagePath = upload.path
            }
            // merge: true only overwrites the fields we send, leaving others (e.g. createdAt) intact.
            try itemsRef(userId).document(id).setData(from: updated, merge: true)

            // Remove the replaced image only after the document points at the new one.
            if newImageData != nil, let oldPath {
                try? await storage.reference(withPath: oldPath).delete()
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Delete

    /// Deletes the item's document and its image file (if any).
    func delete(_ item: Item, userId: String) async {
        guard let id = item.id else { return }
        do {
            if let path = item.imagePath {
                // try? so a missing/already-deleted image doesn't block deleting the document.
                try? await storage.reference(withPath: path).delete()
            }
            try await itemsRef(userId).document(id).delete()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Storage

    /// Uploads JPEG data to users/{uid}/images/{uuid}.jpg and returns its download URL + path.
    /// A new file name on every upload means AsyncImage never shows a stale cached picture.
    private func uploadImage(_ data: Data, userId: String) async throws -> (url: String, path: String) {
        // 1. Build a unique Storage path inside the user's own folder.
        let path = "users/\(userId)/images/\(UUID().uuidString).jpg"
        let ref = storage.reference(withPath: path)

        // 2. Tell Storage the file is a JPEG so it's served with the right content type.
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"

        // 3. Upload the bytes and wait for completion (throws on failure).
        _ = try await ref.putDataAsync(data, metadata: metadata)
        // 4. Ask Storage for the public download URL used by AsyncImage.
        let url = try await ref.downloadURL()
        // 5. Return both: the URL for display and the path for later deletion/replacement.
        return (url.absoluteString, path)
    }
}
