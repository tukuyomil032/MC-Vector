// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("ServerFormFields")
@MainActor
struct ServerFormFieldsTests {
    private let options = CoreClient.softwareOptions()

    // MARK: Port and memory

    @Test(arguments: ["1", "25565", "65535", " 8080 ", "00080"])
    func validPortsAreRead(text: String) {
        #expect(ServerNumbers.port(text) != nil)
        #expect(ServerNumbers.portError(text) == nil)
    }

    @Test(arguments: ["0", "65536", "-1", "", "abc", "80.5", "1 2", "99999999999"])
    func invalidPortsAreRefused(text: String) {
        #expect(ServerNumbers.port(text) == nil)
        #expect(ServerNumbers.portError(text) == L10n.t("addServer.port.invalid"))
    }

    @Test(arguments: [("1", 1), ("4", 4), ("1024", 1024), (" 16 ", 16)])
    func validMemoryIsRead(text: String, gigabytes: UInt32) {
        #expect(ServerNumbers.memoryGB(text) == gigabytes)
        #expect(ServerNumbers.memoryError(text) == nil)
    }

    @Test(arguments: ["0", "1025", "", "-4", "4GB", "2.5"])
    func invalidMemoryIsRefused(text: String) {
        #expect(ServerNumbers.memoryGB(text) == nil)
        #expect(ServerNumbers.memoryError(text) == L10n.t("error.server.invalid_memory"))
    }

    @Test func theDefaultsAreValid() {
        #expect(ServerNumbers.port(ServerNumbers.defaultPort) == 25_565)
        #expect(ServerNumbers.memoryGB(ServerNumbers.defaultMemory) == 4)
    }

    @Test func errorKeysAreTranslated() {
        #expect(StringCatalog.entries["addServer.port.invalid"]?.japanese != nil)
        #expect(StringCatalog.entries["error.server.invalid_memory"]?.japanese != nil)
    }

    // MARK: Software

    @Test func softwareIsListedInGroupOrder() {
        let names = SoftwarePicker.names(options, extra: nil)
        #expect(Set(names) == Set(options.map(\.name)))
        let groups = names.compactMap { name in options.first { $0.name == name }?.group }
        let order = groups.map { SoftwareGroup.allInFormOrder.firstIndex(of: $0) ?? -1 }
        #expect(order == order.sorted())
    }

    @Test func aDetectedSoftwareNotInTheListComesFirst() {
        let names = SoftwarePicker.names(options, extra: "Mohist")
        #expect(names.first == "Mohist")
        #expect(names.count == options.count + 1)
    }

    @Test func aDetectedSoftwareAlreadyListedIsNotRepeated() {
        let names = SoftwarePicker.names(options, extra: "Paper")
        #expect(names.filter { $0 == "Paper" }.count == 1)
        #expect(names.count == options.count)
    }

    @Test func knownSoftwareShowsItsTranslatedNameAndOthersTheirOwn() {
        #expect(SoftwarePicker.title("Paper", options: options) == L10n.t("addServer.software.options.paper"))
        #expect(SoftwarePicker.title("Mohist", options: options) == "Mohist")
    }

    @Test func everySoftwareAndGroupHasText() {
        for option in options {
            let key = "addServer.software.options.\(option.name.lowercased())"
            #expect(StringCatalog.entries[key] != nil, "\(key)")
        }
        for group in SoftwareGroup.allInFormOrder {
            #expect(StringCatalog.entries[group.labelKey] != nil, "\(group.labelKey)")
        }
    }

    // MARK: Rolling number

    @Test func theStepperStartsFromTheTypedNumberOrTheRangeStart() {
        #expect(RollingNumberField.value("8", in: 1...16) == 8)
        #expect(RollingNumberField.value("", in: 1...16) == 1)
        #expect(RollingNumberField.value("x", in: 4...16) == 4)
    }

    @Test(arguments: [(0, "1"), (1, "1"), (9, "9"), (16, "16"), (40, "16")])
    func steppedValuesStayInRange(value: Int, text: String) {
        #expect(RollingNumberField.text(value, in: 1...16) == text)
    }
}
