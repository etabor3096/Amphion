import XCTest

@testable import Amphion

/// US-17's pass/fail check, rule by rule, on the Library's search, filter and sort (P7-04).
final class LibraryQueryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    /// 2026-12-10 09:00 in Chicago.
    private var now: Date { day(10, hour: 9) }

    private func day(_ day: Int, month: Int = 12, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func song(_ id: String, _ title: String, _ artist: String?, _ date: Date) -> Song {
        Song(id: id, title: title, artist: artist, status: .ready, duration: 1, audioSha256: "", createdAt: date)
    }

    /// Newest first, as the cloud sends them.
    private var songs: [Song] {
        [
            song("a", "Wonderwall", "Oasis", day(9)),
            song("b", "blackbird", "The Beatles", day(5)),
            song("c", "Hallelujah", "Leonard Cohen", day(20, month: 11)),
            song("d", "Sunday riff", nil, day(1, month: 10)),
            song("e", "Yesterday", "The Beatles", day(15, month: 9)),
        ]
    }

    private func ids(_ query: LibraryQuery) -> [String] {
        query.apply(to: songs, now: now, calendar: calendar).map(\.id)
    }

    func testSearchMatchesTitleOrArtistIgnoringCapitals() {
        XCTAssertEqual(ids(LibraryQuery(search: "BEATLES")), ["b", "e"])
        XCTAssertEqual(ids(LibraryQuery(search: "  wonder ")), ["a"])
        XCTAssertEqual(ids(LibraryQuery(search: "LUJ")), ["c"])
        XCTAssertEqual(ids(LibraryQuery(search: "riff")), ["d"], "a song with no artist is found by its title")
        XCTAssertEqual(ids(LibraryQuery(search: "zzz")), [], "no matches is an empty list, shown as No songs match")
        XCTAssertEqual(ids(LibraryQuery(search: "   ")), ["a", "b", "c", "d", "e"])
    }

    func testDateSavedLimitsToTheLast7Or30DaysOrACustomRange() {
        XCTAssertEqual(ids(LibraryQuery(date: .last7Days)), ["a", "b"])
        XCTAssertEqual(ids(LibraryQuery(date: .last30Days)), ["a", "b", "c"])
        // Both ends are whole days, included, in either order.
        XCTAssertEqual(ids(LibraryQuery(date: .custom(from: day(1, month: 10, hour: 23), to: day(20, month: 11, hour: 0)))), ["c", "d"])
        XCTAssertEqual(ids(LibraryQuery(date: .custom(from: day(20, month: 11, hour: 0), to: day(1, month: 10, hour: 23)))), ["c", "d"])
        XCTAssertEqual(ids(LibraryQuery(date: .custom(from: day(2, month: 10), to: day(19, month: 11)))), [])
    }

    func testArtistFilterTakesOneOrMoreArtists() {
        XCTAssertEqual(ids(LibraryQuery(artists: ["Oasis"])), ["a"])
        XCTAssertEqual(ids(LibraryQuery(artists: ["Oasis", "The Beatles"])), ["a", "b", "e"])
        XCTAssertEqual(LibraryQuery.artists(in: songs), ["Leonard Cohen", "Oasis", "The Beatles"])
    }

    func testFiltersAndSearchCombine() {
        XCTAssertEqual(ids(LibraryQuery(search: "y", date: .last30Days, artists: ["The Beatles"])), [])
        XCTAssertEqual(ids(LibraryQuery(search: "bird", date: .last30Days, artists: ["The Beatles"])), ["b"])
    }

    func testSortByNewestOldestSongNameAndArtist() {
        XCTAssertEqual(ids(LibraryQuery(sort: .newest)), ["a", "b", "c", "d", "e"])
        XCTAssertEqual(ids(LibraryQuery(sort: .oldest)), ["e", "d", "c", "b", "a"])
        XCTAssertEqual(ids(LibraryQuery(sort: .songName)), ["b", "c", "d", "a", "e"], "A to Z, ignoring capitals")
        // Same artist: by song name. No artist: last.
        XCTAssertEqual(ids(LibraryQuery(sort: .artist)), ["c", "a", "b", "e", "d"])
    }

    func testActiveFiltersAreRemovableChipsWithClearAll() {
        let query = LibraryQuery(search: "a", date: .last7Days, artists: ["The Beatles", "Oasis"], sort: .oldest)
        XCTAssertEqual(
            query.chips, [.sort(.oldest), .date(.last7Days), .artist("Oasis"), .artist("The Beatles")])
        XCTAssertEqual(query.chips.map(\.title), ["Oldest", "Last 7 days", "Artist: Oasis", "Artist: The Beatles"])

        let withoutOasis = query.removing(.artist("Oasis"))
        XCTAssertEqual(withoutOasis.artists, ["The Beatles"])
        XCTAssertEqual(query.removing(.sort(.oldest)).sort, .newest)
        XCTAssertEqual(query.removing(.date(.last7Days)).date, .any)

        XCTAssertEqual(query.cleared, LibraryQuery(search: "a"), "Clear all keeps the search text")
        XCTAssertTrue(LibraryQuery().chips.isEmpty, "Newest and no filters show no chips")
    }
}
