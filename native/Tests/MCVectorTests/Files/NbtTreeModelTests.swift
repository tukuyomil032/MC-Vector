// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("NbtTreeModel", .serialized)
@MainActor
struct NbtTreeModelTests {
    private func write(_ data: Data, to relative: String, in directory: URL) throws {
        let file = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    private func fileModel(_ name: String, data: Data) throws -> (NbtTreeModel, URL) {
        let (directory, relative) = try TestCore.workspace("nbt-\(name)")
        try write(data, to: "world/level.dat", in: directory)
        return (NbtTreeModel(serverID: TestCore.serverID, relativePath: "\(relative)/world/level.dat"), directory)
    }

    @Test func gzipTreeLoadsInFileOrderAndSearchShowsMatchesWithTheirAncestors() async throws {
        let (model, _) = try fileModel("search", data: NBTFixture.world())

        await model.load()

        #expect(model.phase == .ready)
        #expect(!model.truncated)
        #expect(model.nodeCount == 12)
        #expect(model.rows.map(\.node.name) == ["Data", "DataVersion", "Player", "Inventory", "Name"])
        let inventory = try #require(model.rows.first(where: { $0.node.name == "Inventory" }))
        #expect(model.path(of: inventory.id) == "Data.Player.Inventory")

        model.query = "  DIAMOND "
        #expect(model.rows.map(\.node.name) == ["Data", "Player", "Inventory", "[0]", "id"])
        let match = try #require(model.rows.last)
        #expect(model.path(of: match.id) == "Data.Player.Inventory[0].id")
        model.query = "not-present"
        #expect(model.rows.isEmpty)
        model.query = "   "
        #expect(model.rows.map(\.node.name) == ["Data", "DataVersion", "Player", "Inventory", "Name"])
    }

    @Test func expansionCanBeToggledExpandedFullyAndCollapsed() async throws {
        let (model, _) = try fileModel("expansion", data: NBTFixture.world())
        await model.load()
        let inventory = try #require(model.rows.first(where: { $0.node.name == "Inventory" }))

        model.toggle(inventory.id)
        #expect(model.rows.map(\.node.name).contains("[0]"))
        let firstItem = try #require(model.rows.first(where: { $0.node.name == "[0]" }))
        model.toggle(firstItem.id)
        #expect(model.rows.map(\.node.name).contains("id"))

        model.collapseAll()
        #expect(model.rows.map(\.node.name) == ["Data"])
        model.expandAll()
        #expect(model.rows.map(\.node.name).contains("id"))
        model.toggle(inventory.id)
        #expect(!model.rows.map(\.node.name).contains("[0]"))
    }

    @Test func missingAndInvalidNbtFilesEnterTheFailedPhase() async throws {
        let (directory, relative) = try TestCore.workspace("nbt-errors")
        try write(Data([0x01, 0x02, 0x03]), to: "broken.nbt", in: directory)
        let missing = NbtTreeModel(serverID: TestCore.serverID, relativePath: "\(relative)/missing.nbt")
        let invalid = NbtTreeModel(serverID: TestCore.serverID, relativePath: "\(relative)/broken.nbt")

        await missing.load()
        await invalid.load()

        if case .failed(let message) = missing.phase {
            #expect(!message.isEmpty)
        } else {
            Issue.record("A missing NBT file must fail to load")
        }
        if case .failed(let message) = invalid.phase {
            #expect(!message.isEmpty)
        } else {
            Issue.record("Invalid NBT bytes must fail to load")
        }
        #expect(missing.rows.isEmpty)
        #expect(invalid.rows.isEmpty)
    }

    @Test func loadingAgainRestoresInitialExpansionAndReplacesTheSearchResults() async throws {
        let (model, _) = try fileModel("reload", data: NBTFixture.world())
        await model.load()
        model.query = "diamond"
        model.expanded.removeAll()

        await model.load()

        #expect(model.phase == .ready)
        #expect(model.query == "diamond")
        #expect(model.rows.map(\.node.name) == ["Data", "Player", "Inventory", "[0]", "id"])
        #expect(model.expanded.contains(1))
    }

    @Test func largeGzipTreesAreMarkedTruncatedAtTheCoreNodeLimit() async throws {
        let (model, _) = try fileModel("truncated", data: NBTFixture.largeTree(tagCount: 20_001))

        await model.load()

        #expect(model.phase == .ready)
        #expect(model.truncated)
        #expect(model.nodeCount == 20_000)
    }

    @Test func unloadedModelHasNoRowsAndUnknownPathsAreEmpty() {
        let model = NbtTreeModel(serverID: "unloaded", relativePath: "level.dat")
        #expect(model.phase == .loading)
        #expect(model.rows.isEmpty)
        #expect(model.nodeCount == 0)
        #expect(!model.truncated)
        #expect(model.path(of: UInt32.max).isEmpty)
        model.expandAll()
        #expect(model.expanded.isEmpty)
        model.collapseAll()
        #expect(model.expanded.isEmpty)
    }

    @Test func nameSearchFindsContainersAndKeepsOnlyMatchingDescendants() async throws {
        let (model, _) = try fileModel("name-search", data: NBTFixture.world())
        await model.load()
        model.collapseAll()
        model.query = "iNvEnToRy"
        #expect(model.rows.map(\.node.name) == ["Data", "Player", "Inventory"])
        #expect(model.rows.map(\.depth) == [0, 1, 2])
        #expect(model.rows.allSatisfy { $0.isContainer })
        #expect(model.expanded.isEmpty)
        model.query = "Alex"
        #expect(model.rows.map(\.node.name) == ["Data", "Player", "Name"])
        #expect(model.rows.last?.isContainer == false)
        model.query = ""
        #expect(model.rows.map(\.node.name) == ["Data"])
    }
}

private enum NBTFixture {
    static func world() -> Data {
        var player = stringTag("Name", value: "Alex")
        player.append(
            listTag(
                "Inventory", elementType: 10,
                items: [
                    compound(fields(stringTag("id", value: "minecraft:diamond"), byteTag("Count", value: 3))),
                    compound(fields(stringTag("id", value: "minecraft:stone"), byteTag("Count", value: 1))),
                ]))

        let dataFields = fields(
            intTag("DataVersion", value: 4671),
            tag(10, name: "Player", payload: compound(player)))
        let rootChildren = compound(tag(10, name: "Data", payload: compound(dataFields)))
        return gzip(tag(10, name: "", payload: rootChildren))
    }

