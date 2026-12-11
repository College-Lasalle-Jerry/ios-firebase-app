# Firebase App – Step-by-Step Code Guide

A small SwiftUI app that lets a user **sign up / sign in** with email and password, then **create, view, edit and delete items** (title, notes, optional photo). Data lives in Firebase:

| Firebase service | What it does here |
|---|---|
| **Authentication** | Email/password accounts |
| **Cloud Firestore** | Stores each user's items, with real-time updates |
| **Cloud Storage** | Stores the photo attached to an item |

---

## 1. Project layout

```
Firebase App/
├── MyApp.swift                 App entry point, configures Firebase
├── ContentView.swift           Thin wrapper that shows RootView (used for previews)
├── GoogleService-Info.plist    Firebase project config (downloaded from the Firebase console)
├── Models/
│   └── Item.swift              The data model saved in Firestore
├── Services/
│   ├── AuthService.swift       Wraps Firebase Auth
│   └── ItemStore.swift         Firestore CRUD + Storage uploads
└── Views/
    ├── RootView.swift          Chooses login screen or main screen
    ├── AuthView.swift          Sign in / sign up screen
    ├── ItemListView.swift      List of items (main screen)
    └── ItemEditView.swift      Sheet to add or edit an item
```

The code is split in three layers:

- **Model** – plain data (`Item`)
- **Services** – talk to Firebase (`AuthService`, `ItemStore`)
- **Views** – SwiftUI screens that read from the services

---

## 2. Setup before running

