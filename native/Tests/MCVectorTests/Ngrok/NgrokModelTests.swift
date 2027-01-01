// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

/// Stands in for the core: records calls and answers as told.
@MainActor
final class FakeNgrokService: NgrokService {
    var token: NgrokTokenState = .present
    var tokenError: CoreError?
    var setTokenError: CoreError?
    var startError: CoreError?
    var stopError: CoreError?
    var snapshotValue = NgrokSnapshotValue(state: .stopped, serverID: nil, log: [])
    private(set) var savedTokens: [String] = []
    private(set) var starts: [(port: Int, serverID: String)] = []
    private(set) var stops = 0

    func tokenState() async throws(CoreError) -> NgrokTokenState {
        if let tokenError { throw tokenError }
        return token
    }

    func setToken(_ token: String) async throws(CoreError) {
        if let setTokenError { throw setTokenError }
        savedTokens.append(token)
        self.token = .present
    }

    func snapshot() async throws(CoreError) -> NgrokSnapshotValue { snapshotValue }

    func start(port: Int, serverID: String) async throws(CoreError) {
        if let startError { throw startError }
        starts.append((port, serverID))
    }

    func stop() async throws(CoreError) {
        if let stopError { throw stopError }
        stops += 1
    }
}

@Suite("NgrokModel")
@MainActor
struct NgrokModelTests {
    private let failure = CoreError(code: "ngrok.start_failed", message: "m", retryable: true)

    // MARK: State

    @Test(arguments: [
        (NgrokState.stopped, false), (.error("x"), false), (.downloading(0.5), true), (.connecting, true),
        (.connected(url: "tcp://a:1"), true), (.stopping, true),
    ])
    func theSwitchIsOnFromStartUntilStopped(state: NgrokState, isOn: Bool) {
        #expect(state.isOn == isOn)
    }

    @Test func onlyAConnectedTunnelHasAURL() {
        #expect(NgrokState.connected(url: "tcp://a:1").url == "tcp://a:1")
        #expect(NgrokState.connecting.url == nil)
    }

    @Test(arguments: [
        ("tcp://0.tcp.jp.ngrok.io:12345", "0.tcp.jp.ngrok.io:12345"), ("host:1", "host:1"),
    ])
    func theSharedAddressDropsTheScheme(url: String, address: String) {
        #expect(NgrokModel.shareAddress(url) == address)
    }

    @Test func noURLMeansNoAddress() {
        #expect(NgrokModel.shareAddress(nil) == nil)
        #expect(NgrokModel.shareAddress("") == nil)
    }

    @Test func refreshShowsARunningTunnelAfterComingBack() async {
        let service = FakeNgrokService()
        service.snapshotValue = NgrokSnapshotValue(
            state: .connected(url: "tcp://h:1"), serverID: "a", log: ["started"])
        let model = NgrokModel(service: service)

        await model.refresh()

        #expect(model.isOn(for: "a"))
        #expect(!model.isOn(for: "b"))
        #expect(model.shareAddress == "h:1")
        #expect(model.log == ["started"])
    }

    @Test func theLogKeepsOnlyTheNewestLines() {
        let model = NgrokModel(service: FakeNgrokService())
        for index in 0..<(NgrokModel.logLimit + 5) { model.receive(logLine: "\(index)") }
        #expect(model.log.count == NgrokModel.logLimit)
        #expect(model.log.first == "5")
    }

    @Test func aStoppedEventClearsTheServer() {
        let model = NgrokModel(service: FakeNgrokService())
        model.receive(state: .connected(url: "tcp://h:1"), serverID: "a")
        model.receive(state: .stopped, serverID: nil)
        #expect(!model.isOn(for: "a"))
    }

    // MARK: Switch

    @Test func turningOnWithATokenStarts() async {
        let service = FakeNgrokService()
        let model = NgrokModel(service: service)

        await model.setOn(true, serverID: "a", port: 25565, feedback: FeedbackCenter())

        #expect(service.starts.map(\.port) == [25565])
        #expect(service.starts.map(\.serverID) == ["a"])
        #expect(model.state == .connecting)
        #expect(model.isOn(for: "a"))
    }

    @Test func turningOnWithoutATokenAsksForOne() async {
        let service = FakeNgrokService()
        service.token = .missing
        let model = NgrokModel(service: service)

        await model.setOn(true, serverID: "a", port: 25565, feedback: FeedbackCenter())

        #expect(service.starts.isEmpty)
        #expect(model.tokenSheet?.serverID == "a")
        #expect(model.tokenSheet?.port == 25565)
    }

