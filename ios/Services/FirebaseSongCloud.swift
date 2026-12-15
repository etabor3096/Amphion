import FirebaseFirestore
import FirebaseStorage
import Foundation

/// `SongCloud` on Cloud Firestore and Cloud Storage for Firebase.
@MainActor
final class FirebaseSongCloud: SongCloud {
    private let firestore: Firestore
    private let storage: Storage

    init(firestore: Firestore, storage: Storage) {
        self.firestore = firestore
        self.storage = storage
    }

    private func songs(of owner: String) -> CollectionReference {
        firestore.collection("users").document(owner).collection("songs")
    }

    func createSong(_ draft: SongDraft, owner: String) {
        let record: [String: Any] = [
            "title": draft.name,
            "artist": draft.artist as Any? ?? NSNull(),
            "folderId": draft.folderID as Any? ?? NSNull(),
            "duration": draft.audio.duration,
            "audioSha256": draft.audio.sha256,
            "createdAt": FieldValue.serverTimestamp(),
            "status": SongStatus.processing.rawValue,
        ]
        // No completion: Firestore applies the write on the phone at once and sends it when it can.
        songs(of: owner).document(draft.audio.songID).setData(record)
    }

    func upload(_ audio: StoredAudio, owner: String, progress: @escaping @MainActor (Double) -> Void)
        async throws(UploadFailure)
    {
        let reference = storage.reference(withPath: "uploads/\(owner)/\(audio.songID)")
        let metadata = StorageMetadata()
        metadata.contentType = audio.contentType
        let result: Result<Void, UploadFailure> = await withCheckedContinuation { continuation in
            let task = reference.putFile(from: audio.url, metadata: metadata)
            task.observe(.progress) { snapshot in
                let fraction = snapshot.progress?.fractionCompleted ?? 0
                MainActor.assumeIsolated { progress(fraction) }
            }
            task.observe(.success) { _ in
                task.removeAllObservers()
                continuation.resume(returning: .success(()))
            }
            task.observe(.failure) { snapshot in
                task.removeAllObservers()
                continuation.resume(returning: .failure(Self.failure(snapshot.error)))
            }
        }
        try result.get()
    }

    func retryProcessing(songID: String, owner: String) async throws(UploadFailure) {
        let document = songs(of: owner).document(songID)
        let error: Error? = await withCheckedContinuation { continuation in
            document.updateData(["status": SongStatus.processing.rawValue]) { error in
                continuation.resume(returning: error)
            }
        }
        if let error { throw Self.failure(error) }
    }

    /// A Ready song's whole tab: its record and every chunk, read from the server and joined (P4-03, SCHEMA.md). Throws
    /// when the song isn't Ready or a chunk is missing, so a partial tab is never shown (RC-09).
    func tab(songID: String, owner: String) async throws -> StoredTab {
        let record = songs(of: owner).document(songID)
        let snapshot = try await record.getDocument(source: .server)
        let result = try snapshot.data(as: SongResult.self)
        let audioSha256 = snapshot.get("audioSha256") as? String ?? ""
        let chunks = try await record.collection("tabs").getDocuments(source: .server).documents
            .map { try $0.data(as: TabChunk.self) }
        return try StoredTab(result: result, chunks: chunks, audioSha256: audioSha256)
    }

    /// One batch, so the chunks of one edit and the song's `flaggedCount` land together. Only `notes` or `chords` change
    /// in a chunk, as the rules require (`firebase/SCHEMA.md`). No completion: like `createSong`, Firestore applies it on
    /// the phone at once and sends it when it can, also after a relaunch.
    func saveTab(_ edits: [ChunkEdit], flaggedCount: Int, songID: String, owner: String) {
        guard !edits.isEmpty else { return }
        let record = songs(of: owner).document(songID)
        let tabs = record.collection("tabs")
        let batch = firestore.batch()
        for edit in edits {
            batch.updateData(Self.fields(edit.content), forDocument: tabs.document(edit.documentID))
        }
        batch.updateData(["flaggedCount": max(flaggedCount, 0)], forDocument: record)
        batch.commit()
    }