1. Create a project in the [Firebase console](https://console.firebase.google.com) and add an iOS app with this app's bundle ID.
2. Download `GoogleService-Info.plist` and keep it in the app target.
3. Enable **Authentication → Email/Password**.
4. Create a **Firestore** database and a **Storage** bucket.
5. Set security rules so each user can only access their own data, for example:

   ```
   // Firestore
   match /users/{uid}/items/{itemId} {
     allow read, write: if request.auth != null && request.auth.uid == uid;
   }
   // Storage
   match /users/{uid}/images/{file} {
     allow read, write: if request.auth != null && request.auth.uid == uid;
   }
   ```
6. The Firebase SDK is added through Swift Package Manager (FirebaseAuth, FirebaseFirestore, FirebaseStorage).
7. Build and run on a simulator or device.

---

## 3. Follow the code in the order it runs

### Step 1 – App launch (`MyApp.swift`)

1. `@main` marks `MyApp` as the app's entry point.
2. In `init()`, `FirebaseApp.configure()` reads `GoogleService-Info.plist` and starts Firebase. It **must** run before any other Firebase call.
3. Only then is `AuthService()` created, because its `init` already talks to Firebase Auth.
4. The `body` shows `RootView()` and calls `.environment(auth)`. This shares **one** `AuthService` with every view, which reads it with `@Environment(AuthService.self)`.

### Step 2 – Deciding which screen to show (`RootView.swift`)

`RootView` looks at `auth.user`:

- `user != nil` → signed in → show `ItemListView`, passing the user's `uid` and email.
- `user == nil` → signed out → show `AuthView`.

Because `AuthService` is `@Observable`, `RootView` re-renders on its own whenever `user` changes. Signing in or out switches screens with a small animation, and no navigation code is needed.

### Step 3 – Authentication (`AuthService.swift` and `AuthView.swift`)

**`AuthService`** (the logic)

- `user` – the current Firebase user, or `nil`. It is `private(set)`, so only this class can change it.
- `errorMessage` and `isLoading` – state the UI displays.
- `init()` does two things:
  1. Restores any saved session with `Auth.auth().currentUser`. Firebase keeps users logged in across launches.
  2. Registers `addStateDidChangeListener`, which fires on sign in, sign up and sign out and updates `user`.
- `signIn`, `signUp` and `resetPassword` are `async`. They all go through the private `run` helper, which clears the old error, sets `isLoading`, runs the work, and stores any error message.
- `signOut()` calls Firebase. The listener then sets `user = nil`, and `RootView` switches back to the login screen.

**`AuthView`** (the screen)

1. Holds `email`, `password` and an `isSignUp` flag. One form serves both modes.
2. `canSubmit` checks that the email contains `@`, the password has at least 6 characters (a Firebase requirement), and nothing is loading.
3. The main button calls `signUp` or `signIn` inside a `Task`, depending on `isSignUp`.
4. The second button toggles the mode and clears old errors.
5. "Forgot password?" appears only in sign-in mode and sends a reset email.
6. `auth.errorMessage` is shown in red when present.

### Step 4 – The data model (`Item.swift`)

An `Item` maps to one Firestore document at:

```
users/{uid}/items/{itemId}
```

| Property | Meaning |
|---|---|
| `id` (`@DocumentID`) | Filled in automatically from the document ID |
| `title`, `notes` | User text |
| `imageURL` | Download URL, used by `AsyncImage` to display the photo |
| `imagePath` | Path in Storage, needed later to delete or replace the file |
| `createdAt` (`@ServerTimestamp`) | Set by the server on first write; used for sorting |

`Codable` lets Firestore convert the struct to and from documents automatically.

### Step 5 – Reading, creating, updating, deleting (`ItemStore.swift`)

`ItemStore` is an `@Observable` class holding `items` (the live list) and `errorMessage`.

**Read (real-time)** – `startListening(userId:)`
- Builds the collection path `users/{userId}/items`, ordered by `createdAt` descending (newest first).
- `addSnapshotListener` calls back **every time the data changes**, including changes from other devices. Each document is decoded into an `Item`, and `items` is replaced, so the UI updates itself.
- `stopListening()` removes the listener and clears `items`.

**Create** – `add(...)`
1. Make a new `Item`.
2. If the user picked a photo, `uploadImage` runs first so the document is written with its image URL already set.
3. `addDocument(from:)` saves it. Returns `true` or `false`.

**Update** – `update(...)`
1. Needs an existing `id`.
2. If there's a new photo, upload it and update `imageURL` / `imagePath`.
3. `setData(from:merge: true)` writes only the sent fields, so `createdAt` is preserved.
4. Only **after** the document points to the new image is the old file deleted from Storage.

**Delete** – `delete(...)`
- Deletes the image file first (`try?`, so a missing file doesn't block the rest), then deletes the document.

**Image upload** – `uploadImage(...)`
1. Make a unique path: `users/{uid}/images/{UUID}.jpg`.
2. Set the content type to `image/jpeg`.
3. Upload with `putDataAsync`.
4. Fetch the download URL.
5. Return both URL and path. The new file name on every upload means `AsyncImage` never shows a stale cached picture.

### Step 6 – The main screen (`ItemListView.swift`)

1. Receives `userId` and `email` from `RootView`.
2. Creates its own `ItemStore` with `@State`.
3. `.task(id: userId)` starts the listener when the screen appears. `.onDisappear` stops it.
4. A `List` shows `store.items`. Each row is an `ItemRow` (thumbnail via `AsyncImage`, title, two lines of notes) wrapped in a button.
5. Tapping a row sets `editingItem`, which opens the edit sheet.
6. The **+** button sets `showingAdd`, which opens the same sheet with `item: nil`.
7. Swipe to delete calls `store.delete` for each selected item.
8. The leading menu shows the email and a **Sign out** button.
9. When the list is empty, `ContentUnavailableView` shows a placeholder.
10. Store errors appear in an alert. Dismissing the alert clears the error.

### Step 7 – Add / edit sheet (`ItemEditView.swift`)

One view handles both creating (`item == nil`) and editing (`item != nil`).

1. `onAppear` pre-fills the title and notes when editing.
2. The user types into the bound text fields.
3. `PhotosPicker` sets `pickerItem`.
4. `.task(id: pickerItem)` runs on each change. It loads the raw data, builds a `UIImage`, resizes it to at most 1024 pt (the `resized(maxDimension:)` helper), and compresses it to JPEG at quality 0.7. The result is stored in `newImageData`.
5. `imagePreview` shows, in priority order: the newly picked photo, the already saved remote image, or a placeholder.
6. **Save** is disabled while the title is empty.
7. `save()` shows a spinner, trims the title, then calls `store.update` or `store.add`.
8. The sheet closes only on success, so the user's input isn't lost on failure. Swipe-to-dismiss is blocked while saving.

### Step 8 – `ContentView.swift`

A leftover from the Xcode template. It just wraps `RootView()` for the preview. The app itself starts from `RootView` in `MyApp`.

---

## 4. Data flow at a glance

```
App launch
  └─ FirebaseApp.configure()
       └─ AuthService restores session ──► auth.user
                                              │
                    ┌─────────────────────────┴───────────────┐
                 user == nil                             user != nil
                    │                                         │
                AuthView                                ItemListView
        signIn / signUp / reset                  ItemStore.startListening
                    │                                         │
        auth listener sets user ──► RootView      Firestore snapshot ──► items ──► List
                                                              ▲
                                    ItemEditView ─► store.add / update ─► Firestore + Storage
```

## 5. Key concepts used

- **`@Observable`** – views automatically refresh when properties of the class change.
- **`@Environment`** – shares `AuthService` app-wide without passing it through every view.
- **`@State`** – owns local view state, including the `ItemStore` in `ItemListView`.
- **async/await** – all Firebase calls are awaited. No Combine is used.
- **Snapshot listener** – Firestore pushes live changes, so there is no manual refresh.
- **`@DocumentID` / `@ServerTimestamp`** – Firestore property wrappers for the ID and creation time.
- **`@MainActor`** – services run on the main thread, which is safe for UI updates.

## 6. Ideas to extend

- Show a friendlier message for common Auth errors (wrong password, email already used).
- Add pull-to-refresh or search to the list.
- Add Sign in with Apple or Google.
- Add unit tests for `ItemStore` using the Firebase emulator.
