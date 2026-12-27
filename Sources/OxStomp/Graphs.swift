import Foundation

/// A time as the pedal writes it: "420 ms" -> 420, "1.16 s" -> 1160. Anything else, such as a note value, gives 0.
func milliseconds(_ text: String) -> Double {
    let unit = text.split(separator: " ").last
    return unit == "ms" ? amount(text) ?? 0 : unit == "s" ? (amount(text) ?? 0) * 1000 : 0
}

/// First number in the pedal's own text, honouring a "k" suffix: "4.00 k" -> 4000.
func amount(_ text: String?) -> Double? {
    guard let t = text, let r = t.range(of: #"-?\d+(\.\d+)?"#, options: .regularExpression), let v = Double(t[r]) else { return nil }
    return t[r.upperBound...].trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("k") ? v * 1000 : v
}
