import Foundation
import Testing
@testable import JellyCore

@Suite struct CarPlayIndexTests {
    @Test func shortGroupsCoverEveryLetterAndUseReplacementInsteadOfAnotherPush() throws {
        var letters = ""
        let root = CarPlayLibrary.indexPage(.artists, group: nil, page: 0, maximumItems: 12)
        #expect(root.rows.count == 11 && !root.hasNext)
        for (index, group) in CarPlayIndexKind.groups.enumerated() {
            let page = CarPlayLibrary.indexPage(.artists, group: index, page: 0, maximumItems: 12)
            #expect(page.rows.count <= 4)
            for row in page.rows.dropFirst() {
                guard case .replace(.letter(.artists, let letter)) = row.action else { Issue.record("letters must reuse the index template"); continue }
                letters.append(letter)
            }
            #expect(page.rows.count == group.count + 1)
        }
        #expect(letters == String(LibraryIndex.letters))
        for kind in CarPlayIndexKind.allCases {
            for limit in [3, 6, 12] {
                let first = CarPlayLibrary.indexPage(kind, group: nil, page: 0, maximumItems: limit)
                let all = (0..<first.pageCount).flatMap { CarPlayLibrary.indexPage(kind, group: nil, page: $0, maximumItems: limit).rows }
                #expect(all.count == 11, "index paging must not lose a group")
            }
        }
    }

    @Test(arguments: CarPlayIndexKind.allCases) func letterWindowsCoverTheCatalogWithoutDownloadingIt(kind: CarPlayIndexKind) async throws {
        let host = "cp-index-\(kind.rawValue).test"
        let recorder = RequestRecorder()
        let names = ["12 Rocks", "@Home"] + (0..<25).map { "A band \($0)" } + ["B One", "B Two", "Zed", "東京"]
        MockURLProtocol.register(host: host) { request in
            recorder.record(request.url)
            let q = Dictionary(uniqueKeysWithValues: URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
            let start = Int(q["StartIndex"] ?? "0")!
            let limit = Int(q["Limit"] ?? "1")!
            let total: Int
            if let before = q["NameLessThan"] { total = before == "A" ? 2 : before == "B" ? 27 : 29 }
            else { total = names.count }
            let rows = (min(start, total)..<min(start + limit, total)).map { index in
                ["Id": "\(index)", "Name": names[index], "Type": kind == .artists ? "MusicArtist" : "MusicAlbum"]
            }
            return (httpResponse(request.url), try JSONSerialization.data(withJSONObject: ["Items": rows, "TotalRecordCount": total]))
        }
        let session = UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "s", userID: "u", userName: "F", accessToken: "fixture")
        let library = CarPlayLibrary.live(LibraryClient(session: session, client: ClientInfo(deviceName: "T", deviceId: "d", version: "1"), urlSession: MockURLProtocol.makeSession()))
        var seen: [String] = []
        for letter in LibraryIndex.letters {
            let first = try await library.page(.letter(kind, letter), 0, 12)
            for page in 0..<first.pageCount {
                let result = page == 0 ? first : try await library.page(.letter(kind, letter), page, 12)
                #expect(result.rows.first?.title == "A–Z Index")
                #expect(result.rows.first?.isCircular == false)
                #expect(result.rows.dropFirst().allSatisfy { $0.isCircular == (kind == .artists) })
                #expect(result.rows.count + (result.hasPrevious ? 1 : 0) + (result.hasNext ? 1 : 0) <= 12)
                seen += result.rows.dropFirst().map(\.title)
            }
        }
        #expect(seen == names, "digits, long letters and the final non-Latin names must all remain reachable exactly once")
        #expect(recorder.recorded.allSatisfy { url in
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            return Int(q.first { $0.name == "Limit" }!.value!)! <= 11
        })
    }
}
