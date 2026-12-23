using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils
using Nemo: Nemo, algebraic_closure

# A rational function whose partial fraction decomposition needs an algebraic
# extension must keep its coefficients exact: the roots of `x^2 - 2` belong in
# the antiderivative as `sqrt(2)`, not as `1.4142135623730951`.
# See https://github.com/JuliaSymbolics/SymbolicIntegration.jl/issues/135

"""
    contains_inexact_number(ex)

Return `true` if any numeric literal in `ex` is a floating point number.
"""
function contains_inexact_number(ex)
    v = Symbolics.value(ex)
    if v isa Number
        return real(v) isa AbstractFloat || imag(v) isa AbstractFloat
    end
    if SymbolicUtils.iscall(v)
        return any(contains_inexact_number, SymbolicUtils.arguments(v))
    end
    return false
end

"""
    evaluate_at(ex, x, x0)

Evaluate `ex` numerically with `x` set to `x0`.

`substitute` folds the constant subtrees, which also evaluates the real and
imaginary parts of exact algebraic roots in a Risch result; `fold` turns what
remains into a `Float64`.
"""
function evaluate_at(ex, x, x0)
    return fold(Symbolics.value(substitute(ex, Dict(x => x0); fold = Val(true))))
end

function fold(v)
    v = SymbolicUtils.unwrap_const(v)
    v isa Number && return float(v)
    SymbolicUtils.iscall(v) ||
        error("cannot evaluate $v numerically, it still contains a symbol")
    return SymbolicUtils.operation(v)(map(fold, SymbolicUtils.arguments(v))...)
end

@testset "[Risch] Exact algebraic coefficients" begin
    @variables x

    @testset "contains_inexact_number helper" begin
        @test contains_inexact_number(0.5 * x)
        @test contains_inexact_number(sqrt(2.0) + x)
        @test contains_inexact_number(atan(x / 1.7320508075688772))
        @test !contains_inexact_number((1 // 3) * x)
        @test !contains_inexact_number(Symbolics.term(sqrt, 3) * x + 1 // 6)
    end

    @testset "Antiderivatives stay exact" begin
        integrands = [
            1 / (x^2 + 2),
            1 / (x^3 - 1),
            1 / (x^4 + 1),
            1 / (x^2 - 2),
            1 / (x^2 - 3),
            1 / (x^3 + 1),
            1 / (x^4 - 2),
            x / (x^4 + 1),
        ]
        for f in integrands
            result = integrate(f, x, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(result)
            @test !contains_inexact_number(result)
        end
    end

    @testset "Exact radicals are recovered" begin
        # 1/(x^2 - 2) integrates to (log(x - sqrt(2)) - log(x + sqrt(2)))/(2*sqrt(2)),
        # so sqrt(2) must appear as an exact symbolic radical.
        result = integrate(1 / (x^2 - 2), x, RischMethod())
        @test occursin("sqrt(2)", string(result))

        # 1/(x^3 - 1) needs sqrt(3) for the atan part.
        result = integrate(1 / (x^3 - 1), x, RischMethod())
        @test occursin("sqrt(3)", string(result))
    end

    @testset "Antiderivatives remain correct" begin
        # Exactness must not come at the cost of a wrong result: differentiating
        # the antiderivative has to give the integrand back.
        #
        # `simplify` does not always cancel that residual to zero — for
        # `1/(x^2 - 2)` and `1/(x^2 - 3)` it stops at an uncancelled product of
        # conjugate factors — so correctness is checked by evaluating the
        # residual numerically at a few points. The simplified residual must
        # also contain no floating point number, which is what the
        # `SymbolicUtils ≥ 4.49` bound guarantees: a float there would mean the
        # exact radicals had leaked back into inexact ones.
        D = Differential(x)
        for f in [1 / (x^2 - 2), 1 / (x^3 - 1), 1 / (x^4 + 1), 1 / (x^2 - 3)]
            result = integrate(f, x, RischMethod())
            residual = Symbolics.expand_derivatives(D(result)) - f
            @test !contains_inexact_number(Symbolics.simplify(residual; expand = true))
            for x0 in [3 // 10, 17 // 10, 5, -12 // 5]
                @test isapprox(evaluate_at(residual, x, x0), 0; atol = 1.0e-10)
            end
        end
    end

    @testset "Generated functions keep the precision of their input" begin
        generated(ex) = Symbolics.build_function(ex, x; expression = Val(false))

        # `sqrt(1.5)` lies just inside the pole of 1/(2x^2 - 3).
        F = integrate(1 / (2x^2 - 3), x, RischMethod(catch_errors = false))
        point = sqrt(1.5)
        @test 2 * big(point)^2 < 3
        @test isfinite(generated(F)(point))
        @test isfinite(generated(Symbolics.derivative(F, x))(point))

        setprecision(BigFloat, 256) do
            F = integrate(1 / (x^2 + 2), x, RischMethod(catch_errors = false))
            point = big(1) / big(8)
            expected = atan(point / sqrt(big(2))) / sqrt(big(2))
            @test abs(generated(F)(point) - expected) <= 64 * eps(big(1.0))
        end
    end

    @testset "Both conjugates of a square root convert exactly" begin
        QQBar = algebraic_closure(Nemo.QQ)
        setprecision(BigFloat, 256) do
            for n in (2, 12, 6 // 49), sign in (1, -1)
                root = big(sign) * sqrt(big(n))
                q = QQBar(numerator(n)) / QQBar(denominator(n))
                value = Symbolics.build_function(
                    SymbolicIntegration.to_symb(sign * sqrt(q)), x; expression = Val(false)
                )(0)
                @test abs(value - root) <= 64 * eps(big(1.0))
                value = Symbolics.build_function(
                    SymbolicIntegration.to_symb(sign * sqrt(-q)), x; expression = Val(false)
                )(0)
                @test abs(value - root * im) <= 64 * eps(big(1.0))
            end
        end
    end
end
