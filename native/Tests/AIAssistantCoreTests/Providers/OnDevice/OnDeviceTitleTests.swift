// SPDX-License-Identifier: AGPL-3.0-only
import Testing

@testable import AIAssistantCore

struct OnDeviceTitleTests {
    @Test func namesTheRequestsLanguage() {
        #expect(OnDeviceTitle.languageName(of: "Start the server, please, and tell me when it is ready.") == "English")
        #expect(OnDeviceTitle.languageName(of: "サーバーを起動して、準備ができたら教えてください。") == "Japanese")
        #expect(OnDeviceTitle.languageName(of: "") == nil)
    }

    /// A real reply of the on-device model to "Start the server, please." (Markdown, quotes, Spanish).
    @Test func dropsATitleInAnotherLanguage() {
        let request = "Start the server, please, and tell me when players can join."
        #expect(OnDeviceTitle.title(from: #"**"Iniciar servidor Minecraft"**"#, request: request) == nil)
    }

    @Test func stripsMarkdownAndQuotesAroundTheTitle() {
        let request = "Which plugins are installed on the server, and are any of them out of date?"
        #expect(
            OnDeviceTitle.title(from: #"**"Installed plugins check"**"#, request: request) == "Installed plugins check")
        #expect(
            OnDeviceTitle.title(from: "# Backup before updates.\nMore text", request: request)
                == "Backup before updates")
        #expect(OnDeviceTitle.title(from: "「サーバーの状態」", request: "サーバーの状態を教えてください。") == "サーバーの状態")
    }

    @Test func refusesTitlesThatAreTooLong() {
        #expect(OnDeviceTitle.title(from: "One two three four five six seven", request: "hello") == nil)
        #expect(OnDeviceTitle.title(from: String(repeating: "a", count: 41), request: "hello") == nil)
        #expect(OnDeviceTitle.title(from: "  \n ", request: "hello") == nil)
    }
}
