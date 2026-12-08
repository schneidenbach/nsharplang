namespace NSharpLang.CensusConversions.Tests

import System
import System.Linq

test "a uint widens to long and ulong by zero extension" {
    assert UIntToLong(4294967295u) == 4294967295L
    assert UIntToLong(4000000000u) == 4000000000L
    assert UIntToLong(5u) == 5L
    assert UIntToULong(4000000000u) == 4000000000UL
    assert ConstantUIntToLong() == 4294967295L
}

test "a uint or ulong with the high bit set converts to floating as an unsigned value" {
    assert UIntToDouble(4294967295u) == 4294967295.0
    assert UIntToFloat(4294967295u) == 4294967296.0f
    assert ULongToDouble(18446744073709551615UL) == 18446744073709551616.0
    assert ULongToDouble(9223372036854775808UL) == 9223372036854775808.0
    assert ULongToFloat(18446744073709551615UL) == 18446744073709551616.0f
    assert ConstantUIntToDouble() == 4294967295.0
}

test "a floating value converts to ulong as an unsigned magnitude" {
    assert DoubleToULong(9.3e18) == 9300000000000000000UL
    assert DoubleToULong(1.8e19) == 18000000000000000000UL
    assert FloatToULong(1.0e19f) == 9999999980506447872UL
    assert DoubleToULong(42.9) == 42UL
}

test "signed sources keep their sign-extending conversions" {
    assert ULongToLong(18446744073709551615UL) == -1L
    assert IntToULong(-5) == 18446744073709551611UL
    assert DoubleToLong(-1.5) == -1L
    assert UShortToDouble(65535) == 65535.0
}

test "an annotated foreach element converts a uint the way the cast does" {
    values: uint[] = [4294967295u, 1u]
    assert UIntElementsAsDouble(values) == 4294967296.0
    assert UIntElementsAsLong(values) == 4294967296L
}

test "an annotated foreach element inside an iterator converts the way the cast does" {
    uints: uint[] = [4294967295u, 2u]
    assert UIntElementsAsDoubleSequence(uints).ToArray()[0] == 4294967295.0
    assert UIntElementsAsDoubleSequence(uints).ToArray()[1] == 2.0
    ulongs: ulong[] = [18446744073709551615UL]
    assert ULongElementsAsDoubleSequence(ulongs).ToArray()[0] == 18446744073709551616.0
}

test "a checked conversion throws when the target cannot hold the value" {
    assert throws OverflowException {
        CheckedUIntToInt(4000000000u)
    }
    assert throws OverflowException {
        CheckedULongToLong(18446744073709551615UL)
    }
    assert throws OverflowException {
        CheckedIntToUInt(-1)
    }
    assert throws OverflowException {
        CheckedIntToULong(-5)
    }
    assert throws OverflowException {
        CheckedIntToByte(300)
    }
    assert throws OverflowException {
        CheckedDoubleToInt(1.0e10)
    }
}

test "a checked conversion that fits returns the value unchanged" {
    assert CheckedUIntToInt(2147483647u) == 2147483647
    assert CheckedULongToLong(9223372036854775807UL) == 9223372036854775807L
    assert CheckedIntToUInt(7) == 7u
    assert CheckedIntToByte(255) == (byte)255
    assert CheckedDoubleToInt(-12.75) == -12
    assert CheckedUIntToLong(4294967295u) == 4294967295L
    assert CheckedUIntToULong(4294967295u) == 4294967295UL
}

test "a cast inside an interpolation hole reads a uint or ulong as unsigned" {
    assert InterpolatedUIntCasts(4294967295u) == 4294967295.0.ToString() + "|4294967295|" + 4294967296.0f.ToString() + "|4294967295|-1"
    assert InterpolatedULongCasts(18446744073709551615UL) == 18446744073709551616.0.ToString() + "|" + 18446744073709551616.0f.ToString() + "|-1"
    assert InterpolatedSignedCasts(-1, 1.8e19) == "4294967295|18446744073709551615|18000000000000000000|-1"
    assert new UnsignedHolder(4294967295u).Describe() == "v=4294967295"
}
