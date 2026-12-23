using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

# The rule table is written with literal square roots such as `sqrt(3)`, and the
# replacement side is `eval`ed once a rule fires, so those roots have to be built
# exactly rather than by Julia's `sqrt` on an `Int`.
# See https://github.com/JuliaSymbolics/SymbolicIntegration.jl/issues/135

const SI = SymbolicIntegration

# `true` when any numeric literal in `ex` is a floating point number.
function has_inexact_number(ex)
    v = SymbolicUtils.unwrap_const(Symbolics.value(ex))
    if v isa Number
        return real(v) isa AbstractFloat || imag(v) isa AbstractFloat
    end
    SymbolicUtils.iscall(v) || return false
    return any(has_inexact_number, SymbolicUtils.arguments(v))
end

function evaluate_constant(v)
    v = SymbolicUtils.unwrap_const(Symbolics.value(v))
    v isa Number && return ComplexF64(v)
    op, args = SymbolicUtils.operation(v), map(evaluate_constant, SymbolicUtils.arguments(v))
    # The derivative of `log(abs(u))` branches on the sign of the real `u`.
    op === signbit && return signbit(Real(only(args)))
    return op(args...)
end

function is_antiderivative(F, f, x; points = (1 // 4, 1 // 2, 5 // 4))
    residual = Symbolics.expand_derivatives(Differential(x)(F)) - f
    return all(p -> abs(evaluate_constant(substitute(residual, Dict(x => p)))) < 1.0e-10, points)
end

const COUNTED_CALLS = Ref(0)
function counted_constant(n)
    COUNTED_CALLS[] += 1
    return -3
end
@register_symbolic counted_constant(n)

@testset "[RuleBased] Exact roots" begin
    @variables x

    @testset "rubi_sqrt keeps an exact argument exact" begin
        # A perfect square collapses to the integer, as a symbolic constant.
        @test SymbolicUtils.unwrap_const(SI.rubi_sqrt(4)) == 2
        @test isequal(SI.rubi_sqrt(12 // 49), (2 // 7) * SymbolicUtils.term(sqrt, 3))
        @test !has_inexact_number(SI.rubi_sqrt(2))
        @test !has_inexact_number(SI.rubi_sqrt(-2))
        # A symbolic argument must stay on the ordinary `sqrt` path.
        @test isequal(SI.rubi_sqrt(x + 1), sqrt(x + 1))
    end

    @testset "antiderivatives are exact" begin
        r = Num(SI.rubi_sqrt(2))
        for f in [
                1 / (x^2 - 2), 1 / (x^2 + 2), 1 / sqrt(2 + x^2), sqrt(3 - x^2),
                # Rules bind the whole constant of a product and of a sum.
                1 / (1 - r * x), 1 / (2 - r + x^2), 1 / (3 + r + x),
                x^2 / (2 + 4x^2 + x^4), 1 / (2 + 4x^2 + x^4), x^2 / (1 + 3x^2 + x^4),
            ]
            result = integrate(f, x, RuleBasedMethod())
            @test !SI.contains_int(result)
            @test !has_inexact_number(result)
            @test is_antiderivative(result, f, x)
        end
    end

    @testset "a cancelling constant does not get the wrong sign" begin
        # In floating point these two nearly equal terms cancel to `0.0`. The
        # exact value is about 5.0e-9, so it is positive, and these predicates
        # choose rule branches.
        u = SI.rubi_sqrt(10^16 + 1) - 10^8

        @test SI.pos(u)
        @test !SI.neg(u)
        @test !SI.le(u, 0)
        @test SI.gt(u, 0)
        @test !SI.lt(u, 0)
        @test SI.ge(u, 0)

        # The mirrored case must come out negative.
        v = 10^8 - SI.rubi_sqrt(10^16 + 1)
        @test !SI.pos(v)
        @test SI.neg(v)
        @test SI.lt(v, 0)

        # An exact zero stays a zero rather than being pushed to either side.
        z = SI.rubi_sqrt(4) - 2
        @test !SI.pos(z)
        @test !SI.neg(z)
        @test SI.le(z, 0)
        @test SI.ge(z, 0)
    end

    @testset "a large rounding error does not decide the sign" begin
        # p^2 - 2q^2 == 1 (a Pell solution), so u == 1/(p + q*sqrt(2)) > 0,
        # about 1.7e-14. In floating point the two terms are about 3e13 and
        # cancel to -0.00390625: far above any absolute threshold, wrong sign.
        p = 30122754096401
        q = 21300003689580
        @test big(p)^2 - 2 * big(q)^2 == 1
        u = p - q * SI.rubi_sqrt(2)
        @test SI.constant_sign(u) == 1

        @test SI.pos(u)
        @test !SI.neg(u)
        @test SI.gt(u, 0)
        @test SI.ge(u, 0)
        @test !SI.lt(u, 0)
        @test !SI.le(u, 0)
        # The same cancellation inside a comparison of two large operands.
        @test SI.gt(p, q * SI.rubi_sqrt(2))
        @test SI.lt(q * SI.rubi_sqrt(2), p)

        @test SI.neg(-u)
        @test !SI.pos(-u)
    end

    @testset "a zero that does not simplify structurally is not negative" begin
        # sqrt(2)*sqrt(3) - sqrt(6) is exactly zero, but `eq` compares it
        # through `simplify`, which does not see that.
        z = SI.rubi_sqrt(2) * SI.rubi_sqrt(3) - SI.rubi_sqrt(6)
        @test SI.constant_sign(z) == 0
        @test SI.rounds_to_zero(z)
        @test !SI.pos(z)
        @test !SI.neg(z)
        @test SI.ge(z, 0)
        @test SI.le(z, 0)
        @test !SI.gt(z, 0)
        @test !SI.lt(z, 0)
    end

    @testset "many independent roots are not evaluated exactly" begin
        # The sum has degree 2^10. Computing it exactly takes longer than ten minutes.
        c = sum(SI.rubi_sqrt(p) for p in (2, 3, 5, 7, 11, 13, 17, 19, 23, 29))
        @test SI.algebraic_constant_value(c) === nothing
        @test SI.constant_sign(c) == 1
        @test SI.constant_sign(-c) == -1
        result = integrate(Num(c) / (x^2 + 1), x, RuleBasedMethod())
        @test !SI.contains_int(result)
        # The same roots in the opposite order: rounding must not invent a sign.
        roots = [SymbolicUtils.term(sqrt, p) for p in (2, 3, 5, 7, 11, 13, 17, 19, 23, 29)]
        z = SymbolicUtils.term(-, SymbolicUtils.term(+, roots...), SymbolicUtils.term(+, reverse(roots)...))
        @test SI.constant_sign(z) === nothing
        @test !SI.gt(z, 0)
        @test !SI.lt(z, 0)
        # Dependent roots stay exact however many terms there are.
        d = sum(SymbolicUtils.term(sqrt, 2 * n^2) for n in 1:10) - 55 * SI.rubi_sqrt(2)
        @test SI.constant_sign(d) == 0
    end

    @testset "large powers are not evaluated exactly" begin
        c = SymbolicUtils.term(^, 1 - SI.rubi_sqrt(2) / 1_000_000, 10_000)
        @test SI.algebraic_constant_value(c) === nothing
        @test SI.constant_sign(c) == 1
        @test SI.constant_sign(-c) == -1
        @test isequal(integrate(x * Num(c), x, RuleBasedMethod()), Num(c) * x^2 / 2)
    end

    @testset "a shared constant is evaluated once" begin
        # Without sharing, the walk visits 2^40 nodes.
        c = SymbolicUtils.term(sqrt, 2; type = Real)
        for _ in 1:40
            c = SymbolicUtils.term(/, SymbolicUtils.term(+, c, c; type = Real), 2; type = Real)
        end
        @test SI.constant_sign(c) == 1
        @test SI.constant_sign(c - SymbolicUtils.term(exp, 1)) == -1
        @test isequal(SI.fold_zero_constants(c + Symbolics.value(x)), c + Symbolics.value(x))
    end

    @testset "comparisons ignore the ambient BigFloat precision" begin
        # The difference is about -1.03e-38.
        c = SymbolicUtils.term(sqrt, 2) - big"1.41421356237309504880168872420969807858"
        @test SI.constant_sign(c) == -1
        setprecision(BigFloat, 8) do
            @test SI.constant_sign(c) == -1
            @test SI.gt(SymbolicUtils.term(exp, 1), 2.718281828)
        end
    end

    @testset "a coefficient that almost cancels selects the right logarithm" begin
        # `p - q * sqrt(2)` is about 1.7e-14, but `Float64` rounds it to -0.0039.
        p, q = 30122754096401, 21300003689580
        term(op, args...) = SymbolicUtils.term(op, args...; type = Real)
        a = term(+, term(-, p, term(*, q, term(sqrt, 2))))
        @test setprecision(() -> p - q * sqrt(big(2)) > 0, BigFloat, 256)
        @test SI.constant_sign(a) == 1
        @test !SI.negative_definite_quadratic(a, 0, -1)
        @test SI.negative_definite_quadratic(term(-, a), 0, -1)
        @test isequal(integrate(x / (Num(a) - x^2), x, RuleBasedMethod()), log(p - q * term(sqrt, 2) - x^2) / -2)
        # The same decision when a transcendental term rules out exact arithmetic.
        e = term(exp, 1)
        b = term(-, term(+, a, e), e)
        @test SI.algebraic_constant_value(b) === nothing
        @test SI.constant_sign(b) == 1
        @test !SI.negative_definite_quadratic(b, 0, -1)
        # Coefficients that are not finite real constants are never definite.
        @test !SI.negative_definite_quadratic(-1 + im, 0, -1)
        @test !SI.negative_definite_quadratic(-Inf, 0, -1)
        @test !SI.negative_definite_quadratic(-1, NaN, -1)
    end

    @testset "a rounded numerator does not select the real logarithm" begin
        # `log(-q)` has the exact slope only when the numerator is exactly proportional to `q'`.
        root = Num(SI.rubi_sqrt(2))
        for b in (Num(π), Num(π) + 1, root), rounded in (false, true)
            value = Symbolics.value(b)
            d = rounded ? Float64(SI.approximate_constant_value(value)) : b
            @test SI.derivative_mismatch(value, -1, Symbolics.value(d), -2) == rounded
            for (f, q) in (
                    ((d - 2x) / (x * (b - x) - 5), x * (b - x) - 5),
                    ((d - 2x) / (-5 + b * x - x^2), -5 + b * x - x^2),
                    ((2d * x - 4x^3) / (-5 + b * x^2 - x^4), -5 + b * x^2 - x^4),
                )
                @test SI.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
                result = integrate(f, x, RuleBasedMethod())
                # The rules do not solve the quartic with a radical coefficient.
                SI.contains_op(SI.∫, result) && isequal(b, root) && continue
                F = Symbolics.build_function(result, x; expression = Val(false), nanmath = true)
                @test !rounded || isnan(F(0.3)) || !SI.contains_op(log, result)
                @test rounded || isfinite(F(0.3))
            end
        end
        # Plain numbers keep the rounded comparison.
        @test !SI.derivative_mismatch(0.1, -1.5, 0.1, -3.0000000000000004)
    end

    @testset "a zero coefficient does not abort the integration" begin
        z = SymbolicUtils.term(sqrt, 2) * SymbolicUtils.term(sqrt, 3) - SymbolicUtils.term(sqrt, 6)
        @test !SI.pos(1 / z)
        @test !SI.neg(1 / z)
        @test !SI.pos(SymbolicUtils.term(exp, 1) / z)

        f = 1 / (1 + Num(z) * x^2)
        @test isequal(integrate(f, x), x)
        @test isequal(integrate(f, x, RuleBasedMethod()), x)
    end

    @testset "registered functions are not executed" begin
        a = Num(SymbolicUtils.term(counted_constant, 77; type = Real))
        COUNTED_CALLS[] = 0
        for f in (1 / (1 + a * x^2), x / (a + x^2), x / (a - x^2), x^3 / (a - x^4))
            integrate(f, x, RuleBasedMethod())
        end
        @test !SI.negative_definite_quadratic(Symbolics.value(a), 0, -1)
        @test COUNTED_CALLS[] == 0

        @test SI.neg(1 - SymbolicUtils.term(exp, 1))
        @test SI.gt(SymbolicUtils.term(exp, 1), 2)
        # An irrational coefficient, which Symbolics wraps in `identity`.
        @test SI.negative_definite_quadratic(-3, SymbolicUtils.term(identity, π; type = Real), -2)
        @test !SI.negative_definite_quadratic(-2, SymbolicUtils.term(identity, π; type = Real), -1)
    end

    @testset "exact operands of a comparison do not overflow" begin
        a = typemax(Int) + SymbolicUtils.term(sqrt, 2)
        @test SI.gt(a, -2)
        @test !SI.lt(a, -2)
        @test SI.lt(-2, a)

        b = SymbolicUtils.term(^, SymbolicUtils.term(sqrt, -2), 2)
        @test !SI.pos(b)
        @test SI.neg(b)
        @test SI.lt(b, 0)
    end

    @testset "the root of typemin is the principal one" begin
        for u in (typemin(Int), typemin(Int) // 3)
            for root in (SI.rubi_sqrt(u), SI.rt(u, 2))
                @test !has_inexact_number(root)
                @test imag(evaluate_constant(root)) > 0
                @test SI.algebraic_constant_value(root)^2 == SI.algebraic_constant_value(u)
            end
        end
    end

    @testset "a cubic denominator is integrated correctly" begin
        f = 1 / (x^3 - 1)
        result = integrate(f, x, RuleBasedMethod())
        @test !SI.contains_int(result)
        @test is_antiderivative(result, f, x)
    end

    @testset "ordinary constants keep their decisions" begin
        @test SI.pos(SI.rubi_sqrt(2))
        @test !SI.pos(-SI.rubi_sqrt(2))
        @test SI.gt(SI.rubi_sqrt(2), 1)
        @test SI.lt(SI.rubi_sqrt(2), 2)
        @test SI.pos(2)
        @test !SI.pos(-3 // 2)
        # A genuinely symbolic argument stays undecided, not "negative".
        @test SI.pos(x^2 + 1)
    end

    @testset "reload_rules keeps the replacements exact" begin
        # `load_rules` rewrites the replacement side as it fills the table;
        # `reload_rules` has to do the same, or reloading a shipped file during
        # rule development silently reintroduces floating point roots.
        # Reloading a file unchanged is idempotent, so this does not disturb the
        # rest of the suite.
        f = 1 / sqrt(2 + x^2)
        before = integrate(f, x, RuleBasedMethod())
        @test !SI.contains_int(before)
        @test is_antiderivative(before, f, x)
        @test !has_inexact_number(before)

        path = joinpath(
            dirname(dirname(pathof(SymbolicIntegration))),
            "src", "methods", "rule_based", "rules2",
            "1 Algebraic functions", "1.1 Binomial products", "1.1.2 Quadratic",
            "1.1.2.1 (a+b x^2)^p.jl",
        )
        @test isfile(path)
        SI.reload_rules(path; verbose = false)

        after = integrate(f, x, RuleBasedMethod())
        @test !has_inexact_number(after)
        @test isequal(after, before)
    end
end
