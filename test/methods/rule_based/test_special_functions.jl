using Test
using SymbolicIntegration
using SpecialFunctions
using Symbolics
using SymbolicUtils

# TODO move these tests to rundifficulttests.jl together with all the other integrals
# putting all the integrals in a test files with the solutions

@testset "RuleBased special-function integrals" begin
    @variables x a
    method = RuleBasedMethod()

    @test isequal(
        integrate(x * SpecialFunctions.besselj(0, a * x), x, method),
        x * SpecialFunctions.besselj(1, a * x) / a,
    )
    @test isequal(
        integrate(x^2 * SpecialFunctions.besselj(1, a * x), x, method),
        x^2 * SpecialFunctions.besselj(2, a * x) / a,
    )
    @test isequal(
        integrate(x * SpecialFunctions.bessely(0, a * x), x, method),
        x * SpecialFunctions.bessely(1, a * x) / a,
    )
    @test isequal(
        integrate(x * SpecialFunctions.besseli(0, a * x), x, method),
        x * SpecialFunctions.besseli(1, a * x) / a,
    )
    @test isequal(
        integrate(x * SpecialFunctions.besselk(0, a * x), x, method),
        -x * SpecialFunctions.besselk(1, a * x) / a,
    )

    @test isequal(
        integrate(x^3 * SpecialFunctions.besselj(0, a * x), x, method),
        x^3 * SpecialFunctions.besselj(1, a * x) / a -
            2 * x^2 * SpecialFunctions.besselj(2, a * x) / a^2,
    )
    @test isequal(
        integrate((x + x^3) * SpecialFunctions.besselj(0, a * x), x, method),
        x * SpecialFunctions.besselj(1, a * x) / a +
            x^3 * SpecialFunctions.besselj(1, a * x) / a -
            2 * x^2 * SpecialFunctions.besselj(2, a * x) / a^2,
    )
    @test isequal(
        integrate(x * (1 + x^2) * SpecialFunctions.besselj(0, a * x), x, method),
        x * SpecialFunctions.besselj(1, a * x) / a +
            x^3 * SpecialFunctions.besselj(1, a * x) / a -
            2 * x^2 * SpecialFunctions.besselj(2, a * x) / a^2,
    )
    @test isequal(
        integrate((1 + x) * SpecialFunctions.airyai(x), x, method),
        SpecialFunctions.airyaiprime(x) +
            SymbolicIntegration.∫(SpecialFunctions.airyai(x), x),
    )
    @test isequal(
        integrate(x^3 * SpecialFunctions.besseli(0, a * x), x, method),
        x^3 * SpecialFunctions.besseli(1, a * x) / a -
            2 * x^2 * SpecialFunctions.besseli(2, a * x) / a^2,
    )
    @test isequal(
        integrate(x^3 * SpecialFunctions.besselk(0, a * x), x, method),
        -x^3 * SpecialFunctions.besselk(1, a * x) / a -
            2 * x^2 * SpecialFunctions.besselk(2, a * x) / a^2,
    )

    @test isequal(
        integrate(x * SpecialFunctions.hankelh1(0, a * x), x, method),
        x * SpecialFunctions.hankelh1(1, a * x) / a,
    )
    @test isequal(
        integrate(x^3 * SpecialFunctions.hankelh2(0, a * x), x, method),
        x^3 * SpecialFunctions.hankelh2(1, a * x) / a -
            2 * x^2 * SpecialFunctions.hankelh2(2, a * x) / a^2,
    )
    @test isequal(
        integrate(SpecialFunctions.airyaiprime(a * x), x, method),
        SpecialFunctions.airyai(a * x) / a,
    )
    @test isequal(
        integrate(SpecialFunctions.airybiprime(a * x), x, method),
        SpecialFunctions.airybi(a * x) / a,
    )
    @test isequal(
        integrate(x * SpecialFunctions.airyai(x), x, method),
        SpecialFunctions.airyaiprime(x),
    )
    @test isequal(
        integrate(x * SpecialFunctions.airybi(x), x, method),
        SpecialFunctions.airybiprime(x),
    )
    @test isequal(
        integrate(SpecialFunctions.erf(a * x), x, method),
        (exp(-(a^2) * (x^2)) / sqrt(π) + a * x * SpecialFunctions.erf(a * x)) / a,
    )
    @test isequal(
        integrate(SpecialFunctions.erfi(a * x), x, method),
        (a * x * SpecialFunctions.erfi(a * x) - exp((a^2) * (x^2)) / sqrt(π)) / a,
    )
    @test isequal(
        integrate(SpecialFunctions.expinti(a * x), x, method),
        (-exp(a * x) + a * x * SpecialFunctions.expinti(a * x)) / a,
    )
    @test isequal(
        integrate(SpecialFunctions.sinint(a * x), x, method),
        (cos(a * x) + a * x * SpecialFunctions.sinint(a * x)) / a,
    )
    @test isequal(
        integrate(SpecialFunctions.cosint(a * x), x, method),
        (-sin(a * x) + a * x * SpecialFunctions.cosint(a * x)) / a,
    )
