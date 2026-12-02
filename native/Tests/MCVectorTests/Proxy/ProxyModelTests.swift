// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("ProxyModel")
@MainActor
struct ProxyModelTests {
    private let servers = [
        Fixtures.server("a", name: "Lobby"),
        Fixtures.server("b", name: "Survival"),
        Fixtures.server("v", name: "Edge", software: "Velocity"),
        Fixtures.server("p", name: "My Proxy"),
    ]

    /// Records each build and answers with `result`.
    private final class BuildSpy {
        var calls: [(ProxySoftware, Int, [String])] = []
        var result: Result<Int, CoreError> = .success(0)
    }

    private func model(_ spy: BuildSpy = BuildSpy()) -> ProxyModel {
        ProxyModel { software, port, ids throws(CoreError) in
            spy.calls.append((software, port, ids))
            return try spy.result.get()
        }
    }

    // MARK: Candidates

    @Test func proxiesAndProxyNamedServersAreNotBackends() {
        #expect(ProxyModel.candidates(servers).map(\.id) == ["a", "b"])
    }

    @Test(arguments: ["Velocity", "Waterfall", "BungeeCord"])
    func everyProxySoftwareIsAProxy(software: String) {
        #expect(ProxySoftware.isProxy(software: software))
    }

    @Test func gameServersAreNotProxies() {
        #expect(!ProxySoftware.isProxy(software: "Paper"))
        #expect(!ProxySoftware.isProxy(software: "velocity"))
    }

    @Test func everySoftwareLabelIsTranslated() {
        for software in ProxySoftware.allCases {
            #expect(StringCatalog.entries[software.labelKey]?.japanese != nil, "\(software.labelKey)")
        }
    }

    // MARK: Selection

    @Test func selectionFollowsTheListOrderAndDropsUnlistedServers() {
        let model = model()
        let candidates = ProxyModel.candidates(servers)
        model.toggle("b")
        model.toggle("a")
        model.toggle("gone")
        #expect(model.selectedIDs(in: candidates) == ["a", "b"])
    }

    @Test func togglingTwiceDeselects() {
        let model = model()
        model.toggle("a")
        model.toggle("a")
        #expect(!model.isSelected("a"))
    }

    @Test func selectAllMovesBetweenNoneSomeAndAll() {
        let model = model()
        let candidates = ProxyModel.candidates(servers)
        #expect(model.allState(in: candidates) == .none)
        model.toggle("a")
        #expect(model.allState(in: candidates) == .some)
        model.toggleAll(in: candidates)
        #expect(model.allState(in: candidates) == .all)
        model.toggleAll(in: candidates)
        #expect(model.allState(in: candidates) == .none)
    }

    @Test func selectAllOnAnEmptyListStaysNone() {
        let model = model()
        model.toggleAll(in: [])
        #expect(model.allState(in: []) == .none)
    }

    // MARK: Port

    @Test func theDefaultPortIs25577() {
        #expect(model().port == 25577)
    }

    @Test(arguments: ["0", "65536", "", "abc", "-1"])
    func aPortOutsideTheRangeCannotBuild(text: String) {
        let model = model()
        model.portText = text
        #expect(model.port == nil)
        #expect(!model.canBuild)
    }

    @Test(arguments: ["1", "65535", "25565"])
    func aPortInsideTheRangeCanBuild(text: String) {
        let model = model()
        model.portText = text
        #expect(model.port == Int(text))
        #expect(model.canBuild)
    }

    // MARK: Preview

    @Test func portsStartAt25566() {
        #expect(ProxyModel.plannedPorts(count: 3, proxyPort: 25577) == [25566, 25567, 25568])
    }

    @Test func theProxyPortIsSkipped() {
        let ports = ProxyModel.plannedPorts(count: 12, proxyPort: 25577)
        #expect(ports[10] == 25576)
        #expect(ports[11] == 25578)
        #expect(!ports.contains(25577))
    }

    @Test func aProxyOnTheFirstBackendPortPushesThemUp() {
        #expect(ProxyModel.plannedPorts(count: 2, proxyPort: 25566) == [25567, 25568])
    }

