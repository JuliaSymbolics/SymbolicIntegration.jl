using Test
using SymbolicIntegration
using SymbolicIntegrationRischIntegrate
using SymbolicUtils
using Symbolics

# Numeric evaluation of a SymbolicUtils term by walking the term tree and
# calling each operation as the Julia function it is. This is independent
# of the integrator: antiderivatives are checked by finite differences
# against the integrand, never against expected output of the code under
# test.
function eval_term(t, vals::Dict)
    haskey(vals, t) && return vals[t]
    if SymbolicUtils.iscall(t)
        op = SymbolicUtils.operation(t)
        args = SymbolicUtils.arguments(t)
        return op((eval_term(arg, vals) for arg in args)...)
    end
    t isa Number && return t
    v = SymbolicUtils.unwrap_const(t)
    v isa Number && return v
    throw(ArgumentError("cannot evaluate leaf $(t)"))
end

function derivative_ok(F, f, x, pts, params = Dict(); h = 1.0e-6)
    Ft = SymbolicUtils.unwrap(F)
    ft = SymbolicUtils.unwrap(f)
    xt = SymbolicUtils.unwrap(x)
    return all(pts) do pt
        plus = merge(params, Dict(xt => pt + h))
        minus = merge(params, Dict(xt => pt - h))
        d = (eval_term(Ft, plus) - eval_term(Ft, minus)) / (2h)
        v = eval_term(ft, merge(params, Dict(xt => pt)))
        isapprox(real(d), real(v); rtol = 1.0e-4, atol = 1.0e-7)
    end
end

const Engine = SymbolicIntegrationRischIntegrate.RischIntegrate

@testset "SymbolicIntegrationRischIntegrate.jl" begin
    @variables x a b c
    params = Dict(
        SymbolicUtils.unwrap(a) => 2.0, SymbolicUtils.unwrap(b) => 3.0,
        SymbolicUtils.unwrap(c) => 4.0,
    )
    method = RischIntegrateMethod()

    @testset "method interface" begin
        @test method isa AbstractIntegrationMethod
        @test RischIntegrateMethod(catch_errors = false).catch_errors == false
        F = integrate(exp(x), x, method)
        @test F isa Symbolics.Num
        @test derivative_ok(F, exp(x), x, (0.3, 1.2))
    end

    @testset "SymbolicUtils terms pass through TermInterface" begin
        # Unwrapped SymbolicUtils terms are TermInterface terms, so the
        # vendored engine can consume them unchanged; a Symbolics.Num is
        # not a term (iscall is false), which is why the method unwraps.
        f = exp(x) / (exp(x) + 1)^2
        @test SymbolicUtils.iscall(SymbolicUtils.unwrap(f))
        direct = Engine.integrate(SymbolicUtils.unwrap(f), SymbolicUtils.unwrap(x))
        @test derivative_ok(direct, f, x, (0.3, 1.2))
        @test_throws Engine.RischNotImplemented Engine.integrate(f, x)
        @test derivative_ok(integrate(f, x, method), f, x, (0.3, 1.2))
    end

    @testset "unevaluated fallback" begin
        F = integrate(x^x, x, method)
        @test occursin("∫", string(F))
        @test_throws Exception integrate(x^x, x, RischIntegrateMethod(catch_errors = false))
        # The engine answers this one only as a callable
        # IntegralWithRootSums (a numeric ₂F₁ term), which has no
        # Symbolics.Num form yet: the method must say so via the
        # unevaluated integral instead of returning the foreign object.
        direct = Engine.integrate(
            SymbolicUtils.unwrap(1 / sqrt(x^3 + 1)), SymbolicUtils.unwrap(x)
        )
        @test direct isa Engine.IntegralWithRootSums
        @test occursin("∫", string(integrate(1 / sqrt(x^3 + 1), x, method)))
        @test_throws Engine.RischNotImplemented integrate(
            1 / sqrt(x^3 + 1), x, RischIntegrateMethod(catch_errors = false)
        )
    end

    # Each integrand below was checked in its own process on the base
    # commit of this change (one process each, because the existing
    # integrator stack-overflows on some of them): the default
    # (rule-based then Risch) `integrate(f, x)` returned an unevaluated
    # integral, a wrong answer, an answer that is not real-evaluable at
    # the sample points, threw, or did not finish within 240 s. The
    # RischIntegrateMethod result is accepted here only if its numerical
    # derivative matches the integrand.
    @testset "integrals the existing methods miss" begin
        cases = [
            (1 / (a^2 * sin(x)^2 + b^2 * cos(x)^2), (0.3, 1.2)),
            (atan(a + b * x), (0.3, 1.2)),
            (sqrt(a + b * x) * (1 + x), (0.3, 1.2)),
            (log(a + b * x) / (1 + x), (0.7, 1.9)),
            (x * (x^3 + 1)^(1 // 3), (0.3, 1.2)),
            (log(sin(x)), (0.7, 1.2)),
            (x / (exp(x) - 1), (0.7, 1.9)),
            (sinh(x) / x, (0.7, 1.9)),
            (cosh(x) / x, (0.7, 1.9)),
            (exp(x) * log(x), (0.7, 1.9)),
            (x * atan(x) / (1 + x^2), (0.3, 1.2)),
            (x^2 * cos(x), (0.3, 1.2)),
            (1 / (x^4 + 1), (0.3, 1.2)),
            (sqrt(x) / (x - 1), (1.7, 2.9)),
            (log(cos(x)), (0.3, 1.0)),
            (log(x)^2 / (1 + x), (0.7, 1.9)),
            (log(a + b * x) / (c + x), (0.7, 1.9)),
            (atan(x) / x, (0.3, 1.2)),
            (exp(-x) * log(x), (0.7, 1.9)),
            (cosh(a * x) / x, (0.7, 1.9)),
        ]
        for (f, pts) in cases
            F = integrate(f, x, method)
            @test !occursin("∫", string(F))
            @test derivative_ok(F, f, x, pts, params)
        end
    end
end
