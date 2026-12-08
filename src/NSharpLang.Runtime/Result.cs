using System;
using System.Collections.Generic;
using System.Diagnostics.CodeAnalysis;
using System.Runtime.CompilerServices;

namespace NSharpLang.Runtime;

/// <summary>
/// Allocation-free two-arm result value used by Systems N# hot APIs.
/// </summary>
public readonly struct Result<TOk, TErr> : IEquatable<Result<TOk, TErr>>
{
    private const MethodImplOptions HotPathImpl =
        MethodImplOptions.AggressiveInlining | MethodImplOptions.AggressiveOptimization;

    private readonly TOk? _ok;
    private readonly TErr? _err;
    private readonly byte _state;

    [MethodImpl(HotPathImpl)]
    private Result(TOk? ok, TErr? err, byte state)
    {
        _ok = ok;
        _err = err;
        _state = state;
    }

    public bool IsOk
    {
        [MethodImpl(HotPathImpl)]
        get => _state == 1;
    }

    public bool IsErr
    {
        [MethodImpl(HotPathImpl)]
        get => _state == 2;
    }

    public TOk OkValue
    {
        [MethodImpl(HotPathImpl)]
        get
        {
            if (_state != 1) ThrowNotOk();
            return _ok!;
        }
    }

    public TErr ErrValue
    {
        [MethodImpl(HotPathImpl)]
        get
        {
            if (_state != 2) ThrowNotErr();
            return _err!;
        }
    }

    /// <summary>
    /// Gets the Ok payload without checking the tag. Systems hot paths should
    /// only use this after proving <see cref="IsOk"/> for the same value.
    /// </summary>
    public TOk OkValueUnchecked
    {
        [MethodImpl(HotPathImpl)]
        get => _ok!;
    }

    /// <summary>
    /// Gets the Err payload without checking the tag. Systems hot paths should
    /// only use this after proving <see cref="IsErr"/> for the same value.
    /// </summary>
    public TErr ErrValueUnchecked
    {
        [MethodImpl(HotPathImpl)]
        get => _err!;
    }

    [MethodImpl(HotPathImpl)]
    public static Result<TOk, TErr> Ok(TOk value) => new(value, default, 1);

    [MethodImpl(HotPathImpl)]
    public static Result<TOk, TErr> Err(TErr error) => new(default, error, 2);

    [MethodImpl(HotPathImpl)]
    public bool TryGetOk(out TOk value)
    {
        if (_state == 1)
        {
            value = _ok!;
            return true;
        }

        value = default!;
        return false;
    }

    [MethodImpl(HotPathImpl)]
    public bool TryGetErr(out TErr error)
    {
        if (_state == 2)
        {
            error = _err!;
            return true;
        }

        error = default!;
        return false;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public TResult Match<TResult>(Func<TOk, TResult> ok, Func<TErr, TResult> err)
    {
        ArgumentNullException.ThrowIfNull(ok);
        ArgumentNullException.ThrowIfNull(err);

        return _state switch
        {
            1 => ok(_ok!),
            2 => err(_err!),
            _ => throw CreateUninitializedException()
        };
    }

    public bool Equals(Result<TOk, TErr> other)
    {
        if (_state != other._state)
            return false;

        return _state switch
        {
            0 => true,
            1 => EqualityComparer<TOk?>.Default.Equals(_ok, other._ok),
            2 => EqualityComparer<TErr?>.Default.Equals(_err, other._err),
            _ => false
        };
    }

    public override bool Equals(object? obj)
        => obj is Result<TOk, TErr> other && Equals(other);

    public override int GetHashCode()
        => _state switch
        {
            1 => HashCode.Combine(_state, _ok),
            2 => HashCode.Combine(_state, _err),
            _ => 0
        };

    public override string ToString()
        => _state switch
        {
            1 => _ok?.ToString() ?? string.Empty,
            2 => _err?.ToString() ?? string.Empty,
            _ => string.Empty
        };

    public static bool operator ==(Result<TOk, TErr> left, Result<TOk, TErr> right)
        => left.Equals(right);

    public static bool operator !=(Result<TOk, TErr> left, Result<TOk, TErr> right)
        => !left.Equals(right);

    [DoesNotReturn, MethodImpl(MethodImplOptions.NoInlining)]
    private static void ThrowNotOk()
        => throw new InvalidOperationException("Result does not contain an Ok value.");

    [DoesNotReturn, MethodImpl(MethodImplOptions.NoInlining)]
    private static void ThrowNotErr()
        => throw new InvalidOperationException("Result does not contain an Err value.");

    private static InvalidOperationException CreateUninitializedException()
        => new("The result value was not initialized with either arm.");
}

public static class ResultFactory
{
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static Result<TOk, TErr> Ok<TOk, TErr>(TOk value)
        => Result<TOk, TErr>.Ok(value);

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public static Result<TOk, TErr> Err<TOk, TErr>(TErr error)
        => Result<TOk, TErr>.Err(error);
}
