// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import NaturalLanguage

/// Language and clean-up rules for thread titles made by the on-device model, which is small
/// enough to answer an English request in Spanish or wrap its title in Markdown and quotes.
enum OnDeviceTitle {
    /// The request's language by name ("English", "Japanese"), for the title instruction;
    /// nil when the text is too short or mixed to tell.
    static func languageName(of text: String) -> String? {
        guard let language = dominantLanguage(of: text, minimumConfidence: 0.5) else { return nil }
        return Locale(identifier: "en").localizedString(forLanguageCode: language.rawValue)
    }

    /// The model's reply as a title: one line without Markdown or quotes around it, at most
    /// six words and 40 characters, and not clearly in another language than the request.
    static func title(from reply: String, request: String) -> String? {
        let line =
            reply.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        let title = line.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`*#_.“”‘’「」 "))
        guard !title.isEmpty, title.count <= 40, title.split(whereSeparator: \.isWhitespace).count <= 6 else {
            return nil
        }
        if let asked = dominantLanguage(of: request, minimumConfidence: 0.8),
            let got = dominantLanguage(of: title, minimumConfidence: 0.8),
            asked != got
        {
            return nil
        }
        return title
    }

    private static func dominantLanguage(of text: String, minimumConfidence: Double) -> NLLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
            confidence >= minimumConfidence
        else { return nil }
        return language
    }
}
