import Foundation

/// First number in the pedal's own text, honouring a "k" suffix: "4.00 k" -> 4000.
func amount(_ text: String?) -> Double? {
    guard let t = text, let r = t.range(of: #"-?\d+(\.\d+)?"#, options: .regularExpression), let v = Double(t[r]) else { return nil }
    return t[r.upperBound...].trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("k") ? v * 1000 : v
}
