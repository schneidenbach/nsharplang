using System.Numerics;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;

namespace NSharpLang.Runtime;

/// <summary>
/// SIMD reduction helpers for recognized counted-reduction loops on integer arrays.
/// Each helper is value-identical to the scalar loop for every (start, end): empty/negative
/// ranges return the identity with no reads, and out-of-bounds ranges fall through to the
/// scalar tail so <see cref="System.IndexOutOfRangeException"/> is thrown at the exact same element.
/// </summary>
public static class SimdReductions
{
    /// <summary>Sum of <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>) for <c>int</c>.</summary>
    public static int SumInt32(int[] array, int start, int end) {
        if (end <= start) return 0;
        var i = start; var sum = start >= 0 && end <= array.Length ? SumVectors(array, ref i, end) : 0;
        for (; i < end; i++) sum += array[i]; return sum;
    }
    /// <summary>Sum of <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>) for <c>long</c>.</summary>
    public static long SumInt64(long[] array, int start, int end) {
        if (end <= start) return 0L;
        var i = start; var sum = start >= 0 && end <= array.Length ? SumVectors(array, ref i, end) : 0L;
        for (; i < end; i++) sum += array[i]; return sum;
    }
    /// <summary>Sum of <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>) for <c>uint</c>.</summary>
    public static uint SumUInt32(uint[] array, int start, int end) {
        if (end <= start) return 0u;
        var i = start; var sum = start >= 0 && end <= array.Length ? SumVectors(array, ref i, end) : 0u;
        for (; i < end; i++) sum += array[i]; return sum;
    }
    /// <summary>Sum of <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>) for <c>ulong</c>.</summary>
    public static ulong SumUInt64(ulong[] array, int start, int end) {
        if (end <= start) return 0UL;
        var i = start; var sum = start >= 0 && end <= array.Length ? SumVectors(array, ref i, end) : 0UL;
        for (; i < end; i++) sum += array[i]; return sum;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining | MethodImplOptions.AggressiveOptimization)]
    private static T SumVectors<T>(T[] array, ref int i, int end) where T : unmanaged
    {
        var lanes = Vector<T>.Count; var remaining = end - i;
        if (remaining < lanes) return default;
        ref var baseRef = ref MemoryMarshal.GetArrayDataReference(array);
        var step = lanes * 4; var acc = Vector<T>.Zero;
        if (remaining >= step)
        {
            Vector<T> a0 = Vector<T>.Zero, a1 = Vector<T>.Zero, a2 = Vector<T>.Zero, a3 = Vector<T>.Zero;
            for (; i <= end - step; i += step)
            {
                a0 += Vector.LoadUnsafe(ref baseRef, (nuint)i);
                a1 += Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes));
                a2 += Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 2));
                a3 += Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 3));
            }
            acc = (a0 + a1) + (a2 + a3);
        }
        for (; i <= end - lanes; i += lanes) acc += Vector.LoadUnsafe(ref baseRef, (nuint)i);
        return Vector.Sum(acc);
    }

    /// <summary>Count of <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>) in [<paramref name="lo"/>, <paramref name="hi"/>].</summary>
    public static int CountInRangeInt32(int[] array, int start, int end, int lo, int hi)
    {
        var count = 0;
        var i = start;
        if (end <= start)
            return count;

        if (start >= 0 && end <= array.Length)
        {
            if (lo > hi)
                return 0;

            var lanes = Vector<int>.Count;
            var remaining = end - start;
            if (remaining >= lanes)
            {
                ref var baseRef = ref MemoryMarshal.GetArrayDataReference(array);
                var step = lanes * 4;
                var vlo = new Vector<int>(lo);
                var vhi = new Vector<int>(hi);
                var acc = Vector<int>.Zero;
                if (remaining >= step)
                {
                    var a0 = Vector<int>.Zero;
                    var a1 = Vector<int>.Zero;
                    var a2 = Vector<int>.Zero;
                    var a3 = Vector<int>.Zero;
                    for (; i <= end - step; i += step)
                    {
                        var v0 = Vector.LoadUnsafe(ref baseRef, (nuint)i);
                        var v1 = Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes));
                        var v2 = Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 2));
                        var v3 = Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 3));
                        a0 -= Vector.GreaterThanOrEqual(v0, vlo) & Vector.LessThanOrEqual(v0, vhi);
                        a1 -= Vector.GreaterThanOrEqual(v1, vlo) & Vector.LessThanOrEqual(v1, vhi);
                        a2 -= Vector.GreaterThanOrEqual(v2, vlo) & Vector.LessThanOrEqual(v2, vhi);
                        a3 -= Vector.GreaterThanOrEqual(v3, vlo) & Vector.LessThanOrEqual(v3, vhi);
                    }
                    acc = (a0 + a1) + (a2 + a3);
                }

                for (; i <= end - lanes; i += lanes)
                {
                    var v = Vector.LoadUnsafe(ref baseRef, (nuint)i);
                    acc -= Vector.GreaterThanOrEqual(v, vlo) & Vector.LessThanOrEqual(v, vhi);
                }

                count += Vector.Sum(acc);
            }
        }

        for (; i < end; i++)
            if (array[i] >= lo && array[i] <= hi)
                count++;

        return count;
    }

    /// <summary>Minimum of <paramref name="seed"/> and <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>).</summary>
    public static int MinInt32(int[] array, int start, int end, int seed)
    {
        var result = seed;
        var i = start;
        if (end <= start)
            return result;

        if (start >= 0 && end <= array.Length)
        {
            var lanes = Vector<int>.Count;
            var remaining = end - start;
            if (remaining >= lanes)
            {
                ref var baseRef = ref MemoryMarshal.GetArrayDataReference(array);
                var step = lanes * 4;
                var folded = new Vector<int>(result);
                if (remaining >= step)
                {
                    var a0 = folded;
                    var a1 = folded;
                    var a2 = folded;
                    var a3 = folded;
                    for (; i <= end - step; i += step)
                    {
                        a0 = Vector.Min(a0, Vector.LoadUnsafe(ref baseRef, (nuint)i));
                        a1 = Vector.Min(a1, Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes)));
                        a2 = Vector.Min(a2, Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 2)));
                        a3 = Vector.Min(a3, Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 3)));
                    }
                    folded = Vector.Min(Vector.Min(a0, a1), Vector.Min(a2, a3));
                }

                for (; i <= end - lanes; i += lanes)
                    folded = Vector.Min(folded, Vector.LoadUnsafe(ref baseRef, (nuint)i));

                for (var lane = 0; lane < lanes; lane++)
                    if (folded[lane] < result)
                        result = folded[lane];
            }
        }

        for (; i < end; i++)
            if (array[i] < result)
                result = array[i];

        return result;
    }

    /// <summary>Maximum of <paramref name="seed"/> and <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>).</summary>
    public static int MaxInt32(int[] array, int start, int end, int seed)
    {
        var result = seed;
        var i = start;
        if (end <= start)
            return result;

        if (start >= 0 && end <= array.Length)
        {
            var lanes = Vector<int>.Count;
            var remaining = end - start;
            if (remaining >= lanes)
            {
                ref var baseRef = ref MemoryMarshal.GetArrayDataReference(array);
                var step = lanes * 4;
                var folded = new Vector<int>(result);
                if (remaining >= step)
                {
                    var a0 = folded;
                    var a1 = folded;
                    var a2 = folded;
                    var a3 = folded;
                    for (; i <= end - step; i += step)
                    {
                        a0 = Vector.Max(a0, Vector.LoadUnsafe(ref baseRef, (nuint)i));
                        a1 = Vector.Max(a1, Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes)));
                        a2 = Vector.Max(a2, Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 2)));
                        a3 = Vector.Max(a3, Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 3)));
                    }
                    folded = Vector.Max(Vector.Max(a0, a1), Vector.Max(a2, a3));
                }

                for (; i <= end - lanes; i += lanes)
                    folded = Vector.Max(folded, Vector.LoadUnsafe(ref baseRef, (nuint)i));

                for (var lane = 0; lane < lanes; lane++)
                    if (folded[lane] > result)
                        result = folded[lane];
            }
        }

        for (; i < end; i++)
            if (array[i] > result)
                result = array[i];

        return result;
    }

    /// <summary>Computes both min and max of <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>) in a single pass.</summary>
    public static (int Min, int Max) MinMaxInt32(int[] array, int start, int end, int seedMin, int seedMax)
    {
        var min = seedMin;
        var max = seedMax;
        var i = start;
        if (end <= start)
            return (min, max);

        if (start >= 0 && end <= array.Length)
        {
            var lanes = Vector<int>.Count;
            var remaining = end - start;
            if (remaining >= lanes)
            {
                ref var baseRef = ref MemoryMarshal.GetArrayDataReference(array);
                var step = lanes * 4;
                var fmin = new Vector<int>(min);
                var fmax = new Vector<int>(max);
                if (remaining >= step)
                {
                    var mn0 = fmin;
                    var mn1 = fmin;
                    var mn2 = fmin;
                    var mn3 = fmin;
                    var mx0 = fmax;
                    var mx1 = fmax;
                    var mx2 = fmax;
                    var mx3 = fmax;
                    for (; i <= end - step; i += step)
                    {
                        var v0 = Vector.LoadUnsafe(ref baseRef, (nuint)i);
                        var v1 = Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes));
                        var v2 = Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 2));
                        var v3 = Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 3));
                        mn0 = Vector.Min(mn0, v0);
                        mn1 = Vector.Min(mn1, v1);
                        mn2 = Vector.Min(mn2, v2);
                        mn3 = Vector.Min(mn3, v3);
                        mx0 = Vector.Max(mx0, v0);
                        mx1 = Vector.Max(mx1, v1);
                        mx2 = Vector.Max(mx2, v2);
                        mx3 = Vector.Max(mx3, v3);
                    }
                    fmin = Vector.Min(Vector.Min(mn0, mn1), Vector.Min(mn2, mn3));
                    fmax = Vector.Max(Vector.Max(mx0, mx1), Vector.Max(mx2, mx3));
                }

                for (; i <= end - lanes; i += lanes)
                {
                    var v = Vector.LoadUnsafe(ref baseRef, (nuint)i);
                    fmin = Vector.Min(fmin, v);
                    fmax = Vector.Max(fmax, v);
                }

                for (var lane = 0; lane < lanes; lane++)
                {
                    if (fmin[lane] < min) min = fmin[lane];
                    if (fmax[lane] > max) max = fmax[lane];
                }
            }
        }

        for (; i < end; i++)
        {
            var v = array[i];
            if (v < min) min = v;
            if (v > max) max = v;
        }

        return (min, max);
    }

    /// <summary>Counts adjacent transitions in <paramref name="array"/>[<paramref name="start"/> .. <paramref name="end"/>) starting from <paramref name="seedPrevious"/>.</summary>
    public static (int Count, int LastPrevious) CountTransitionsInt32(int[] array, int start, int end, int seedPrevious)
    {
        var count = 0;
        var prev = seedPrevious;
        var i = start;
        if (end <= start)
            return (count, prev);

        if (start >= 0 && end <= array.Length)
        {
            if (array[start] != prev)
                count++;

            i = start + 1;
            var lanes = Vector<int>.Count;
            var remaining = end - i;
            if (remaining >= lanes)
            {
                ref var baseRef = ref MemoryMarshal.GetArrayDataReference(array);
                var step = lanes * 4;
                var acc = Vector<int>.Zero;
                if (remaining >= step)
                {
                    var a0 = Vector<int>.Zero;
                    var a1 = Vector<int>.Zero;
                    var a2 = Vector<int>.Zero;
                    var a3 = Vector<int>.Zero;
                    for (; i <= end - step; i += step)
                    {
                        a0 -= ~Vector.Equals(Vector.LoadUnsafe(ref baseRef, (nuint)i), Vector.LoadUnsafe(ref baseRef, (nuint)(i - 1)));
                        a1 -= ~Vector.Equals(Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes)), Vector.LoadUnsafe(ref baseRef, (nuint)(i - 1 + lanes)));
                        a2 -= ~Vector.Equals(Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 2)), Vector.LoadUnsafe(ref baseRef, (nuint)(i - 1 + lanes * 2)));
                        a3 -= ~Vector.Equals(Vector.LoadUnsafe(ref baseRef, (nuint)(i + lanes * 3)), Vector.LoadUnsafe(ref baseRef, (nuint)(i - 1 + lanes * 3)));
                    }
                    acc = (a0 + a1) + (a2 + a3);
                }

                for (; i <= end - lanes; i += lanes)
                    acc -= ~Vector.Equals(Vector.LoadUnsafe(ref baseRef, (nuint)i), Vector.LoadUnsafe(ref baseRef, (nuint)(i - 1)));

                count += Vector.Sum(acc);
            }

            for (; i < end; i++)
                if (array[i] != array[i - 1])
                    count++;

            return (count, array[end - 1]);
        }

        for (; i < end; i++)
        {
            if (array[i] != prev)
                count++;
            prev = array[i];
        }

        return (count, prev);
    }
}
