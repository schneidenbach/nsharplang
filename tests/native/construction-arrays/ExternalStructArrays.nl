namespace NSharpLang.ConstructionArrays.Tests

import System
import System.Linq

// Arrays whose element is a closed, non-generic external struct: `decimal` (not an IL primitive),
// `DateTime` and `TimeSpan`. Each is an ordinary CLR array whose element load, store and address
// take the element handle, exactly as a `Guid[]` or an array of a struct declared here.

func FirstDecimal(xs: decimal[]): decimal => xs[0]

func DecimalTotal(xs: decimal[]): decimal {
    sum := 0m
    for x in xs {
        sum += x
    }
    return sum
}

func DecimalLiteralLength(): int {
    ds := [1.5m, 2.5m]
    return ds.Length
}

func DecimalNewArray(): decimal {
    zs := new decimal[3]
    zs[1] = 4.25m
    return zs[1] + zs[0]
}

func DecimalTypedLocals(): string {
    prices: decimal[] = [1.5m, 2.5m]
    blanks: decimal[] = new decimal[2]
    blanks[0] = 9m
    return FirstDecimal(prices).ToString() + " " + blanks[0].ToString() + " " + DecimalTotal(prices).ToString() + " " + prices.Sum().ToString() + " " + prices[^1].ToString()
}

func DecimalParams(params xs: decimal[]): int => xs.Length

class DecimalLedger {
    Amounts: decimal[]

    constructor(amounts: decimal[]) {
        Amounts = amounts
    }

    func Largest(): decimal {
        best := Amounts[0]
        for a in Amounts {
            if a > best {
                best = a
            }
        }
        return best
    }
}

record DecimalPrices {
    Values: decimal[]
}

func DecimalMembers(): string {
    ledger := new DecimalLedger([1m, 7.5m, 3m])
    prices := new DecimalPrices { Values: [2m] }
    jagged := new decimal[][2]
    jagged[0] = [5m]
    return ledger.Largest().ToString() + " " + prices.Values[0].ToString() + " " + jagged[0][0].ToString()
}

func DateAndSpanArrays(): string {
    dates := new DateTime[2]
    dates[0] = new DateTime(2020, 1, 2)
    spans := new TimeSpan[2]
    spans[1] = TimeSpan.FromSeconds(3.0)
    days := [new DateTime(2020, 1, 1), new DateTime(2021, 1, 1)]
    return dates[0].Year.ToString() + " " + spans[1].TotalSeconds.ToString() + " " + days[1].Year.ToString() + " " + dates[1].Year.ToString()
}
