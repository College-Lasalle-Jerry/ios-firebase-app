import Foundation
import FirebaseFirestore

/// One document in Firestore at: users/{uid}/items/{itemId}
struct Item: Identifiable, Codable {
    @DocumentID var id: String?          // filled in automatically from the document ID
    var title: String
    var notes: String
    var imageURL: String?                // public download URL, used by AsyncImage
    var imagePath: String?               // path in Storage, needed to delete/replace the file
    @ServerTimestamp var createdAt: Date? // set by the server on first write

    /// Creates a new, not-yet-saved item. `id` and `createdAt` stay nil until Firestore fills them in.
    init(title: String, notes: String, imageURL: String? = nil, imagePath: String? = nil) {
        self.id = nil
        self.title = title
        self.notes = notes
        self.imageURL = imageURL
        self.imagePath = imagePath
        self.createdAt = nil
    }
}
