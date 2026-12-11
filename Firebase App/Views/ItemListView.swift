import SwiftUI

/// Main screen: the signed-in user's items, with add, edit (tap), and swipe-to-delete.
struct ItemListView: View {
    let userId: String
    let email: String

    @Environment(AuthService.self) private var auth
    /// Owns the Firestore listener and all CRUD calls for this screen.
    @State private var store = ItemStore()

    /// Controls the "new item" sheet.
    @State private var showingAdd = false
    /// Setting this presents the edit sheet for that item.
    @State private var editingItem: Item?

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.items) { item in
                    Button {
                        editingItem = item
                    } label: {
                        ItemRow(item: item)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    // Resolve the items now, before the list changes while deleting.
                    let toDelete = offsets.map { store.items[$0] }
                    Task {
                        for item in toDelete {
                            await store.delete(item, userId: userId)
                        }
                    }
                }
            }
            // Empty-state placeholder.
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView("No items yet",
                                           systemImage: "tray",
                                           description: Text("Tap + to add your first item."))
                }
            }
            .navigationTitle("My Items")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Text(email)
                        Button("Sign out", role: .destructive) { auth.signOut() }
                    } label: {
                        Image(systemName: "person.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                ItemEditView(store: store, userId: userId, item: nil)
            }
            .sheet(item: $editingItem) { item in
                ItemEditView(store: store, userId: userId, item: item)
            }
            // Shows store errors in an alert; dismissing it clears the message.
            .alert("Error",
                   isPresented: Binding(get: { store.errorMessage != nil },
                                        set: { if !$0 { store.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
        }
        // Start listening on appear (and restart if the user ID changes); stop when leaving.
        .task(id: userId) {
            store.startListening(userId: userId)
        }
        .onDisappear {
            store.stopListening()
        }
    }
}

/// A single list row: thumbnail, title, and a two-line notes preview.
private struct ItemRow: View {
    let item: Item

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: item.imageURL.flatMap(URL.init(string:))) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 56, height: 56)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline)
                if !item.notes.isEmpty {
                    Text(item.notes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle()) // makes the whole row tappable, including empty space
    }
}
