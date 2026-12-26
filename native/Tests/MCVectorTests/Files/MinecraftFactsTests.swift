// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("MinecraftFacts")
@MainActor
struct MinecraftFactsTests {
    private func write(_ bytes: [UInt8], to relative: String, in directory: URL) throws {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes).write(to: url)
    }

    private func nameBytes(_ name: String) -> [UInt8] {
        let bytes = Array(name.utf8)
        return [UInt8(bytes.count >> 8), UInt8(bytes.count & 0xff)] + bytes
    }

    private func integerBytes<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
        withUnsafeBytes(of: value.bigEndian) { Array($0) }
    }

    private func stringTag(_ name: String, _ value: String) -> [UInt8] {
        let valueBytes = Array(value.utf8)
        return [8] + nameBytes(name) + [UInt8(valueBytes.count >> 8), UInt8(valueBytes.count & 0xff)] + valueBytes
    }

    private func intTag(_ name: String, _ value: Int32) -> [UInt8] {
        [3] + nameBytes(name) + integerBytes(value)
    }

    private func longTag(_ name: String, _ value: Int64) -> [UInt8] {
        [4] + nameBytes(name) + integerBytes(value)
    }

    private func worldLevelData() -> [UInt8] {
        var bytes: [UInt8] = [10, 0, 0, 10] + nameBytes("Data")
        bytes += stringTag("LevelName", "Survival World")
        bytes += longTag("RandomSeed", -42)
        bytes += longTag("LastPlayed", 1_700_000_000_000)
        bytes += intTag("GameType", 1)
        bytes += [1] + nameBytes("hardcore") + [0]
        bytes += [10] + nameBytes("Version")
        bytes += stringTag("Name", "1.21.10")
        bytes += intTag("Id", 4)
        bytes += [0]
        bytes += intTag("DataVersion", 4_000)
        bytes += [0, 0]
        return bytes
    }

    private func simpleNbt() -> [UInt8] {
        [10, 0, 0] + stringTag("name", "test") + intTag("value", 7) + [0]
    }

    private func regionHeader(entries: [Int]) -> [UInt8] {
        var bytes = Array(repeating: UInt8(0), count: 4_096)
        for index in entries {
            bytes[index * 4 + 3] = 1
        }
        return bytes
    }

    @Test func readsTheWorldSummaryFromItsLevelDat() async throws {
        let (url, relative) = try TestCore.workspace("minecraft-world")
        try write(worldLevelData(), to: "level.dat", in: url)

        let facts = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: relative, row: Fixtures.row("world", directory: true))

        guard case .world(let world)? = facts else {
            Issue.record("Expected world facts from level.dat")
            return
        }
        #expect(world.levelName == "Survival World")
        #expect(world.seed == -42)
        #expect(world.versionName == "1.21.10")
        #expect(world.dataVersion == 4_000)
        #expect(world.lastPlayed == 1_700_000_000_000)
        #expect(world.gameType == 1)
        #expect(world.hardcore == false)
    }

    @Test func foldersWithoutValidLevelDataHaveNoWorldFacts() async throws {
        let (url, relative) = try TestCore.workspace("minecraft-no-world")
        let row = Fixtures.row("folder", directory: true)
        #expect(await MinecraftFacts.load(serverID: TestCore.serverID, relative: relative, row: row) == nil)

        try TestDirectory.write("not NBT", to: "level.dat", in: url)
        #expect(await MinecraftFacts.load(serverID: TestCore.serverID, relative: relative, row: row) == nil)
    }

    @Test func countsChunksFromBothRegionExtensionsAndAcceptsAnEmptyRegion() async throws {
        let (url, relative) = try TestCore.workspace("minecraft-regions")
        try write(regionHeader(entries: [0, 19]), to: "region/r.0.0.mca", in: url)
        try write(regionHeader(entries: [4]), to: "region/r.1.0.mcr", in: url)
        try write(regionHeader(entries: []), to: "region/r.empty.mca", in: url)

        let modern = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/region/r.0.0.mca", row: Fixtures.row("r.0.0.mca"))
        let legacy = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/region/r.1.0.mcr", row: Fixtures.row("r.1.0.mcr"))
        let empty = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/region/r.empty.mca", row: Fixtures.row("r.empty.mca"))

        #expect(modern == .regionChunks(2))
        #expect(legacy == .regionChunks(1))
        #expect(empty == .regionChunks(0))
    }

    @Test func malformedOrMissingMinecraftFilesAndUnknownExtensionsHaveNoFacts() async throws {
        let (url, relative) = try TestCore.workspace("minecraft-invalid")
        try write([1, 2, 3], to: "short.mca", in: url)
        try TestDirectory.write("not NBT", to: "bad.nbt", in: url)
        try write(simpleNbt(), to: "valid.dat", in: url)

        let shortRegion = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/short.mca", row: Fixtures.row("short.mca"))
        let missingRegion = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/missing.mca", row: Fixtures.row("missing.mca"))
        let invalidNbt = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/bad.nbt", row: Fixtures.row("bad.nbt"))
        let missingNbt = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/missing.dat", row: Fixtures.row("missing.dat"))
        let unknown = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/valid.txt", row: Fixtures.row("valid.txt"))
        let nbt = await MinecraftFacts.load(
            serverID: TestCore.serverID, relative: "\(relative)/valid.dat", row: Fixtures.row("valid.dat"))

        #expect(shortRegion == nil)
        #expect(missingRegion == nil)
        #expect(invalidNbt == nil)
        #expect(missingNbt == nil)
        #expect(unknown == nil)
        #expect(nbt == .nbtTags(2))
    }

    @Test func aWorldsFactsAreShownInOrderAndMissingOnesLeftOut() async throws {
        let workspace = try TestCore.workspace("minecraft-facts-shown")
        try write(worldLevelData(), to: "world/level.dat", in: workspace.url)
        let world = try #require(
            await MinecraftFacts.load(
                serverID: TestCore.serverID, relative: "\(workspace.relative)/world",
                row: Fixtures.row("world", directory: true)))
        let facts = world.filesFacts
        #expect(facts.count == 6)
        #expect(facts.prefix(3).map(\.value) == ["Survival World", "-42", "1.21.10"])
        #expect(facts.last?.value.contains("2023") == true)
    }

    @Test func countsAreOneFactEach() {
        #expect(MinecraftFacts.regionChunks(1_024).filesFacts.map(\.value) == ["1,024"])
        #expect(MinecraftFacts.nbtTags(7).filesFacts.map(\.value) == ["7"])
    }
}
