import CosmosCore
import CosmosMissions
import Foundation
import Testing

private actor MemoryStore: DownloadStore {
    var records: [String: DownloadRecord] = [:]
    func download(for key: String) -> DownloadRecord? { records[key] }
    func save(_ record: DownloadRecord) { records[record.key] = record }
    func removeAllDownloads() { for key in records.keys { records[key]?.body = nil; records[key]?.fetched = nil } }
}

private actor FakeInternet: Transport {
    var requests: [URL] = [], running = 0, mostAtOnce = 0
    var answer: Result<(status: Int, retryAfter: TimeInterval?, body: Data), any Error> = .success((200, nil, Data("good".utf8)))
    func set(_ status: Int, _ text: String = "good", retryAfter: TimeInterval? = nil) { answer = .success((status, retryAfter, Data(text.utf8))) }
    func disconnect() { answer = .failure(URLError(.notConnectedToInternet)) }
    func fetch(_ url: URL, limit: Int) async throws -> (status: Int, retryAfter: TimeInterval?, body: Data) {
        requests.append(url)
        running += 1
        mostAtOnce = max(mostAtOnce, running)
        try? await Task.sleep(for: .milliseconds(5))
        running -= 1
        return try answer.get()
    }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_798_200_000)
    var now: Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date += seconds } }
}

struct DownloaderTests {
    private let store = MemoryStore(), internet = FakeInternet(), clock = Clock()
    private struct Bad: Error {}

    private func downloader(isAllowed: Bool = true) -> Downloader { Downloader(store: store, transport: internet, isAllowed: isAllowed, now: { [clock] in clock.now }) }
    private func request(_ key: String = "a", url: String = "https://celestrak.org/a", interval: TimeInterval = 10_000) -> DownloadRequest {
        DownloadRequest(provider: .celesTrak, key: key, url: URL(string: url)!, interval: interval) { if $0 != Data("good".utf8) { throw Bad() } }
    }

    @Test func asksAgainOnlyAfterTheInterval() async {
        let downloader = downloader()
        #expect(await downloader.get(request()).body == Data("good".utf8))
        clock.advance(9_999)
        #expect(await downloader.get(request()).fetched != nil)
        // Also after a restart, because the time is stored.
        #expect(await self.downloader().get(request()).problem == nil)
        #expect(await internet.requests.count == 1)
        clock.advance(2)
        _ = await downloader.get(request())
        #expect(await internet.requests.count == 2)
    }

    @Test func theProvidersRuleBeatsAShorterInterval() async {
        #expect(request(interval: 1).interval == 7_200)
    }

    @Test func equalRequestsAtOnceAreSentOnce() async {
        let downloader = downloader()
        async let a = downloader.get(request()), b = downloader.get(request()), c = downloader.get(request("other", url: "https://celestrak.org/b"))
        #expect(await [a, b, c].allSatisfy { $0.body != nil })
        #expect(await internet.requests.count == 2)
        #expect(await internet.mostAtOnce == 1)
    }

    @Test func errorsKeepOldDataAndStopAllRequestsToTheProvider() async {
        let downloader = downloader()
        _ = await downloader.get(request())
        clock.advance(20_000)
        await internet.set(503)
        let old = await downloader.get(request())
        #expect(old.body != nil && old.problem != nil)
        await internet.set(200)
        clock.advance(890)
        #expect(await downloader.get(request("other")).problem != nil)
        #expect(await internet.requests.count == 2)
        clock.advance(20)
        #expect(await downloader.get(request("other")).problem == nil)
        // Refusals for other reasons last longer, and the server may ask for even more.
        clock.advance(20_000)
        await internet.set(403)
        _ = await downloader.get(request())
        clock.advance(7_000)
        #expect(await downloader.get(request("third")).body == nil)
        clock.advance(300)
        await internet.set(429, retryAfter: 9_000)
        _ = await downloader.get(request("third"))
        clock.advance(8_900)
        #expect(await downloader.get(request("fourth")).body == nil)
        #expect(await internet.requests.count == 5)
    }

    @Test func unusableAnswersDoNotReplaceGoodOnes() async {
        let downloader = downloader()
        _ = await downloader.get(request())
        clock.advance(20_000)
        await internet.set(200, "<html>")
        let old = await downloader.get(request())
        #expect(old.body == Data("good".utf8) && old.problem != nil)
        clock.advance(100)
        _ = await downloader.get(request())
        #expect(await internet.requests.count == 2)
    }

    @Test func withoutInternetTheOldDataStays() async {
        let downloader = downloader()
        _ = await downloader.get(request())
        clock.advance(20_000)
        await internet.disconnect()
        let old = await downloader.get(request())
        #expect(old.body != nil && old.problem != nil)
        // A lost connection is nobody's fault, so the next try may come soon.
        clock.advance(61)
        await internet.set(200)
        #expect(await downloader.get(request()).problem == nil)
    }

    @Test func nothingIsSentWhenSwitchedOffOrToOtherHosts() async {
        let off = downloader(isAllowed: false)
        #expect(await off.get(request()).problem != nil)
        await off.setAllowed(true)
        for address in ["https://example.com/a", "http://celestrak.org/a", "https://celestrak.org.example.com/a", "https://user:pass@celestrak.org/a"] {
            #expect(await off.get(request(address, url: address)).body == nil)
        }
        #expect(await internet.requests.isEmpty)
        #expect(await off.get(request()).body != nil)
    }

    @Test func deletingDataKeepsTheWaitingTime() async throws {
        let downloader = downloader()
        _ = await downloader.get(request())
        try await downloader.forgetEverything()
        #expect(await downloader.get(request()).body == nil)
        #expect(await internet.requests.count == 1)
    }

    /// Everything the app can ask for goes to an approved host, by HTTPS, and says nothing about the user.
    @Test func everyRequestIsApproved() throws {
        let requests = SatelliteGroup.allCases.map(\.request) + Probe.all.map { $0.request(on: .now) } + [LaunchSchedule.request, SpaceCrew.request, DeepSpaceNetworkStatus.request]
        for request in requests {
            try NetworkPolicy.standard.validate(request.url)
            #expect(request.url.host() == request.provider.host)
            #expect(request.interval >= request.provider.minimumRefreshInterval ?? .infinity)
        }
        #expect(Set(requests.map(\.key)).count == requests.count)
        let configuration = SecureTransport.configuration
        #expect(configuration.httpCookieStorage == nil && configuration.urlCredentialStorage == nil && configuration.urlCache == nil)
    }
}
