import Foundation

@MainActor
func formatTests() {
    T.suite("fmtPrice keeps about five significant figures") {
        T.equal(fmtPrice(54_236.4), "54,236")
        T.equal(fmtPrice(1_579.13), "1,579.1")
        T.equal(fmtPrice(139.384), "139.38")
        T.equal(fmtPrice(62.9264), "62.926")
        T.equal(fmtPrice(1.23456), "1.2346")
        T.equal(fmtPrice(0.78332), "0.78332")
        T.equal(fmtPrice(0.00001234), "0.00001234")
        T.equal(fmtPrice(2), "2.00")
        T.equal(fmtPrice(0), "0.00")
        T.equal(fmtPrice(nil), "—")
        T.equal(fmtPrice(.nan), "—")
    }

    T.suite("fmtUSD") {
        T.equal(fmtUSD(1234.5), "$1,234.50")
        T.equal(fmtUSD(-12.3), "-$12.30")
        T.equal(fmtUSD(12.3, signed: true), "+$12.30")
        T.equal(fmtUSD(-12.3, signed: true), "-$12.30")
        T.equal(fmtUSD(0, signed: true), "$0.00")
        T.equal(fmtUSD(nil), "—")
    }

    T.suite("fmtCompactUSD") {
        T.equal(fmtCompactUSD(1_230_000_000), "$1.23B")
        T.equal(fmtCompactUSD(45_600_000), "$45.6M")
        T.equal(fmtCompactUSD(789_000), "$789K")
        T.equal(fmtCompactUSD(-2_500), "-$2.50K")
        T.equal(fmtCompactUSD(12), "$12.0")
    }

    T.suite("fmtBarMoney abbreviates only when it has to") {
        T.equal(fmtBarMoney(12.4), "+12.40")
        T.equal(fmtBarMoney(-16.87, dollar: true), "-$16.87")
        T.equal(fmtBarMoney(-182.3), "-182")
        T.equal(fmtBarMoney(12_480), "+12,480")
        T.equal(fmtBarMoney(-173_200), "-173.2K")
        T.equal(fmtBarMoney(4_930_000), "+4.93M")
        T.equal(fmtBarMoney(99.996), "+100")
        T.equal(fmtBarMoney(nil), "—")
    }

    T.suite("fmtPct") {
        T.equal(fmtPct(0.0123), "+1.23%")
        T.equal(fmtPct(-0.0418), "-4.18%")
        T.equal(fmtPct(0.0123, signed: false), "1.23%")
        T.equal(fmtPct(0), "0.00%")
        T.equal(fmtPct(nil), "—")
    }

    T.suite("fmtSize drops the sign and trailing zeros") {
        T.equal(fmtSize(-11.71553), "11.71553")
        T.equal(fmtSize(40), "40")
        T.equal(fmtSize(1234.5), "1,234.5")
    }

    T.suite("parsePrice accepts what people type") {
        T.close(parsePrice("54,236.5"), 54_236.5)
        T.close(parsePrice("54236,5"), 54_236.5)
        T.close(parsePrice("54,236"), 54_236)
        T.close(parsePrice("1,234,567"), 1_234_567)
        T.close(parsePrice("$0.0935"), 0.0935)
        T.close(parsePrice(" 1 000 "), 1_000)
        T.equal(parsePrice(""), nil)
        T.equal(parsePrice("abc"), nil)
        T.equal(parsePrice("0"), nil)
        T.equal(parsePrice("-5"), nil)
    }

    T.suite("wallet addresses") {
        let wallet = "0x1234567890abcdef1234567890ABCDEF12345678"
        T.yes(isValidWallet(wallet))
        T.yes(isValidWallet("  \(wallet)\n"))
        T.yes(!isValidWallet(String(wallet.dropLast())))
        T.yes(!isValidWallet("1x" + wallet.dropFirst(2)))
        T.yes(!isValidWallet(wallet.replacingOccurrences(of: "a", with: "g")))
        T.yes(!isValidWallet(""))
        T.equal(shortWallet(wallet), "0x1234…5678")
        T.equal(shortWallet("0x12"), "0x12")
    }

    T.suite("roundPrice rounds to five significant figures") {
        T.close(roundPrice(54_236.47), 54_236)
        T.close(roundPrice(1_579.136), 1_579.1)
        T.close(roundPrice(62.92649), 62.926)
        T.close(roundPrice(0.783324), 0.78332)
        T.close(roundPrice(0), 0)
    }
}
