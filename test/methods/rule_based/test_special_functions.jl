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

struct ExternalOrder <: Real
    value::Int
end
SpecialFunctions.gamma(a::ExternalOrder, z::Number) = SpecialFunctions.gamma(a.value, z)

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

        @test isapprox(SpecialFunctions.gamma(2, 1.5), (1 + 1.5) * exp(-1.5); rtol = 1.0e-12)
        @test isapprox(SpecialFunctions.gamma(2.5, 1.5), SpecialFunctions.gamma(2.5, 1.5); rtol = 1.0e-12)
        @test isapprox(
            SpecialFunctions.gamma(0.5 + 0.2im, 1.5),
            0.14541026287327138 + 0.02349306741015514im;
            rtol = 1.0e-12,
        )
        @test isapprox(
            SpecialFunctions.gamma(1.5, 0.5 + 0.2im),
            0.7098703606668635 - 0.08688080878985427im;
            rtol = 1.0e-12,
        )

        @variables a r n
        for expr in (
                SpecialFunctions.gamma(a, r),
                SpecialFunctions.gamma(2, r),
                SpecialFunctions.gamma(1 // 3, r),
                SpecialFunctions.gamma(2.5, r),
                SpecialFunctions.gamma(r, 2),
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

    @testset "Second-argument derivative" begin
        @variables a x

        for av in (2, 2.5)
            d = Symbolics.derivative(SpecialFunctions.gamma(av, x), x)
            df = Symbolics.build_function(d, x; expression = Val(false))
            for xv in (1.5, 2.2)
                @test isapprox(df(xv), -(xv^(av - 1)) * exp(-xv); rtol = 1.0e-12)
            end
        end

        da = Symbolics.derivative(SpecialFunctions.gamma(a, x), x)
        dfa = Symbolics.build_function(da, a, x; expression = Val(false))
        for (av, xv) in ((2, 1.5), (2.5, 1.5), (3.0, 2.2))
            @test isapprox(dfa(av, xv), -(xv^(av - 1)) * exp(-xv); rtol = 1.0e-12)
        end

        g_raw = SymbolicIntegration.wrap_scalar_result(
            SpecialFunctions.gamma(2, Symbolics.unwrap(x))
        )
        d_raw = Symbolics.derivative(g_raw, x)
        df_raw = Symbolics.build_function(d_raw, x; expression = Val(false))
        for xv in (1.5, 2.2)
            @test isapprox(df_raw(xv), -xv * exp(-xv); rtol = 1.0e-12)
        end

        g_raw_a = SymbolicIntegration.wrap_scalar_result(
            SpecialFunctions.gamma(Symbolics.unwrap(a), Symbolics.unwrap(x))
        )
        d_raw_a = Symbolics.derivative(g_raw_a, x)
        df_raw_a = Symbolics.build_function(d_raw_a, a, x; expression = Val(false))
        for (av, xv) in ((2, 1.5), (2.5, 1.5), (3.0, 2.2))
            @test isapprox(df_raw_a(av, xv), -(xv^(av - 1)) * exp(-xv); rtol = 1.0e-12)
        end
    end

    @testset "Complex-valued symbolic gamma" begin
        @variables a r
        SymbolicUtils.@syms z_complex::Complex{Real}

        g_c1 = SpecialFunctions.gamma(0.5 + 0.2im, Num(1.5))
        @test g_c1 isa Complex{Num}
        ref1 = SpecialFunctions.gamma(0.5 + 0.2im, 1.5)
        @test isapprox(Symbolics.build_function(real(g_c1); expression = Val(false))(), real(ref1); rtol = 1.0e-12)
        @test isapprox(Symbolics.build_function(imag(g_c1); expression = Val(false))(), imag(ref1); rtol = 1.0e-12)

        g_c2 = SpecialFunctions.gamma(Num(1.5), 0.5 + 0.2im)
        @test g_c2 isa Complex{Num}
        ref2 = SpecialFunctions.gamma(1.5, 0.5 + 0.2im)
        @test isapprox(Symbolics.build_function(real(g_c2); expression = Val(false))(), real(ref2); rtol = 1.0e-12)
        @test isapprox(Symbolics.build_function(imag(g_c2); expression = Val(false))(), imag(ref2); rtol = 1.0e-12)

        g_c3 = SpecialFunctions.gamma(r, 1 + 2im)
        @test g_c3 isa Complex{Num}
        ref3 = SpecialFunctions.gamma(1.5, 1 + 2im)
        @test isapprox(Symbolics.build_function(real(g_c3), r; expression = Val(false))(1.5), real(ref3); rtol = 1.0e-12)
        @test isapprox(Symbolics.build_function(imag(g_c3), r; expression = Val(false))(1.5), imag(ref3); rtol = 1.0e-12)

        g_c4 = SpecialFunctions.gamma(1 + 2im, r)
        @test g_c4 isa Complex{Num}
        ref4 = SpecialFunctions.gamma(1 + 2im, 1.5)
        @test isapprox(Symbolics.build_function(real(g_c4), r; expression = Val(false))(1.5), real(ref4); rtol = 1.0e-12)
        @test isapprox(Symbolics.build_function(imag(g_c4), r; expression = Val(false))(1.5), imag(ref4); rtol = 1.0e-12)

        g_c5 = SpecialFunctions.gamma(a, im * r)
        @test g_c5 isa Complex{Num}
        ref5 = SpecialFunctions.gamma(2.0, 1.5im)
        @test isapprox(Symbolics.build_function(real(g_c5), a, r; expression = Val(false))(2.0, 1.5), real(ref5); rtol = 1.0e-12)
        @test isapprox(Symbolics.build_function(imag(g_c5), a, r; expression = Val(false))(2.0, 1.5), imag(ref5); rtol = 1.0e-12)

        g_c6 = SpecialFunctions.gamma(im * a, r)
        @test g_c6 isa Complex{Num}
        ref6 = SpecialFunctions.gamma(2.0im, 1.5)
        @test isapprox(Symbolics.build_function(real(g_c6), a, r; expression = Val(false))(2.0, 1.5), real(ref6); rtol = 1.0e-12)
        @test isapprox(Symbolics.build_function(imag(g_c6), a, r; expression = Val(false))(2.0, 1.5), imag(ref6); rtol = 1.0e-12)

        @test SpecialFunctions.gamma(a, z_complex) isa Complex{Num}
        @test SpecialFunctions.gamma(z_complex, a) isa Complex{Num}
    end

    @testset "Downstream Real order dispatch" begin
        @variables x
        @test isapprox(SpecialFunctions.gamma(ExternalOrder(2), 1.5), (1 + 1.5) * exp(-1.5); rtol = 1.0e-12)

        g_ext = SpecialFunctions.gamma(ExternalOrder(2), x)
        @test g_ext isa Num
        f_ext = Symbolics.build_function(g_ext, x; expression = Val(false))
        @test isapprox(f_ext(1.5), (1 + 1.5) * exp(-1.5); rtol = 1.0e-12)

        gamma_ambs = filter(
            pair -> any(m -> m.name === :gamma, pair),
            Test.detect_ambiguities(SpecialFunctions, @__MODULE__),
        )
        @test isempty(gamma_ambs)
    end

    @testset "Integration rules producing two-argument gamma" begin
        @variables r n
        h = 1.0e-6

        old_use_gamma = SymbolicIntegration.USE_GAMMA
        res_214 = try
            SymbolicIntegration.USE_GAMMA = true
            integrate(r^2 * exp(-r), r, RuleBasedMethod())
        finally
            SymbolicIntegration.USE_GAMMA = old_use_gamma
        end
        @test res_214 isa Num
        @test !SymbolicIntegration.contains_int(res_214)
        F_214 = Symbolics.build_function(res_214, r; expression = Val(false))
        dF_214 = Symbolics.build_function(Symbolics.derivative(res_214, r), r; expression = Val(false))
        for rv in (0.5, 1.2, 2.5)
            slope = (F_214(rv + h) - F_214(rv - h)) / (2h)
            expected = rv^2 * exp(-rv)
            @test isapprox(slope, expected; rtol = 1.0e-5, atol = 1.0e-7)
            @test isapprox(dF_214(rv), expected; rtol = 1.0e-12)
        end

        res = integrate(exp(-r^2 / 2) * r^n, r)
        @test res isa Num
        @test !SymbolicIntegration.contains_int(res)
        @test isequal(integrate(exp(-r^2 / 2) * r^n, r, RuleBasedMethod()), res)

        F = Symbolics.build_function(res, r, n; expression = Val(false))
        dF = Symbolics.build_function(Symbolics.derivative(res, r), r, n; expression = Val(false))
        for rv in (0.5, 1.2, 2.5), nv in (-0.5, 0.0, 0.7, 2.0, 3.5)
            slope = (F(rv + h, nv) - F(rv - h, nv)) / (2h)
            expected = exp(-rv^2 / 2) * rv^nv
            @test isapprox(slope, expected; rtol = 1.0e-5, atol = 1.0e-7)
            @test isapprox(dF(rv, nv), expected; rtol = 1.0e-12)
        end

        res_cubic = integrate(exp(-r^3), r)
        @test res_cubic isa Num
        @test !SymbolicIntegration.contains_int(res_cubic)
        F_cubic = Symbolics.build_function(res_cubic, r; expression = Val(false))
        dF_cubic = Symbolics.build_function(Symbolics.derivative(res_cubic, r), r; expression = Val(false))
        for rv in (0.4, 0.9, 1.4)
            slope = (F_cubic(rv + h) - F_cubic(rv - h)) / (2h)
            expected = exp(-rv^3)
            @test isapprox(slope, expected; rtol = 1.0e-5, atol = 1.0e-7)
            @test isapprox(dF_cubic(rv), expected; rtol = 1.0e-12)
        end

        res_pow_exp = integrate(r^n * exp(-r), r)
        @test res_pow_exp isa Num
        @test !SymbolicIntegration.contains_int(res_pow_exp)
        F_pow_exp = Symbolics.build_function(res_pow_exp, r, n; expression = Val(false))
        dF_pow_exp = Symbolics.build_function(Symbolics.derivative(res_pow_exp, r), r, n; expression = Val(false))
        for rv in (0.5, 1.5, 2.5), nv in (0.3, 1.5, 2.7)
            slope = (F_pow_exp(rv + h, nv) - F_pow_exp(rv - h, nv)) / (2h)
            expected = rv^nv * exp(-rv)
            @test isapprox(slope, expected; rtol = 1.0e-5, atol = 1.0e-7)
            @test isapprox(dF_pow_exp(rv, nv), expected; rtol = 1.0e-12)
        end
    end
end

@testset "Real confluent hypergeometric primitive for rule 2_3_15 (issue #347)" begin
    @variables x n
    h = 1.0e-6

    F = integrate(exp(-x^3), x, RuleBasedMethod())
    @test F isa Num
    @test !SymbolicIntegration.contains_int(F)
    f = Symbolics.build_function(F, x; expression = Val(false), nanmath = false)
    df = Symbolics.build_function(Symbolics.derivative(F, x), x; expression = Val(false), nanmath = false)

    vals = map(f, [-1.0, 0.0, 1.0])
    @test all(v -> v isa Real && isfinite(v), vals)
    @test iszero(vals[2])

    # Positive-side agreement with the upper incomplete gamma primitive up to its constant.
    gamma_shift = SpecialFunctions.gamma(1 / 3) / 3
    for xv in (0.4, 0.9, 1.0, 1.4)
        expected_shifted = gamma_shift - SpecialFunctions.gamma(1 / 3, xv^3) / 3
        @test isapprox(f(xv), expected_shifted; rtol = 1.0e-12)
    end
    @test isapprox(
        f(1.0) - f(0.4),
        (SpecialFunctions.gamma(1 / 3, 0.4^3) - SpecialFunctions.gamma(1 / 3, 1.0^3)) / 3;
        rtol = 1.0e-12,
    )

    for xv in (-1.4, -1.0, -0.9, -0.4, 0.0, 0.4, 0.9, 1.0, 1.4)
        val = f(xv)
        @test val isa Real && isfinite(val)
        expected = exp(-xv^3)
        slope = (f(xv + h) - f(xv - h)) / (2h)
        @test isapprox(slope, expected; rtol = 1.0e-5, atol = 1.0e-7)
        @test isapprox(df(xv), expected; rtol = 1.0e-12)
    end

    for xv in (-1.0, 0.0, 1.0)
        sub_val = SymbolicUtils.unwrap_const(
            Symbolics.unwrap(Symbolics.substitute(F, Dict(x => xv); fold = Val(true)))
        )
        @test sub_val isa Real && isfinite(sub_val)
        @test isapprox(sub_val, f(xv); rtol = 1.0e-12)
    end

    # Other positive-integer exponents and bases matched by rule 2_3_15 stay real across zero.
    cases = (
        (exp(x^3), xv -> exp(xv^3), (-1.0, 0.0, 1.0)),
        (exp(-2 * x^3), xv -> exp(-2 * xv^3), (-1.0, 0.0, 1.0)),
        (exp(-(1 + 2 * x)^3), xv -> exp(-(1 + 2 * xv)^3), (-1.0, -0.5, 0.0, 0.5)),
        (2^(-x^3), xv -> 2.0^(-xv^3), (-1.0, 0.0, 1.0)),
        (exp(-x^4), xv -> exp(-xv^4), (-1.0, 0.0, 1.0)),
        (exp(-x^5), xv -> exp(-xv^5), (-1.0, 0.0, 1.0)),
    )
    for (expr, ref, pts) in cases
        res = integrate(expr, x, RuleBasedMethod())
        @test res isa Num
        @test !SymbolicIntegration.contains_int(res)
        g = Symbolics.build_function(res, x; expression = Val(false), nanmath = false)
        dg = Symbolics.build_function(Symbolics.derivative(res, x), x; expression = Val(false), nanmath = false)
        for xv in pts
            @test isfinite(g(xv))
            expected = ref(xv)
            slope = (g(xv + h) - g(xv - h)) / (2h)
            @test isapprox(slope, expected; rtol = 1.0e-5, atol = 1.0e-7)
            # Product-rule differentiation of u * _₁F₁(1/n, 1+1/n, z) cancels O(|z|^(-1/n)) terms
            # when z = -8 (e.g. exp(-(1+2x)^3) at x = 0.5), giving ~1e-15 Float64 rounding error.
            @test isapprox(dg(xv), expected; rtol = 1.0e-12, atol = 1.0e-14)
        end
    end
    # Confirm the cancellation at x = 0.5 for exp(-(1+2x)^3) is purely Float64 rounding.
    res_affine = integrate(exp(-(1 + 2 * x)^3), x, RuleBasedMethod())
    dg_affine = Symbolics.build_function(
        Symbolics.derivative(res_affine, x), x; expression = Val(false), nanmath = false
    )
    setprecision(256) do
        @test isapprox(dg_affine(BigFloat(0.5)), exp(BigFloat(-8)); rtol = BigFloat(1.0e-70))
    end

    # Symbolic exponents continue to use the gamma branch of rule 2_3_15.
    res_sym = integrate(exp(-x^n), x, RuleBasedMethod())
    @test res_sym isa Num
    @test !SymbolicIntegration.contains_int(res_sym)
    f_sym = Symbolics.build_function(res_sym, x, n; expression = Val(false), nanmath = false)
    df_sym = Symbolics.build_function(Symbolics.derivative(res_sym, x), x, n; expression = Val(false), nanmath = false)
    for (xv, nv) in ((0.7, 3.0), (1.2, 3.5))
        @test isapprox(df_sym(xv, nv), exp(-xv^nv); rtol = 1.0e-12)
        slope = (f_sym(xv + h, nv) - f_sym(xv - h, nv)) / (2h)
        @test isapprox(slope, exp(-xv^nv); rtol = 1.0e-5, atol = 1.0e-7)
    end
end
