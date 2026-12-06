using Test
using PolyLog
using SymbolicIntegration
using SymbolicUtils
using Symbolics

function any_call(pred, expr)
    u = Symbolics.unwrap(expr)
    SymbolicUtils.iscall(u) || return false
    pred(SymbolicUtils.operation(u)) && return true
    return any(arg -> any_call(pred, arg), SymbolicUtils.arguments(u))
end

has_differential(expr) = any_call(op -> op isa Differential, expr)
has_reli(expr) = any_call(op -> op === PolyLog.reli, expr)

@testset "PolyLog.reli symbolic derivatives" begin
    @variables x a k
    method = RuleBasedMethod()

    @testset "Issue #257 reproducer" begin
        integrand = x * exp(x) / (exp(x) - 1)
        F = integrate(integrand, x, method)
        D = Symbolics.derivative(F, x)
        @test has_reli(F)
        @test !has_differential(D)
        @test isequal(
            Symbolics.expand_derivatives(Differential(x)(F); throw_no_derivative = true),
            D,
        )
        dF = Symbolics.build_function(D, x; expression = Val(false))
        for t in (-1.5, -0.7, 0.7, 1.5)
            @test dF(t) ≈ t / (-expm1(-t)) rtol = 1.0e-12
        end
    end

    @testset "RuleBased integrals containing PolyLog.reli" begin
        cases = (
            (log(x) / (1 + x), t -> log(t) / (1 + t), (0.3, 0.7, 2.5)),
            (x / (exp(x) - 1), t -> t / expm1(t), (-0.6, 0.7)),
            (atanh(x) / x, t -> atanh(t) / t, (-0.5, 0.5)),
        )
        for (integrand, reference, points) in cases
            F = integrate(integrand, x, method)
            D = Symbolics.derivative(F, x)
            @test has_reli(F)
            @test !has_differential(D)
            @test isequal(
                Symbolics.expand_derivatives(Differential(x)(F); throw_no_derivative = true),
                D,
            )
            dF = Symbolics.build_function(D, x; expression = Val(false))
            for t in points
                @test dF(t) ≈ reference(t) rtol = 1.0e-12
            end
        end
    end

    @testset "Direct PolyLog.reli differentiation" begin
        h = 1.0e-6
        for n in (-1, 0, 1, 2, 3, 4)
            D = Symbolics.derivative(PolyLog.reli(n, x), x)
            @test isequal(D, PolyLog.reli(n - 1, x) / x)
            dF = Symbolics.build_function(D, x; expression = Val(false))
            for t in (-1.5, -0.4, 0.4, 1.7)
                fd = (PolyLog.reli(n, t + h) - PolyLog.reli(n, t - h)) / (2h)
                @test dF(t) ≈ fd rtol = 1.0e-6 atol = 1.0e-7
            end
        end

        D_chain = Symbolics.derivative(PolyLog.reli(3, 2x + 1), x)
        @test isequal(D_chain, 2 * PolyLog.reli(2, 2x + 1) / (2x + 1))
        dF_chain = Symbolics.build_function(D_chain, x; expression = Val(false))
        for t in (-0.2, 0.3)
            fd = (PolyLog.reli(3, 2 * (t + h) + 1) - PolyLog.reli(3, 2 * (t - h) + 1)) / (2h)
            @test dF_chain(t) ≈ fd rtol = 1.0e-6
        end

        D2 = Symbolics.derivative(Symbolics.derivative(PolyLog.reli(3, x), x), x)
        @test !has_differential(D2)
        d2F = Symbolics.build_function(D2, x; expression = Val(false))
        h2 = 1.0e-4
        for t in (0.4, 1.7)
            fd2 = (PolyLog.reli(3, t + h2) - 2 * PolyLog.reli(3, t) + PolyLog.reli(3, t - h2)) / h2^2
            @test d2F(t) ≈ fd2 rtol = 1.0e-5
        end

        D_sym = Symbolics.derivative(PolyLog.reli(k, x), x)
        @test isequal(D_sym, PolyLog.reli(k - 1, x) / x)
        dF_sym = Symbolics.build_function(D_sym, k, x; expression = Val(false))
        for (n, t) in ((3, 0.4), (2, 1.7))
            @test dF_sym(n, t) ≈ PolyLog.reli(n - 1, t) / t rtol = 1.0e-12
        end

        @test isequal(Symbolics.derivative(PolyLog.reli(2, a), x), 0)

        D_order = Symbolics.derivative(PolyLog.reli(x, a), x)
        @test has_differential(D_order)
        @test_throws Symbolics.DerivativeNotDefinedError Symbolics.expand_derivatives(
            Differential(x)(PolyLog.reli(x, a)); throw_no_derivative = true
        )
    end
end
