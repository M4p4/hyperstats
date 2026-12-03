import Foundation

private let enUS = Locale(identifier: "en_US")

/// Price with roughly five significant figures, like the Hyperliquid UI.
func fmtPrice(_ p: Double?) -> String {
    guard let p, p.isFinite else { return "—" }
    let a = abs(p)
    let maxDecimals: Int
    switch a {
    case 10_000...: maxDecimals = 0
    case 1_000...: maxDecimals = 1
    case 100...: maxDecimals = 2
    case 10...: maxDecimals = 3
    case 1...: maxDecimals = 4
    case 0: maxDecimals = 2
    default: maxDecimals = min(8, 4 + Int(ceil(-log10(a))))
    }
    let minDecimals = min(2, maxDecimals)
    return p.formatted(.number.precision(.fractionLength(minDecimals...maxDecimals)).grouping(.automatic).locale(enUS))
}

/// "$1,234.56", "-$12.30"; `signed` adds an explicit "+".
func fmtUSD(_ v: Double?, signed: Bool = false, decimals: Int = 2) -> String {
    guard let v, v.isFinite else { return "—" }
    let body = abs(v).formatted(.number.precision(.fractionLength(decimals)).grouping(.automatic).locale(enUS))
    let sign = v < 0 ? "-" : (signed && v > 0 ? "+" : "")
    return "\(sign)$\(body)"
}

/// "$1.23B", "$45.6M", "$789K".
func fmtCompactUSD(_ v: Double?) -> String {
    guard let v, v.isFinite else { return "—" }
    let a = abs(v)
    let sign = v < 0 ? "-" : ""
    func f(_ x: Double, _ suffix: String) -> String {
        let d = x >= 100 ? 0 : (x >= 10 ? 1 : 2)
        return "\(sign)$" + x.formatted(.number.precision(.fractionLength(d)).locale(enUS)) + suffix
    }
    switch a {
    case 1e9...: return f(a / 1e9, "B")
    case 1e6...: return f(a / 1e6, "M")
    case 1e3...: return f(a / 1e3, "K")
    default: return f(a, "")
    }
}

/// Signed amount for the menu bar: exact while short, abbreviated beyond that:
/// "+12.40", "-182", "+12,480", "-173.2K", "+4.93M". `dollar` adds "$".
func fmtBarMoney(_ v: Double?, dollar: Bool = false) -> String {
    guard let v, v.isFinite else { return "—" }
    let a = abs(v)
    let prefix = (v < 0 ? "-" : "+") + (dollar ? "$" : "")
    func f(_ x: Double, _ decimals: Int, _ suffix: String) -> String {
        prefix + x.formatted(.number.precision(.fractionLength(decimals)).grouping(.automatic).locale(enUS)) + suffix
    }
    switch a {
    case 1e9...: return f(a / 1e9, 2, "B")
    case 1e6...: return f(a / 1e6, 2, "M")
    case 99_999.5...: return f(a / 1e3, 1, "K")
    case 99.995...: return f(a, 0, "")
    default: return f(a, 2, "")
    }
}

/// Fraction → "+1.23%".
func fmtPct(_ fraction: Double?, signed: Bool = true, decimals: Int = 2) -> String {
    guard let fraction, fraction.isFinite else { return "—" }
    let v = fraction * 100
    let body = abs(v).formatted(.number.precision(.fractionLength(decimals)).locale(enUS))
    let sign = v < 0 ? "-" : (signed && v > 0 ? "+" : "")
    return "\(sign)\(body)%"
}

func fmtSize(_ v: Double) -> String {
    abs(v).formatted(.number.precision(.fractionLength(0...5)).grouping(.automatic).locale(enUS))
}

/// Parses user-typed prices: "54,236.5", "54236,5", "$0.0935".
func parsePrice(_ text: String) -> Double? {
    var s = text.trimmingCharacters(in: .whitespaces)
        .replacingOccurrences(of: "$", with: "")
        .replacingOccurrences(of: " ", with: "")
    guard !s.isEmpty else { return nil }
    if s.contains(",") {
        if s.contains(".") {
            s = s.replacingOccurrences(of: ",", with: "")
        } else {
            let parts = s.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2, parts[1].count != 3 {
                s = s.replacingOccurrences(of: ",", with: ".")      // decimal comma
            } else {
                s = s.replacingOccurrences(of: ",", with: "")       // thousands separators
            }
        }
    }
    guard let v = Double(s), v.isFinite, v > 0 else { return nil }
    return v
}

func isValidWallet(_ s: String) -> Bool {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard t.count == 42, t.hasPrefix("0x") else { return false }
    return t.dropFirst(2).allSatisfy { $0.isHexDigit }
}

func shortWallet(_ s: String) -> String {
    guard s.count > 12 else { return s }
    return "\(s.prefix(6))…\(s.suffix(4))"
}

func relativeTime(_ date: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .abbreviated
    f.locale = enUS
    if Date().timeIntervalSince(date) < 5 { return "just now" }
    return f.localizedString(for: date, relativeTo: Date())
}

/// Rounds to five significant figures, the precision Hyperliquid prices use.
func roundPrice(_ p: Double) -> Double {
    guard p > 0, p.isFinite else { return p }
    let factor = pow(10, 5 - ceil(log10(p)))
    return (p * factor).rounded() / factor
}