    static func largeTree(tagCount: Int) -> Data {
        var children = Data()
        for index in 0..<tagCount {
            children.append(byteTag("k\(index)", value: UInt8(truncatingIfNeeded: index)))
        }
        return gzip(tag(10, name: "", payload: compound(children)))
    }

    private static func stringTag(_ name: String, value: String) -> Data {
        var payload = Data()
        appendShort(UInt16(value.utf8.count), to: &payload)
        payload.append(contentsOf: value.utf8)
        return tag(8, name: name, payload: payload)
    }

    private static func byteTag(_ name: String, value: UInt8) -> Data {
        tag(1, name: name, payload: Data([value]))
    }

    private static func intTag(_ name: String, value: Int32) -> Data {
        var payload = Data()
        appendBigEndian(value, to: &payload)
        return tag(3, name: name, payload: payload)
    }

    private static func listTag(_ name: String, elementType: UInt8, items: [Data]) -> Data {
        var payload = Data([elementType])
        appendBigEndian(Int32(items.count), to: &payload)
        for item in items { payload.append(item) }
        return tag(9, name: name, payload: payload)
    }

    private static func compound(_ children: Data) -> Data {
        var payload = children
        payload.append(0)
        return payload
    }

    private static func fields(_ tags: Data...) -> Data {
        tags.reduce(into: Data()) { result, tag in result.append(tag) }
    }

    private static func tag(_ type: UInt8, name: String, payload: Data) -> Data {
        var bytes = Data([type])
        appendShort(UInt16(name.utf8.count), to: &bytes)
        bytes.append(contentsOf: name.utf8)
        bytes.append(payload)
        return bytes
    }

    private static func appendShort(_ value: UInt16, to data: inout Data) {
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    private static func appendBigEndian(_ value: Int32, to data: inout Data) {
        let raw = UInt32(bitPattern: value)
        data.append(UInt8((raw >> 24) & 0xFF))
        data.append(UInt8((raw >> 16) & 0xFF))
        data.append(UInt8((raw >> 8) & 0xFF))
        data.append(UInt8(raw & 0xFF))
    }

    private static func gzip(_ bytes: Data) -> Data {
        var result = Data([0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0, 0xFF])
        var offset = 0
        repeat {
            let length = min(65_535, bytes.count - offset)
            let finalBlock = offset + length == bytes.count
            result.append(finalBlock ? 0x01 : 0x00)
            let size = UInt16(length)
            let inverse = ~size
            result.append(UInt8(size & 0xFF))
            result.append(UInt8((size >> 8) & 0xFF))
            result.append(UInt8(inverse & 0xFF))
            result.append(UInt8((inverse >> 8) & 0xFF))
            result.append(bytes.subdata(in: offset..<(offset + length)))
            offset += length
        } while offset < bytes.count
        appendLittleEndian(crc32(bytes), to: &result)
        appendLittleEndian(UInt32(truncatingIfNeeded: bytes.count), to: &result)
        return result
    }

    private static func crc32(_ bytes: Data) -> UInt32 {
        var crc = UInt32.max
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return ~crc
    }

    private static func appendLittleEndian(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
