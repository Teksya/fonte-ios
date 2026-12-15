import Foundation

// Une série dite à voix haute : « 80 kilos, 8 reps, effort 8 », « 62,5 kg 10 fois », « 45 secondes ».
// Même lecture que src/voice.ts du site.

public struct SpokenSet: Equatable, Sendable {
    public var weight: Double?
    public var reps: Int?
    public var rpe: Double?

    public init(weight: Double? = nil, reps: Int? = nil, rpe: Double? = nil) {
        self.weight = weight; self.reps = reps; self.rpe = rpe
    }

    private static let units: [String: Int] = [
        "zero": 0, "zéro": 0, "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7, "huit": 8,
        "neuf": 9, "dix": 10, "onze": 11, "douze": 12, "treize": 13, "quatorze": 14, "quinze": 15, "seize": 16,
    ]
    private static let tens: [String: Int] = ["vingt": 20, "vingts": 20, "trente": 30, "quarante": 40, "cinquante": 50, "soixante": 60, "cent": 100, "cents": 100]

    /// Remplace les nombres en lettres par des chiffres (« quatre-vingt-cinq » → 85, « soixante-douze » → 72).
    public static func wordsToDigits(_ text: String) -> String {
        func isNumberWord(_ word: String) -> Bool { units[word] != nil || tens[word] != nil }
        func value(_ words: [String]) -> Int {
            var current = 0
            for word in words {
                if word == "cent" || word == "cents" { current = (current == 0 ? 1 : current) * 100; continue }
                if word == "vingt" || word == "vingts" { current = current % 100 == 4 ? current - 4 + 80 : current + 20; continue }
                current += tens[word] ?? units[word] ?? 0
            }
            return current
        }
        // Découpe en gardant les séparateurs, comme split() avec un groupe capturant.
        var tokens: [String] = []
        let separator = try! NSRegularExpression(pattern: #"\s+|[,;.!?]"#)
        let ns = text as NSString
        var start = 0
        for match in separator.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            tokens.append(ns.substring(with: NSRange(location: start, length: match.range.location - start)))
            tokens.append(ns.substring(with: match.range))
            start = match.range.location + match.range.length
        }
        tokens.append(ns.substring(from: start))

        var out: [String] = [], run: [String] = [], pending: [String] = []
        func flush() {
            if !run.isEmpty { out.append(String(value(run))) }
            out.append(contentsOf: pending)
            run = []; pending = []
        }
        for token in tokens {
            let lower = token.lowercased()
            let parts = lower.split(separator: "-").map(String.init).filter { !$0.isEmpty && $0 != "et" }
            let isBlank = !token.isEmpty && token.allSatisfy(\.isWhitespace)
            if !token.trimmingCharacters(in: .whitespaces).isEmpty, !parts.isEmpty, parts.allSatisfy(isNumberWord), !(run.isEmpty && lower == "et") {
                run.append(contentsOf: parts); pending = []
            } else if !run.isEmpty, isBlank || lower == "et" {
                pending.append(token)
            } else {
                flush()
                out.append(token)
            }
        }
        flush()
        return out.joined()
    }

    private static let number = #"(\d+(?:[.,]\d+)?)"#

    private static func replace(_ text: String, _ pattern: String, _ template: String) -> String {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
    }

    private static func first(_ pattern: String, in text: String) -> (range: NSRange, groups: [String])? {
        let regex = try! NSRegularExpression(pattern: pattern)
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let groups = (1..<match.numberOfRanges).compactMap { index -> String? in
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
        return (match.range, groups)
    }

    private static func value(_ text: String?) -> Double? {
        text.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
    }

    public static func parse(_ input: String) -> SpokenSet {
        var text = wordsToDigits(input.lowercased())
        text = replace(text, #"(\d+)\s*(kilos?|kg)\s+et demi"#, "$1.5 $2")
        text = replace(text, #"(\d+)\s*(?:et demi|virgule cinq)"#, "$1.5")
        text = replace(text, #"(\d+)\s*virgule\s*(\d+)"#, "$1.$2")
        text = replace(text, #"(\d),(\d)"#, "$1.$2")

        let effort = #"(?:effort|rpe|difficulté|ressenti)\s*(?:de|à|a)?\s*"# + number
        var rpe: Double?
        if let found = first(effort, in: text) {
            rpe = value(found.groups.first)
            text = (text as NSString).replacingCharacters(in: found.range, with: " ")
        }
        if let r = rpe, r < 1 || r > 10 { rpe = nil }

        var weight = value(first(number + #"\s*(?:kilos?|kg|kilogrammes?)\b"#, in: text)?.groups.first)
        var reps = value(first(number + #"\s*(?:reps?|répétitions?|repetitions?|fois|secondes?|sec)\b"#, in: text)?.groups.first)
        // « 80 x 8 », « 80 par 8 » sans unité : la charge puis les reps.
        if weight == nil, reps == nil, let cross = first(number + #"\s*(?:x|×|par)\s*"# + number, in: text), cross.groups.count == 2 {
            weight = value(cross.groups[0]); reps = value(cross.groups[1])
        }
        // Les nombres seuls complètent ce qui manque, dans l'ordre : charge, reps.
        let regex = try! NSRegularExpression(pattern: number)
        let ns = text as NSString
        let bare = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { value(ns.substring(with: $0.range(at: 1))) }
        let used = [weight, reps].compactMap { $0 }
        let rest = bare.filter { !used.contains($0) }
        if weight == nil, reps == nil, rest.count >= 2 { weight = rest[0]; reps = rest[1] }
        else if weight == nil, reps != nil, !rest.isEmpty { weight = rest[0] }
        else if reps == nil, weight != nil, !rest.isEmpty { reps = rest[0] }
        else if weight == nil, reps == nil, rest.count == 1 { reps = rest[0] }
        return SpokenSet(weight: weight, reps: reps.map { Int($0.rounded()) }, rpe: rpe.map { ($0 * 2).rounded() / 2 })
    }
}
