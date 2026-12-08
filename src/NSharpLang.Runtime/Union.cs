using System;
using System.Collections.Generic;
using System.Runtime.CompilerServices;

namespace NSharpLang.Runtime;

/// <summary>Runtime representation for N# anonymous two-arm union types.</summary>
public readonly struct Union<T0, T1> : IEquatable<Union<T0, T1>>
{
    private readonly T0? _arm0;
    private readonly T1? _arm1;
    private readonly byte _indexPlusOne;

    public Union(T0 value) => (_arm0, _arm1, _indexPlusOne) = (value, default, 1);

    public Union(T1 value) => (_arm0, _arm1, _indexPlusOne) = (default, value, 2);

    public int Index => _indexPlusOne - 1;

    public object? Value => _indexPlusOne switch
    {
        1 => _arm0,
        2 => _arm1,
        _ => throw CreateUninitializedException()
    };

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public bool Is<T>() => _indexPlusOne switch
    {
        1 => typeof(T) == typeof(T0) || typeof(T).IsAssignableFrom(typeof(T0)),
        2 => typeof(T) == typeof(T1) || typeof(T).IsAssignableFrom(typeof(T1)),
        _ => throw CreateUninitializedException()
    };

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public bool TryGet<T>(out T value)
    {
        if (_indexPlusOne == 1) return TryConvertArm(_arm0, out value);
        if (_indexPlusOne == 2) return TryConvertArm(_arm1, out value);
        value = default!;
        return false;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public T As<T>()
    {
        ThrowIfUninitialized();
        if (TryGet<T>(out var value)) return value;
        throw new InvalidCastException($"Union value at index {Index} cannot be read as '{typeof(T).FullName ?? typeof(T).Name}'.");
    }

    public TResult Match<TResult>(Func<T0, TResult> arm0, Func<T1, TResult> arm1)
    {
        ArgumentNullException.ThrowIfNull(arm0);
        ArgumentNullException.ThrowIfNull(arm1);
        return _indexPlusOne switch
        {
            1 => arm0(_arm0!),
            2 => arm1(_arm1!),
            _ => throw CreateUninitializedException()
        };
    }

    public void Switch(Action<T0> arm0, Action<T1> arm1)
    {
        ArgumentNullException.ThrowIfNull(arm0);
        ArgumentNullException.ThrowIfNull(arm1);
        switch (_indexPlusOne)
        {
            case 1: arm0(_arm0!); return;
            case 2: arm1(_arm1!); return;
            default: throw CreateUninitializedException();
        }
    }

    public bool Equals(Union<T0, T1> other) => _indexPlusOne == other._indexPlusOne && _indexPlusOne switch
    {
        0 => true,
        1 => EqualityComparer<T0?>.Default.Equals(_arm0, other._arm0),
        2 => EqualityComparer<T1?>.Default.Equals(_arm1, other._arm1),
        _ => false
    };

    public override bool Equals(object? obj) => obj is Union<T0, T1> other && Equals(other);

    public override int GetHashCode() => _indexPlusOne switch
    {
        1 => HashCode.Combine(_indexPlusOne, _arm0 is null ? 0 : EqualityComparer<T0?>.Default.GetHashCode(_arm0)),
        2 => HashCode.Combine(_indexPlusOne, _arm1 is null ? 0 : EqualityComparer<T1?>.Default.GetHashCode(_arm1)),
        _ => HashCode.Combine(_indexPlusOne, 0)
    };

    public override string ToString() => _indexPlusOne switch
    {
        1 => _arm0?.ToString() ?? string.Empty,
        2 => _arm1?.ToString() ?? string.Empty,
        _ => string.Empty
    };

    public static bool operator ==(Union<T0, T1> left, Union<T0, T1> right) => left.Equals(right);

    public static bool operator !=(Union<T0, T1> left, Union<T0, T1> right) => !left.Equals(right);

    public static implicit operator Union<T0, T1>(T0 value) => new(value);

    public static implicit operator Union<T0, T1>(T1 value) => new(value);

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool TryConvertArm<TArm, T>(TArm? arm, out T value)
    {
        if (typeof(T) == typeof(TArm))
        {
            var copy = arm!;
            value = Unsafe.As<TArm, T>(ref copy);
            return true;
        }
        if (typeof(T).IsAssignableFrom(typeof(TArm)))
        {
            object? boxed = arm;
            if (boxed is T typed) { value = typed; return true; }
            if (boxed is null && default(T) is null) { value = default!; return true; }
        }
        value = default!;
        return false;
    }

    private void ThrowIfUninitialized() { if (_indexPlusOne == 0) throw CreateUninitializedException(); }

    private static InvalidOperationException CreateUninitializedException() => new("The union value was not initialized with either arm.");
}
