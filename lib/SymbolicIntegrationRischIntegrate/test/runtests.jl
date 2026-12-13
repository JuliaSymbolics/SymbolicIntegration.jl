using Test
import SpecialFunctions
using SymbolicIntegration
using SymbolicUtils
using Symbolics
using SymbolicIntegrationRischIntegrate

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
        isapprox(d, v; rtol = 1.0e-4, atol = 1.0e-7)
    end
end

const Engine = SymbolicIntegrationRischIntegrate.RischIntegrate

module RegisteredFunctions
    using Symbolics

    sin(x) = 2x
    @register_symbolic sin(x)

    erfc(x) = 2x
    @register_symbolic erfc(x)

    complex_slope(x) = x + im * x
    @register_symbolic complex_slope(x)
end

module CoexistenceProbe
    using Symbolics
    using SymbolicIntegration, SymbolicIntegrationRischIntegrate

    const parent_method = RischIntegrateMethod
    const vendored_method = VendoredRischIntegrateMethod

    function run(x)
        return integrate(exp(x), x, VendoredRischIntegrateMethod())
    end
end

@testset "SymbolicIntegrationRischIntegrate.jl" begin
    @variables x a b c
    params = Dict(
        SymbolicUtils.unwrap(a) => 2.0, SymbolicUtils.unwrap(b) => 3.0,
        SymbolicUtils.unwrap(c) => 4.0,
    )
    method = VendoredRischIntegrateMethod()

    @testset "method interface" begin
        @test method isa AbstractIntegrationMethod
        @test VendoredRischIntegrateMethod(catch_errors = false).catch_errors == false
        @test CoexistenceProbe.parent_method === SymbolicIntegration.RischIntegrateMethod
        @test CoexistenceProbe.vendored_method === SymbolicIntegrationRischIntegrate.VendoredRischIntegrateMethod
        F_probe = CoexistenceProbe.run(x)
        @test F_probe isa Symbolics.Num
        @test derivative_ok(F_probe, exp(x), x, (0.3, 1.2))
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

    @testset "Registered operation identity" begin
        f = RegisteredFunctions.sin(x)
        @test isequal(integrate(f, x, method), unevaluated_integral(f, x))
        @test derivative_ok(integrate(Base.sin(x), x, method), Base.sin(x), x, (0.3, 1.2))
    end

    @testset "Full complex derivative" begin
        @test !derivative_ok(RegisteredFunctions.complex_slope(x), Num(1), x, (0.3, 1.2))
    end

    @testset "Complementary error function" begin
        @testset "erfc($u)" for u in (x, 2x + 1)
            f = SpecialFunctions.erfc(u)
            F = integrate(f, x, method)
            @test F isa Symbolics.Num
            for pt in (-0.4, 0.5)
                vals = Dict(x => pt)
                @test begin
                    v = Symbolics.value(Symbolics.substitute(F, vals; fold = Val(true)))
                    v isa Real && isfinite(v)
                end
                @test begin
                    dF = expand_derivatives(Differential(x)(F))
                    slope = Symbolics.value(Symbolics.substitute(dF, vals; fold = Val(true)))
                    arg = Symbolics.value(Symbolics.substitute(u, vals; fold = Val(true)))
                    slope ≈ SpecialFunctions.erfc(arg)
                end
            end
        end
        f = RegisteredFunctions.erfc(x)
        @test isequal(integrate(f, x, method), unevaluated_integral(f, x))
    end

    @testset "unevaluated fallback" begin
        f = x^x
        F = integrate(f, x, method)
        @test F isa Symbolics.Num
        @test unevaluated_integral(f, x) isa Symbolics.Num
        @test isequal(F, unevaluated_integral(f, x))
        @test_throws Engine.NotElementary integrate(f, x, VendoredRischIntegrateMethod(catch_errors = false))
        @test isequal(integrate(f, x, method; timeout = 0), F)
        @test_throws Engine.TimedOut integrate(f, x, VendoredRischIntegrateMethod(catch_errors = false); timeout = 0)
        @test isequal(
            collect(SymbolicUtils.arguments(SymbolicUtils.unwrap(F))),
            SymbolicUtils.unwrap.([f, x])
        )
        # The engine answers this one only as a callable
        # IntegralWithRootSums (a numeric ₂F₁ term), which has no
        # Symbolics.Num form yet: the method must say so via the
        # unevaluated integral instead of returning the foreign object.
        direct = Engine.integrate(
            SymbolicUtils.unwrap(1 / sqrt(x^3 + 1)), SymbolicUtils.unwrap(x)
        )
        @test direct isa Engine.IntegralWithRootSums
        f = 1 / sqrt(x^3 + 1)
        @test isequal(integrate(f, x, method), unevaluated_integral(f, x))
        @test_throws Engine.RischNotImplemented integrate(
            1 / sqrt(x^3 + 1), x, VendoredRischIntegrateMethod(catch_errors = false)
        )
    end

    @testset "Exponential dilogarithm" begin
        u = 2x + 1
        for f in (x / (exp(x) - 1), 3u / (exp(u) - 1))
            F = integrate(f, x, method)
            @test F isa Symbolics.Num
            for pt in (-0.6, -1.5, 0.7, 1.9)
                v = eval_term(SymbolicUtils.unwrap(F), Dict(SymbolicUtils.unwrap(x) => pt))
                @test isreal(v) && isfinite(v)
                @test derivative_ok(F, f, x, (pt,))
            end
            for pt in (complex(-0.6, 0.0), complex(-0.6, -0.0), 0.5 + 4im, 0.5 - 4im)
                @test derivative_ok(F, f, x, (pt,))
            end
        end
        F = SymbolicUtils.unwrap(integrate(10^18 * x / (exp(x) - 1), x, method))
        xt = SymbolicUtils.unwrap(x)
        h = 1.0e-4
        for pt in (40.0, 40.0 + 0.5im)
            d = (eval_term(F, Dict(xt => pt + h)) - eval_term(F, Dict(xt => pt - h))) / (2h)
            @test d ≈ 10^18 * pt / expm1(pt) rtol = 1.0e-6
        end
        @test Engine.exp_ratio_primitive(20.0f0) ≈ Engine.exp_ratio_primitive(20.0) rtol = 1.0e-6
    end

    @testset "result representation contract" begin
        strict = VendoredRischIntegrateMethod(catch_errors = false)
        for (f, pts) in (
                (log(x) / (1 + x^2), (0.7, 1.3)),
                (atan(x) / x, (0.3, 1.2)),
                (x / (5 + 4cos(x)), (0.3, 1.2)),
                (exp(x) / (1 + cos(x)), (0.3, 1.2)),
            )
            F = integrate(f, x, method)
            @test F isa Symbolics.Num
            @test !occursin("∫", string(F))
            @test derivative_ok(F, f, x, pts)
            @test integrate(F, x, method; timeout = 0) isa Symbolics.Num
        end

        build_expr = (op, args...) -> Expr(:call, nameof(op), args...)
        F_expr = integrate(x, x, method; build = build_expr)
        @test F_expr isa Symbolics.Num
        @test isequal(F_expr, unevaluated_integral(x, x))
        @test_throws ArgumentError integrate(x, x, strict; build = build_expr)
        @test_throws "result of type Expr" integrate(x, x, strict; build = build_expr)

        for m in (method, strict)
            F_zero = integrate(Num(0), x, m; lift = n -> complex(n, 0))
            @test F_zero isa Symbolics.Num
            @test isequal(F_zero, Num(0))
        end
        F_cplx = integrate(Num(0), x, method; lift = n -> complex(n, 1))
        @test F_cplx isa Symbolics.Num
        @test isequal(F_cplx, unevaluated_integral(Num(0), x))
        @test_throws ArgumentError integrate(Num(0), x, strict; lift = n -> complex(n, 1))
    end

    # Each integrand below was checked in its own process on the base
    # commit of this change (one process each, because the existing
    # integrator stack-overflows on some of them): the default
    # (rule-based then Risch) `integrate(f, x)` returned an unevaluated
    # integral, a wrong answer, an answer that is not real-evaluable at
    # the sample points, threw, or did not finish within 240 s. The
    # VendoredRischIntegrateMethod result is accepted here only if its
    # numerical derivative matches the integrand.
    @testset "integrals the existing methods miss" begin
        cases = [
            (1 / (a^2 * sin(x)^2 + b^2 * cos(x)^2), (0.3, 1.2)),
            (atan(a + b * x), (0.3, 1.2)),
            (sqrt(a + b * x) * (1 + x), (0.3, 1.2)),
            (log(a + b * x) / (1 + x), (0.7, 1.9)),
            (x * (x^3 + 1)^(1 // 3), (0.3, 1.2)),
            (log(sin(x)), (0.7, 1.2)),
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
            @test F isa Symbolics.Num
            @test !occursin("∫", string(F))
            @test derivative_ok(F, f, x, pts, params)
        end
    end
end