    /// RC-20 notes and chords as stored: every field present, with null for a value that is not there
    /// (`pipeline/rc20.schema.json`).
    nonisolated static func fields(_ content: ChunkEdit.Content) -> [String: Any] {
        func value<T>(_ optional: T?) -> Any { optional.map { $0 as Any } ?? NSNull() }
        switch content {
        case .notes(let notes):
            return [
                "notes": notes.map { note -> [String: Any] in
                    [
                        "id": note.id, "startTime": note.startTime, "duration": note.duration,
                        "string": value(note.string), "fret": value(note.fret), "pitch": note.pitch,
                        "confidence": note.confidence, "edited": note.edited,
                    ]
                }
            ]
        case .chords(let chords):
            return [
                "chords": chords.map { chord -> [String: Any] in
                    [
                        "id": chord.id, "startTime": chord.startTime, "endTime": chord.endTime, "name": chord.name,
                        "confidence": value(chord.confidence), "edited": chord.edited,
                    ]
                }
            ]
        }
    }

    func updateDetails(_ details: SongDetailsEdit, songID: String, owner: String) {
        // No completion, like `createSong`: the Library shows the new name at once and the write lands when it can.
        songs(of: owner).document(songID).updateData([
            "title": details.title,
            "artist": details.artist as Any? ?? NSNull(),
        ])
    }

    /// Deletes the record and its tab chunks, then the song's artwork and any upload still in Storage (RC-17, RC-03).
    /// Firestore never deletes a subcollection with its parent, so the chunks are deleted one by one first (they go with
    /// their song, ARCHITECTURE.md Data layout). Most songs have no artwork and no upload left; deleting a file that
    /// isn't there fails harmlessly. Known gaps: offline, or when the listing fails, only the chunks this phone has
    /// cached are deleted, so chunks it never saw stay on the server; and Storage deletes are not queued across a
    /// relaunch the way Firestore writes are.
    func deleteSong(songID: String, owner: String) {
        let record = songs(of: owner).document(songID)
        record.collection("tabs").getDocuments { snapshot, _ in
            for chunk in snapshot?.documents ?? [] { chunk.reference.delete() }
            record.delete()
        }
        for path in ["artwork/\(owner)/\(songID)", "uploads/\(owner)/\(songID)"] {
            storage.reference(withPath: path).delete { _ in }
        }
    }

    func watchSongs(owner: String, onChange: @escaping @MainActor ([Song]) -> Void) -> SongWatch {
        let registration = songs(of: owner).order(by: "createdAt", descending: true)
            .addSnapshotListener(includeMetadataChanges: false) { snapshot, _ in
                guard let snapshot else { return }
                let songs = snapshot.documents.compactMap { Self.song(id: $0.documentID, $0.data(with: .estimate)) }
                MainActor.assumeIsolated { onChange(songs) }
            }
        return FirestoreWatch(registration: registration)
    }

    private func folders(of owner: String) -> CollectionReference {
        firestore.collection("users").document(owner).collection("folders")
    }

    func watchFolders(owner: String, onChange: @escaping @MainActor ([SongFolder]) -> Void) -> SongWatch {
        let registration = folders(of: owner).order(by: "createdAt")
            .addSnapshotListener(includeMetadataChanges: false) { snapshot, _ in
                guard let snapshot else { return }
                let folders = snapshot.documents.compactMap { document in
                    (document.data(with: .estimate)["name"] as? String).map { SongFolder(id: document.documentID, name: $0) }
                }
                MainActor.assumeIsolated { onChange(folders) }
            }
        return FirestoreWatch(registration: registration)
    }

    func createFolder(named name: String, owner: String) -> String {
        let document = folders(of: owner).document()
        document.setData(["name": name, "createdAt": FieldValue.serverTimestamp()])
        return document.documentID
    }

    func renameFolder(_ folderID: String, to name: String, owner: String) {
        folders(of: owner).document(folderID).updateData(["name": name])
    }