end

@testset "Two-argument incomplete gamma (issue #82)" begin
    @testset "Symbolic construction and dispatch" begin
        SymbolicUtils.@syms y
        g = SymbolicUtils.gamma(y, y)
        @test g isa SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}
        @test SymbolicUtils.operation(g) === SpecialFunctions.gamma
        @test isequal(SymbolicUtils.arguments(g), [y, y])
        @test SymbolicUtils.symtype(g) === Number
        @test SymbolicUtils.shape(g) == SymbolicUtils.ShapeVecT()

        SymbolicUtils.@syms a_real::Real z_complex::Complex{Real}
        gc = SpecialFunctions.gamma(a_real, z_complex)
        @test gc isa SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}
        @test SymbolicUtils.symtype(gc) <: Complex

        SymbolicUtils.@syms yt vartype = TreeReal
        gt = SymbolicUtils.gamma(yt, yt)
        @test gt isa SymbolicUtils.BasicSymbolic{SymbolicUtils.TreeReal}
        @test SymbolicUtils.operation(gt) === SpecialFunctions.gamma
        @test SymbolicUtils.gamma(yt, 2) isa SymbolicUtils.BasicSymbolic{SymbolicUtils.TreeReal}
        @test SymbolicUtils.gamma(2, yt) isa SymbolicUtils.BasicSymbolic{SymbolicUtils.TreeReal}
        @test_throws ErrorException SymbolicUtils.gamma(yt, y)
        @test_throws ErrorException SymbolicUtils.gamma(y, yt)

        @variables a r n
        for expr in (
                SpecialFunctions.gamma(a, r),
                SpecialFunctions.gamma(2, r),
                SpecialFunctions.gamma(1 // 3, r),
                SpecialFunctions.gamma(2.5, r),
                SpecialFunctions.gamma(r, 2),
                SpecialFunctions.gamma(r, 1 + 2im),
                SpecialFunctions.gamma(a, im * r),
                SpecialFunctions.gamma(a, y),
                SpecialFunctions.gamma(y, r),
            )
            @test expr isa Num
        end
        @test_throws ErrorException SpecialFunctions.gamma(a, yt)
        @test_throws ErrorException SpecialFunctions.gamma(yt, r)

        g_ar = SpecialFunctions.gamma(a, r)
        @test isequal(Symbolics.substitute(g_ar, Dict(a => 2)), SpecialFunctions.gamma(2, r))
        sub_val = Symbolics.substitute(g_ar, Dict(a => 2, r => 1.5); fold = Val(true))
        @test isapprox(SymbolicUtils.unwrap_const(Symbolics.unwrap(sub_val)), SpecialFunctions.gamma(2, 1.5); rtol = 1.0e-12)

        SymbolicUtils.@syms s::String
        @test_throws ArgumentError SpecialFunctions.gamma(s, s)
        SymbolicUtils.@syms v[1:2]::Real
        @test_throws ArgumentError SpecialFunctions.gamma(v, v)

        # Single-argument gamma remains intact.
        @test SymbolicUtils.gamma(y) isa SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}
        @test SpecialFunctions.gamma(r) isa Num
    end

    @testset "Integration rules producing two-argument gamma" begin
        @variables r n
        h = 1.0e-6

        res = integrate(exp(-r^2 / 2) * r^n, r)
        @test res isa Num
        @test !SymbolicIntegration.contains_int(res)
        @test isequal(integrate(exp(-r^2 / 2) * r^n, r, RuleBasedMethod()), res)

        F = Symbolics.build_function(res, r, n; expression = Val(false))
        for rv in (0.5, 1.2, 2.5), nv in (-0.5, 0.0, 0.7, 2.0, 3.5)
            slope = (F(rv + h, nv) - F(rv - h, nv)) / (2h)
            @test isapprox(slope, exp(-rv^2 / 2) * rv^nv; rtol = 1.0e-5, atol = 1.0e-7)
        end

        res_cubic = integrate(exp(-r^3), r)
        @test res_cubic isa Num
        @test !SymbolicIntegration.contains_int(res_cubic)
        F_cubic = Symbolics.build_function(res_cubic, r; expression = Val(false))
        for rv in (0.4, 0.9, 1.4)
            slope = (F_cubic(rv + h) - F_cubic(rv - h)) / (2h)
            @test isapprox(slope, exp(-rv^3); rtol = 1.0e-5, atol = 1.0e-7)
        end

        res_pow_exp = integrate(r^n * exp(-r), r)
        @test res_pow_exp isa Num
        @test !SymbolicIntegration.contains_int(res_pow_exp)
        F_pow_exp = Symbolics.build_function(res_pow_exp, r, n; expression = Val(false))
        for rv in (0.5, 1.5, 2.5), nv in (0.3, 1.5, 2.7)
            slope = (F_pow_exp(rv + h, nv) - F_pow_exp(rv - h, nv)) / (2h)
            @test isapprox(slope, rv^nv * exp(-rv); rtol = 1.0e-5, atol = 1.0e-7)
        end
    end
end