    @Test func aDeniedKeychainIsNotTreatedAsMissing() async {
        let service = FakeNgrokService()
        service.token = .accessDenied
        let model = NgrokModel(service: service)
        let feedback = FeedbackCenter()

        await model.setOn(true, serverID: "a", port: 25565, feedback: feedback)
        let error = await FeedbackDriver.error(feedback)

        #expect(model.tokenSheet == nil)
        #expect(error?.message == L10n.t("native.ngrok.keychainDenied"))
    }

    @Test func aServerWithoutAPortCannotStart() async {
        let service = FakeNgrokService()
        let model = NgrokModel(service: service)
        let feedback = FeedbackCenter()

        await model.setOn(true, serverID: "a", port: nil, feedback: feedback)
        let error = await FeedbackDriver.error(feedback)

        #expect(service.starts.isEmpty)
        #expect(error?.message == L10n.t("native.ngrok.noPort"))
    }

    @Test func aFailedStartTurnsTheSwitchBackAndShowsWhy() async {
        let service = FakeNgrokService()
        service.startError = failure
        let model = NgrokModel(service: service)
        let feedback = FeedbackCenter()

        await model.setOn(true, serverID: "a", port: 25565, feedback: feedback)
        let error = await FeedbackDriver.error(feedback)

        #expect(!model.isOn(for: "a"))
        #expect(error?.title == L10n.t("native.ngrok.startFailed"))
    }

    @Test func turningOffStops() async {
        let service = FakeNgrokService()
        let model = NgrokModel(service: service)
        model.receive(state: .connected(url: "tcp://h:1"), serverID: "a")

        await model.setOn(false, serverID: "a", port: 25565, feedback: FeedbackCenter())

        #expect(service.stops == 1)
        #expect(model.state == .stopping)
    }

    @Test func aFailedStopIsNeverShownAsStopped() async {
        let service = FakeNgrokService()
        service.stopError = failure
        let model = NgrokModel(service: service)
        let feedback = FeedbackCenter()
        model.receive(state: .connected(url: "tcp://h:1"), serverID: "a")

        await model.setOn(false, serverID: "a", port: 25565, feedback: feedback)
        let error = await FeedbackDriver.error(feedback)

        #expect(model.state == .stopping)
        #expect(error?.title == L10n.t("native.ngrok.stopFailed"))
    }

    // MARK: Token

    @Test(arguments: [("", false), ("   ", false), ("2Aabc", true), (" 2Aabc ", true)])
    func saveNeedsSomethingTyped(token: String, canSave: Bool) {
        #expect(NgrokModel.canSave(token) == canSave)
    }

    @Test func savingStoresTheTrimmedTokenThenStarts() async {
        let service = FakeNgrokService()
        service.token = .missing
        let model = NgrokModel(service: service)
        await model.setOn(true, serverID: "a", port: 25565, feedback: FeedbackCenter())

        let error = await model.saveToken("  2Atoken  ", feedback: FeedbackCenter())

        #expect(error == nil)
        #expect(service.savedTokens == ["2Atoken"])
        #expect(model.tokenSheet == nil)
        #expect(service.starts.map(\.serverID) == ["a"])
        #expect(model.log.last == L10n.t("serverSettings.ngrok.initializingWithNewToken"))
    }

    @Test func aFailedSaveStaysInTheSheetAndDoesNotStart() async {
        let service = FakeNgrokService()
        service.setTokenError = CoreError(code: "ngrok.token_access_denied", message: "m", retryable: false)
        let model = NgrokModel(service: service)
        model.changeToken(serverID: "a", port: 25565)

        let error = await model.saveToken("2Atoken", feedback: FeedbackCenter())

        #expect(error == L10n.t("native.ngrok.keychainDenied"))
        #expect(model.tokenSheet != nil)
        #expect(service.starts.isEmpty)
    }

    @Test func changeTokenOpensTheSheetWithoutWriting() {
        let service = FakeNgrokService()
        let model = NgrokModel(service: service)
        model.changeToken(serverID: "a", port: nil)
        #expect(model.tokenSheet?.port == 25565)
        #expect(service.savedTokens.isEmpty)
    }

    @Test func theNativeTextsAreTranslated() {
        for key in [
            "native.ngrok.startFailed", "native.ngrok.stopFailed", "native.ngrok.noPort", "native.ngrok.keychainDenied",
            "native.ngrok.saveFailed", "native.ngrok.downloading", "serverSettings.ngrok.initializingWithNewToken",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