    /// One batch, so the folder is never gone while songs still point at it, or the other way round.
    func deleteFolder(_ folderID: String, movingOut songIDs: [String], owner: String) {
        let batch = firestore.batch()
        for songID in songIDs {
            batch.updateData(["folderId": NSNull()], forDocument: songs(of: owner).document(songID))
        }
        batch.deleteDocument(folders(of: owner).document(folderID))
        batch.commit()
    }

    func moveSong(_ songID: String, to folderID: String?, owner: String) {
        songs(of: owner).document(songID).updateData(["folderId": folderID as Any? ?? NSNull()])
    }

    private func artworkReference(songID: String, owner: String) -> StorageReference {
        storage.reference(withPath: "artwork/\(owner)/\(songID)")
    }

    func uploadArtwork(_ jpeg: Data, songID: String, owner: String, updatedAt: Date) async throws(UploadFailure) {
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        let reference = artworkReference(songID: songID, owner: owner)
        let error: Error? = await withCheckedContinuation { continuation in
            reference.putData(jpeg, metadata: metadata) { _, error in continuation.resume(returning: error) }
        }
        if let error { throw Self.failure(error) }
        // The picture is in place before the record points at it, so another iPhone never fetches the old one for the
        // new date. No completion, like `updateDetails`.
        writeArtworkDate(Timestamp(date: updatedAt), songID: songID, owner: owner)
    }

    /// The record first, so other iPhones go back to the generated art before the picture is gone. Like `deleteSong`,
    /// the Storage delete isn't queued across a relaunch; a picture left behind is never shown and goes with the song.
    func resetArtwork(songID: String, owner: String) {
        writeArtworkDate(NSNull(), songID: songID, owner: owner)
        artworkReference(songID: songID, owner: owner).delete { _ in }
    }

    /// Queued on the phone, with no completion, like `updateDetails`.
    private func writeArtworkDate(_ value: Any, songID: String, owner: String) {
        songs(of: owner).document(songID).updateData(["artworkUpdatedAt": value])
    }

    func artwork(songID: String, owner: String) async throws -> Data {
        let reference = artworkReference(songID: songID, owner: owner)
        return try await withCheckedThrowingContinuation { continuation in
            reference.getData(maxSize: Int64(ArtworkImage.maxBytes)) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? URLError(.badServerResponse))
                }
            }
        }
    }

    /// A record the app can't read, such as one from a newer format, is left out rather than shown wrong.
    static func song(id: String, _ data: [String: Any]) -> Song? {
        guard let title = data["title"] as? String,
            let status = (data["status"] as? String).flatMap(SongStatus.init(rawValue:)),
            let duration = (data["duration"] as? NSNumber)?.doubleValue,
            let sha256 = data["audioSha256"] as? String
        else { return nil }
        return Song(
            id: id, title: title, artist: data["artist"] as? String, status: status, duration: duration,
            audioSha256: sha256, createdAt: (data["createdAt"] as? Timestamp)?.dateValue() ?? Date(),
            key: data["key"] as? String, bpm: (data["bpm"] as? NSNumber)?.doubleValue,
            folderID: data["folderId"] as? String, flaggedCount: (data["flaggedCount"] as? NSNumber)?.intValue,
            artworkUpdatedAt: (data["artworkUpdatedAt"] as? Timestamp)?.dateValue())
    }

    private static func failure(_ error: Error?) -> UploadFailure {
        guard let error = error as NSError? else { return .other }
        if error.domain == NSURLErrorDomain { return .offline }
        if error.domain == StorageErrorDomain, StorageErrorCode(rawValue: error.code) == .retryLimitExceeded {
            return .offline
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSURLErrorDomain {
            return .offline
        }
        return .other
    }
}

private final class FirestoreWatch: SongWatch {
    private let registration: ListenerRegistration

    init(registration: ListenerRegistration) {
        self.registration = registration
    }

    func stop() { registration.remove() }
}
