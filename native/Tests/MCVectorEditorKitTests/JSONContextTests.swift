// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("JSON cursor parsing")
struct JSONContextTests {
    @Test func objectKeyValueAndSiblingStatesProduceExpectedContexts() {
        let keyText = "{\"first\": 1, \"sec\"}"
        let keySource = keyText as NSString
        let keyCursor = keySource.range(of: "sec").location + 3
        var keyParser = JSONCursorParser(source: keySource, cursor: keyCursor)
        let key = keyParser.context()

        let valueText = "{\"name\": \"server\"}"
        let valueSource = valueText as NSString
        let valueCursor = valueSource.range(of: "server").location + 3
        var valueParser = JSONCursorParser(source: valueSource, cursor: valueCursor)
        let value = valueParser.context()

        #expect(key?.path.isEmpty == true)
        #expect(key?.isValue == false)
        #expect(key?.prefix == "sec")
        #expect(key?.siblings == ["first"])
        #expect(value?.path == ["name"])
        #expect(value?.isValue == true)
        #expect(value?.prefix == "ser")
        #expect(value?.rawValue == "\"server\"")
    }

    @Test func emptyObjectAndArrayValuesAreAvailableAtTheirCursorBoundaries() {
        let emptyObject = "{\"name\": }"
        var objectParser = JSONCursorParser(
            source: emptyObject as NSString, cursor: (emptyObject as NSString).range(of: "}").location)
        let objectValue = objectParser.context()

        let emptyAfterColon = "{\"name\": ,}"
        var commaParser = JSONCursorParser(
            source: emptyAfterColon as NSString, cursor: (emptyAfterColon as NSString).range(of: ",").location)
        let commaValue = commaParser.context()

        let array = "["
        var arrayParser = JSONCursorParser(source: array as NSString, cursor: 1)
        let arrayValue = arrayParser.context()

        #expect(objectValue?.path == ["name"])
        #expect(objectValue?.isValue == true)
        #expect(objectValue?.range == NSRange(location: (emptyObject as NSString).length - 1, length: 0))
        #expect(commaValue?.path == ["name"])
        #expect(
            commaValue?.range == NSRange(location: (emptyAfterColon as NSString).range(of: ",").location, length: 0))
        #expect(arrayValue?.path == ["[]"])
        #expect(arrayValue?.isValue == true)
    }

    @Test func nestedArrayPathsAndScalarValuesUseJSONPaths() {
        let text = "{\"items\": [{\"name\": \"a\\\"b\"}]}"
        let source = text as NSString
        let name = source.range(of: "a\\\"b")
        var parser = JSONCursorParser(source: source, cursor: name.location + name.length - 1)
        let context = parser.context()

        #expect(context?.path == ["items", "[]", "name"])
        #expect(context?.isValue == true)

        let scalar = "[tru]"
        var scalarParser = JSONCursorParser(source: scalar as NSString, cursor: 4)
        let scalarContext = scalarParser.context()
        #expect(scalarContext?.path == ["[]"])
        #expect(scalarContext?.rawValue == "tru")
        #expect(scalarContext?.prefix == "tru")
    }

    /// Used to drop the escaped quote: unquotedPrefix removed any last quote.
    @Test func escapedStringPrefixIncludesEscapedQuote() {
        let text = "{\"items\": [{\"name\": \"a\\\"b\"}]}"
        let source = text as NSString
        let value = source.range(of: "a\\\"b")
        var parser = JSONCursorParser(source: source, cursor: value.location + value.length - 1)

        #expect(parser.context()?.prefix == "a\"")
    }

    @Test func cursorsOutsideContextsAndMalformedTrailingTextReturnNil() {
        var emptyParser = JSONCursorParser(source: "" as NSString, cursor: 0)
        var closedParser = JSONCursorParser(source: "{}" as NSString, cursor: 2)
        var outOfRangeParser = JSONCursorParser(source: "{}" as NSString, cursor: 20)

        #expect(emptyParser.context() == nil)
        #expect(closedParser.context() == nil)
        #expect(outOfRangeParser.context() == nil)
    }
}