    @Test func portsPast65535AreMissing() {
        let ports = ProxyModel.plannedPorts(count: 65535 - 25566 + 2, proxyPort: 1)
        #expect(ports.last == .some(nil))
        #expect(ports[ports.count - 2] == 65535)
    }

    @Test func noBackendsMeansNoPorts() {
        #expect(ProxyModel.plannedPorts(count: 0, proxyPort: 25577).isEmpty)
        #expect(ProxyModel.plannedPorts(count: -1, proxyPort: 25577).isEmpty)
    }

    @Test func plannedChangesFollowTheListOrder() {
        let model = model()
        let candidates = ProxyModel.candidates(servers)
        model.toggle("b")
        model.toggle("a")
        let changes = model.plannedChanges(in: candidates)
        #expect(changes.map(\.serverID) == ["a", "b"])
        #expect(changes.map(\.newPort) == [25566, 25567])
        #expect(changes.map(\.currentPort) == [25565, 25565])
    }

    // MARK: Confirm text

    @Test(arguments: [0, 1])
    func fewerThanTwoBackendsWarnsFirst(count: Int) {
        let text = ProxyModel.confirmText(selectedCount: count)
        #expect(text.description == L10n.t("proxySetup.confirmFewServers"))
        #expect(text.body == L10n.t("proxy.confirmRewriteProperties"))
    }

    @Test func twoOrMoreBackendsOnlyExplainTheRewrite() {
        let text = ProxyModel.confirmText(selectedCount: 2)
        #expect(text.description == L10n.t("proxy.confirmRewriteProperties"))
        #expect(text.body == nil)
    }

    // MARK: Building

    @Test func confirmingBuildsWithTheSelectionAndToasts() async {
        let spy = BuildSpy()
        spy.result = .success(2)
        let model = model(spy)
        let feedback = FeedbackCenter()
        model.software = .waterfall
        model.portText = "25600"
        model.toggleAll(in: ProxyModel.candidates(servers))

        async let built = model.buildNetwork(candidates: ProxyModel.candidates(servers), feedback: feedback)
        let title = await FeedbackDriver.confirm(feedback)

        #expect(await built)
        #expect(title == L10n.t("proxySetup.dialogTitle"))
        #expect(spy.calls.count == 1)
        #expect(spy.calls.first?.0 == .waterfall)
        #expect(spy.calls.first?.1 == 25600)
        #expect(spy.calls.first?.2 == ["a", "b"])
        #expect(feedback.toast?.kind == .success)
        #expect(
            feedback.toast?.title
                == L10n.t("proxy.settingsUpdated", ["count": 2, "software": "Waterfall", "port": 25600]))
        #expect(!model.isBuilding)
    }

    @Test func cancellingTheConfirmBuildsNothing() async {
        let spy = BuildSpy()
        let model = model(spy)
        let feedback = FeedbackCenter()

        async let built = model.buildNetwork(candidates: ProxyModel.candidates(servers), feedback: feedback)
        await FeedbackDriver.confirm(feedback, accept: false)

        #expect(!(await built))
        #expect(spy.calls.isEmpty)
        #expect(feedback.toast == nil)
    }

    @Test func aFailedBuildShowsTheConfigError() async {
        let spy = BuildSpy()
        spy.result = .failure(CoreError(code: "proxy.proxy_selected", message: "m", retryable: false))
        let model = model(spy)
        let feedback = FeedbackCenter()

        async let built = model.buildNetwork(candidates: ProxyModel.candidates(servers), feedback: feedback)
        await FeedbackDriver.confirm(feedback)
        let error = await FeedbackDriver.error(feedback)

        #expect(!(await built))
        #expect(error?.title == L10n.t("proxy.configError"))
        #expect(!model.isBuilding)
    }

    @Test func anInvalidPortNeverAsks() async {
        let spy = BuildSpy()
        let model = model(spy)
        let feedback = FeedbackCenter()
        model.portText = "0"

        let built = await model.buildNetwork(candidates: ProxyModel.candidates(servers), feedback: feedback)

        #expect(!built)
        #expect(feedback.modal == nil)
        #expect(spy.calls.isEmpty)
    }
}
