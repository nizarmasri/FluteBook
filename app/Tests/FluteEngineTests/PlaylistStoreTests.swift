import XCTest
@testable import FluteEngine

final class PlaylistStoreTests: XCTestCase {
    func testCreateAddReorderRemoveDelete() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pl-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let u = try UserStore(folder: dir)
        let a = u.createPlaylist(name: "Gig")
        let b = u.createPlaylist(name: "Practice")
        for k in ["v:thesession:1", "v:pdmx:x", "imslp:Syrinx_(Debussy,_Claude)"] { u.addToPlaylist(a, key: k) }
        u.addToPlaylist(b, key: "v:pdmx:y")
        XCTAssertEqual(u.playlists().map(\.count), [3, 1])
        var e = u.playlistEntries(a)
        XCTAssertEqual(e.map(\.key), ["v:thesession:1", "v:pdmx:x", "imslp:Syrinx_(Debussy,_Claude)"])
        u.reorderPlaylist(a, entryIDs: [e[2].id, e[0].id, e[1].id])
        e = u.playlistEntries(a)
        XCTAssertEqual(e.map(\.key), ["imslp:Syrinx_(Debussy,_Claude)", "v:thesession:1", "v:pdmx:x"])
        u.addToPlaylist(a, key: "v:pdmx:z")
        XCTAssertEqual(u.playlistEntries(a).last?.key, "v:pdmx:z", "new pieces go to the end after a reorder")
        u.removePlaylistEntry(e[1].id)
        XCTAssertEqual(u.playlistEntries(a).count, 3)
        u.renamePlaylist(a, to: "Friday Gig")
        XCTAssertEqual(u.playlists().first?.name, "Friday Gig")
        // deleting an imported piece removes it from playlists
        let pid = u.addPiece(title: "Mine", composer: "", origin: "import", sourcePath: "", mei: "<mei/>", accompaniment: nil, metaJSON: "{}")
        u.addToPlaylist(b, key: "user:\(pid)")
        u.deletePiece(pid)
        XCTAssertEqual(u.playlistEntries(b).map(\.key), ["v:pdmx:y"])
        u.deletePlaylist(a)
        XCTAssertEqual(u.playlists().map(\.name), ["Practice"])
        XCTAssertTrue(u.playlistEntries(a).isEmpty)
        // survives reopening
        let u2 = try UserStore(folder: dir)
        XCTAssertEqual(u2.playlists().map(\.name), ["Practice"])
    }
}
