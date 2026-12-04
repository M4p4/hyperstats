import Foundation

@MainActor
func formatTests() {
    Expect.suite("fmtPrice keeps about five significant figures") {
        Expect.equal(fmtPrice(54_236.4), "54,236")
        Expect.equal(fmtPrice(1_579.13), "1,579.1")
        Expect.equal(fmtPrice(139.384), "139.38")
        Expect.equal(fmtPrice(62.9264), "62.926")
        Expect.equal(fmtPrice(1.23456), "1.2346")
        Expect.equal(fmtPrice(0.78332), "0.78332")
        Expect.equal(fmtPrice(0.00001234), "0.00001234")
        Expect.equal(fmtPrice(2), "2.00")
        Expect.equal(fmtPrice(0), "0.00")
        Expect.equal(fmtPrice(nil), "—")
        Expect.equal(fmtPrice(.nan), "—")
    }

    Expect.suite("fmtUSD") {
        Expect.equal(fmtUSD(1234.5), "$1,234.50")
        Expect.equal(fmtUSD(-12.3), "-$12.30")
        Expect.equal(fmtUSD(12.3, signed: true), "+$12.30")
        Expect.equal(fmtUSD(-12.3, signed: true), "-$12.30")
        Expect.equal(fmtUSD(0, signed: true), "$0.00")
        Expect.equal(fmtUSD(nil), "—")
    }

    Expect.suite("fmtCompactUSD") {
        Expect.equal(fmtCompactUSD(1_230_000_000), "$1.23B")
        Expect.equal(fmtCompactUSD(45_600_000), "$45.6M")
        Expect.equal(fmtCompactUSD(789_000), "$789K")
        Expect.equal(fmtCompactUSD(-2_500), "-$2.50K")
        Expect.equal(fmtCompactUSD(12), "$12.0")
    }

    Expect.suite("fmtBarMoney abbreviates only when it has to") {
        Expect.equal(fmtBarMoney(12.4), "+12.40")
        Expect.equal(fmtBarMoney(-16.87, dollar: true), "-$16.87")
        Expect.equal(fmtBarMoney(-182.3), "-182")
        Expect.equal(fmtBarMoney(12_480), "+12,480")
        Expect.equal(fmtBarMoney(-173_200), "-173.2K")
        Expect.equal(fmtBarMoney(4_930_000), "+4.93M")
        Expect.equal(fmtBarMoney(99.996), "+100")
        Expect.equal(fmtBarMoney(nil), "—")
    }

    Expect.suite("fmtPct") {
        Expect.equal(fmtPct(0.0123), "+1.23%")
        Expect.equal(fmtPct(-0.0418), "-4.18%")
        Expect.equal(fmtPct(0.0123, signed: false), "1.23%")
        Expect.equal(fmtPct(0), "0.00%")
        Expect.equal(fmtPct(nil), "—")
    }

    Expect.suite("fmtSize drops the sign and trailing zeros") {
        Expect.equal(fmtSize(-11.71553), "11.71553")
        Expect.equal(fmtSize(40), "40")
        Expect.equal(fmtSize(1234.5), "1,234.5")
    }

    Expect.suite("parsePrice accepts what people type") {
        Expect.close(parsePrice("54,236.5"), 54_236.5)
        Expect.close(parsePrice("54236,5"), 54_236.5)
        Expect.close(parsePrice("54,236"), 54_236)
        Expect.close(parsePrice("1,234,567"), 1_234_567)
        Expect.close(parsePrice("$0.0935"), 0.0935)
        Expect.close(parsePrice(" 1 000 "), 1_000)
        Expect.equal(parsePrice(""), nil)
        Expect.equal(parsePrice("abc"), nil)
        Expect.equal(parsePrice("0"), nil)
        Expect.equal(parsePrice("-5"), nil)
    }

    Expect.suite("wallet addresses") {
        let wallet = "0x1234567890abcdef1234567890ABCDEF12345678"
        Expect.yes(isValidWallet(wallet))
        Expect.yes(isValidWallet("  \(wallet)\n"))
        Expect.yes(!isValidWallet(String(wallet.dropLast())))
        Expect.yes(!isValidWallet("1x" + wallet.dropFirst(2)))
        Expect.yes(!isValidWallet(wallet.replacingOccurrences(of: "a", with: "g")))
        Expect.yes(!isValidWallet(""))
        Expect.equal(shortWallet(wallet), "0x1234…5678")
        Expect.equal(shortWallet("0x12"), "0x12")
    }

    Expect.suite("roundPrice rounds to five significant figures") {
        Expect.close(roundPrice(54_236.47), 54_236)
        Expect.close(roundPrice(1_579.136), 1_579.1)
        Expect.close(roundPrice(62.92649), 62.926)
        Expect.close(roundPrice(0.783324), 0.78332)
        Expect.close(roundPrice(0), 0)
    }
}
