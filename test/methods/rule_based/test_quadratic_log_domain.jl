using Test
using SymbolicIntegration
using Symbolics
using ForwardDiff
using SymbolicUtils: @syms

@testset "Quadratic logarithm domain" begin
    @variables x a
    for (q, points) in (
            (1 + x + x^2, (-2.0, 2.0)),
            (-1 - x - x^2, (-2.0, 2.0)),
            (-1 - x^2, (-2.0, 2.0)),
            (x^2 - 1, (-2.0, 2.0)),
        )
        integrand = Symbolics.expand_derivatives(Differential(x)(q)) / q
        result = integrate(integrand, x, RuleBasedMethod())
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        f = Symbolics.build_function(result, x; expression = Val(false))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        expected = Symbolics.build_function(integrand, x; expression = Val(false))
        for point in points
            @test isfinite(f(point))
            @test df(point) ≈ expected(point)
        end
    end
    q = a + x + x^2
    result = integrate((1 + 2x) / q, x, RuleBasedMethod())
    @test isequal(simplify(result - log(q)), 0)
    for method in (RuleBasedMethod(), nothing)
        integrand = 1 / (x^4 + 1)
        result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        f = Symbolics.build_function(result, x; expression = Val(false))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        for point in (-5.0, -1.0, 0.0, 1.0, 5.0)
            @test isfinite(f(point))
            @test df(point) ≈ 1 / (point^4 + 1)
        end
    end
end

@testset "Irrational quadratic logarithm evaluation" begin
    @variables x
    @testset "Repeated differentiation" begin
        q = -3 + π * x - 2x^2
        F = integrate((π - 4x) / q, x, RuleBasedMethod())
        D = Differential(x)
        dF = Symbolics.expand_derivatives(D(F))
        ddF = Symbolics.expand_derivatives(D(dF))
        dddF = Symbolics.expand_derivatives(D(ddF))
        ddf = Symbolics.build_function(ddF, x; expression = Val(false))
        dddf = Symbolics.build_function(dddF, x; expression = Val(false))
        for point in (0.5, -1.0)
            Q = -3 + π * point - 2point^2
            slope = (π - 4point) / Q
            @test ddf(point) ≈ -4 / Q - slope^2
            @test dddf(point) ≈ 12 * slope / Q + 2slope^3
        end
    end
    @testset "Mixed precision" begin
        setprecision(BigFloat, 256) do
            for (a, point, T) in ((-3.0, 0.5f0, Float64), (BigFloat(-3), 0.5, BigFloat))
                q = a + π * x - 2x^2
                F = integrate((π - 4x) / q, x, RuleBasedMethod())
                dF = Symbolics.expand_derivatives(Differential(x)(F))
                f = Symbolics.build_function(F, x; expression = Val(false))
                df = Symbolics.build_function(dF, x; expression = Val(false))
                ref, dref = setprecision(BigFloat, 512) do
                    A, B, X = BigFloat.((a, π, point))
                    Q = A + B * X - 2X^2
                    (log(-Q), (B - 4X) / Q)
                end
                for (actual, expected) in ((f(point), T(ref)), (df(point), T(dref)))
                    @test actual isa T
                    @test abs(actual - expected) <= 2eps(expected)
                end
            end
            for a in (BigFloat(-3.125), BigFloat(-3)), args in ((), (RuleBasedMethod(),))
                q = a + x * (π - 2x)
                F = integrate((π - 4x) / q, x, args...)
                expected = log(-a)
                for nanmath in (true, false)
                    f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
                    value = f(0.0)
                    @test value isa BigFloat
                    @test abs(value - expected) <= 2eps(expected)
                end
            end
            @testset "Factored coefficient precision" begin
                point = 0.5f0
                ref, dref = setprecision(BigFloat, 512) do
                    B, X = BigFloat(π), BigFloat(point)
                    Q = -3 + X * (B - 2X)
                    (log(-Q), (B - 4X) / Q)
                end
                for args in ((), (RuleBasedMethod(),))
                    F = integrate((π - 4.0x) / (-3.0 + x * (π - 2.0x)), x, args...)
                    dF = Symbolics.expand_derivatives(Differential(x)(F))
                    for nanmath in (true, false)
                        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
                        df = Symbolics.build_function(dF, x; expression = Val(false), nanmath)
                        for (actual, expected) in ((f(point), Float64(ref)), (df(point), Float64(dref)))
                            @test actual isa Float64
                            @test abs(actual - expected) <= 8eps(expected)
                        end
                    end
                end
                a, c = -big(13) // 4, -big(9) // 4
                expected = log(BigFloat(13) / 4)
                slope = setprecision(BigFloat, 512) do
                    BigFloat(π) / BigFloat(a)
                end
                for (p, q, value_at_zero, expected_slope, qa, qc) in (
                        (π + 2c * x, a + x * (π + c * x), expected, slope, a, c),
                        (π + 2c * x, a + π * x + c * x^2, expected, slope, a, c),
                        (π - 6x, -3 + x * (π - (big(5) // 2) * x) - (1 // big(2)) * x^2, log(BigFloat(3)), -BigFloat(π) / 3, big(-3), big(-3)),
                    )
                    for args in ((), (RuleBasedMethod(),))
                        F = integrate(p / q, x, args...)
                        dF = Symbolics.expand_derivatives(Differential(x)(F))
                        for nanmath in (true, false)
                            f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
                            value = f(0.0)
                            @test value isa BigFloat
                            @test abs(value - value_at_zero) <= 2eps(value_at_zero)
                            df = Symbolics.build_function(dF, x; expression = Val(false), nanmath)
                            derivative = df(0.0)
                            @test derivative isa BigFloat
                            @test abs(derivative - expected_slope) <= 2eps(BigFloat(expected_slope))
                            for pt in (0.5, 0.5f0)
                                fd_slope, fd_curv = setprecision(BigFloat, 512) do
                                    A, B, C, X = BigFloat(qa), BigFloat(π), BigFloat(qc), BigFloat(pt)
                                    Q = A + X * (B + C * X)
                                    N = B + 2C * X
                                    (N / Q, (2C * Q - N^2) / Q^2)
                                end
                                d1 = ForwardDiff.derivative(f, pt)
                                @test d1 isa BigFloat
                                @test abs(d1 - fd_slope) <= 8eps(BigFloat(fd_slope))
                                d2 = ForwardDiff.derivative(df, pt)
                                @test d2 isa BigFloat
                                @test abs(d2 - fd_curv) <= 8eps(BigFloat(fd_curv))
                            end
                        end
                    end
                end
                for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
                    F = integrate((π - 4.0x) / (-3.0 + x * (π - 2.0x)), x, args...)
                    f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
                    @test ForwardDiff.derivative(f, 0.5f0) isa Float64
                    @test abs(ForwardDiff.derivative(f, 0.5f0) - Float64(dref)) <= 8eps(Float64(dref))
                end
            end
            @testset "Derived BigFloat coefficients" begin
                point = 0.75
                for (c, term) in ((-3, -1), (-10 // 3, -4 // 3))
                    q = -3 + x * (π - BigFloat(2) * x) + term * x^2
                    p = π + 2c * x
                    expected = log(BigFloat(3))
                    slope = setprecision(BigFloat, 512) do
                        B, C, X = BigFloat.((π, c, point))
                        (B + 2C * X) / (-3 + X * (B + C * X))
                    end
                    for args in ((), (RuleBasedMethod(),))
                        F = integrate(p / q, x, args...)
                        dF = Symbolics.expand_derivatives(Differential(x)(F))
                        for nanmath in (true, false)
                            f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
                            df = Symbolics.build_function(dF, x; expression = Val(false), nanmath)
                            value, derivative = f(0.0), df(point)
                            @test value isa BigFloat
                            @test abs(value - expected) <= 2eps(expected)
                            @test derivative isa BigFloat
                            @test abs(derivative - slope) <= 2eps(BigFloat(slope))
                        end
                    end
                end
            end
        end
    end
    @testset "Complex evaluation" begin
        point = 0.5 + 0.25im
        for b in (π, ℯ), q in (-3 + b * x - 2x^2, -3 + x * (b - 2x)), args in ((), (RuleBasedMethod(),))
            F = integrate((b - 4x) / q, x, args...)
            dF = Symbolics.expand_derivatives(Differential(x)(F))
            Q = -3 + point * (b - 2point)
            slope = (b - 4point) / Q
            for nanmath in (true, false)
                f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
                df = Symbolics.build_function(dF, x; expression = Val(false), nanmath)
                @test isfinite(f(point))
                @test exp(f(point)) ≈ -Q
                actual = df(point)
                @test actual ≈ slope
                @test imag(actual) ≈ imag(slope)
            end
        end
    end
    @testset "Compiled values and derivatives across numeric types" begin
        exact = -big(17) // 5
        cases = (
            (-3, -2, -4, 0.5, Float64),
            (-3, -2, -4, 0.5f0, Float32),
            (-3, -2, -4.0, 0.5f0, Float64),
            (BigFloat(-3), -2, -4, 0.5, BigFloat),
            (big(-3), -2, -4, 0.5, BigFloat),
            (exact, -2, -4, 0.5, BigFloat),
            (exact + 1 // big(2)^100, -2, -4, 0.5, BigFloat),
            (-1, -3, -6, 0.0 + 0.0im, ComplexF64),
            (-3, -3, -6, 0.5235987755982988 + 0.8519649770923463im, ComplexF64),
        )
        D = Differential(x)
        for (a, c, e, point, T) in cases
            @testset "a=$a, c=$c, e=$e, x=$point" begin
                q = a + π * x + c * x^2
                F = integrate((π + e * x) / q, x, RuleBasedMethod())
                dF = Symbolics.expand_derivatives(D(F))
                ddF = Symbolics.expand_derivatives(D(dF))
                dddF = Symbolics.expand_derivatives(D(ddF))
                refs = setprecision(BigFloat, 512) do
                    X = big(point)
                    A, B, C, E = BigFloat.((a, π, c, e))
                    Q = A + B * X + C * X^2
                    slope = (B + 2C * X) / Q
                    scale = E / (2C)
                    (
                        scale * log(-Q), scale * slope,
                        scale * (2C / Q - slope^2), scale * (2slope^3 - 6C * slope / Q),
                    )
                end
                for nanmath in (true, false), (expr, ref) in zip((F, dF, ddF, dddF), refs)
                    f = Symbolics.build_function(expr, x; expression = Val(false), nanmath)
                    actual, expected = f(point), T(ref)
                    @test actual isa T
                    @test isfinite(actual)
                    @test abs(actual - expected) <= 2eps(abs(expected))
                end
            end
        end
    end
end

@testset "Negative-definite quadratic with divisions" begin
    @variables x
    q = -3 // 2 + x / 3 - 2x^2
    integrand = (1 // 3 - 4x) / q
    for (name, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))
        @testset "$name" begin
            result = integrate(integrand, x, args...)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for nanmath in (true, false)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath = nanmath)
                df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath = nanmath)
                expected = Symbolics.build_function(integrand, x; expression = Val(false), nanmath = nanmath)
                for T in (Float64, BigFloat), point in (-2, -1 // 2, 0, 1 // 4, 2)
                    value = f(T(point))
                    @test value isa Real && isfinite(value)
                    @test df(T(point)) ≈ expected(T(point))
                end
            end
        end
    end
end

@testset "Negative-definite quadratic in a power of x" begin
    @variables x a
    for q in (-1 - x^2 + x^3 - x^4, -1 + 3x^2 - x^4, a - x^2 - x^4, -1 - x^2 - x^4 + sin(x))
        @test !SymbolicIntegration.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
    end
    index = findfirst(==("1_1_1_7_6"), SymbolicIntegration.IDENTIFIERS)
    rule_1_1_1_7_6 = f -> SymbolicIntegration.rule3(SymbolicIntegration.RULES[index], Symbolics.value(f), Symbolics.value(x))
    @test isequal(simplify(Num(rule_1_1_1_7_6((1 + 2x) / (a + x + x^2))) - log(a + x + x^2)), 0)
    for (integrand, method) in (
            ((1 + 2x) / (-1 - x - x^2), rule_1_1_1_7_6),
            (2x * (1 + 2x^2) / (-1 - x^2 - x^4), f -> integrate(f, x, RuleBasedMethod())),
            (2x * (1 + 2x^2) / (-1 - x^2 - x^4), f -> integrate(f, x)),
        )
        result = Num(method(integrand))
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        f = Symbolics.build_function(result, x; expression = Val(false))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        expected = Symbolics.build_function(integrand, x; expression = Val(false))
        for point in (-2.0, -0.5, 0.0, 0.5, 2.0), T in (Float64, BigFloat)
            @test isfinite(f(T(point)))
            @test df(T(point)) ≈ expected(T(point))
        end
    end
end

@testset "Even-power quadratic with negative inner roots" begin
    @variables x a
    for q in (-1 - 3x^2 - x^4, -2 - 5x^4 - x^8, -3 // 2 - 3x^2 - x^4 / 2, -1 - 2x^2 - x^4)
        @test SymbolicIntegration.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
        integrand = Symbolics.expand_derivatives(Differential(x)(q)) / q
        magnitude = Symbolics.build_function(-q, x; expression = Val(false), nanmath = false)
        expected = Symbolics.build_function(integrand, x; expression = Val(false), nanmath = false)
        for args in ((), (RuleBasedMethod(),))
            result = integrate(integrand, x, args...)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            f = Symbolics.build_function(result, x; expression = Val(false), nanmath = false)
            df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath = false)
            for T in (Float32, Float64, BigFloat), point in (-2, -1 // 2, 0, 1 // 2, 2)
                v = T(point)
                @test f(v) ≈ log(magnitude(v))
                @test df(v) ≈ expected(v)
                @test ForwardDiff.derivative(f, v) ≈ expected(v)
            end
        end
    end
    # inner roots of both signs, positive inner roots, odd powers, zero constant, non-finite/symbolic b
    for q in (
            1 - 3x^2 - x^4, -1 + 2x^2 - x^4, -1 - 3x - x^2, -1 - 3x^3 - x^6,
            -3x^2 - x^4, -1 - Inf * x^2 - x^4, -1 - NaN * x^2 - x^4, -1 - a * x^2 - x^4,
        )
        @test !SymbolicIntegration.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
    end
    # fixed-width typemin coefficients must be rejected so `log(-q)` does not wrap signs
    for q in (
            typemin(Int64) - 7_000_000_000 * x^2 - x^4,
            -1 + typemin(Int64) * x^2 - x^4,
            -1 - 7_000_000_000 * x^2 + typemin(Int64) * x^4,
            typemin(Int128) - Int128(10)^20 * x^2 - x^4,
            -1 + typemin(Int128) * x^2 - x^4,
            -1 - Int128(10)^20 * x^2 + typemin(Int128) * x^4,
        )
        @test !SymbolicIntegration.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
    end
    q_tm = typemin(Int64) - 7_000_000_000 * x^2 - x^4
    integrand_tm = Symbolics.expand_derivatives(Differential(x)(q_tm)) / q_tm
    expected_tm = Symbolics.build_function(integrand_tm, x; expression = Val(false))
    for args in ((), (RuleBasedMethod(),))
        result_tm = integrate(integrand_tm, x, args...)
        df_tm = Symbolics.build_function(
            Symbolics.expand_derivatives(Differential(x)(result_tm)), x; expression = Val(false)
        )
        @test df_tm(1.0) ≈ expected_tm(1.0)
        @test df_tm(big"1.0") ≈ expected_tm(big"1.0")
    end
end

function contains_abs(u)
    u = Symbolics.unwrap(u)
    return Symbolics.iscall(u) && (Symbolics.operation(u) === abs || any(contains_abs, Symbolics.arguments(u)))
end

precise_quadratic_log(u) = SymbolicIntegration.contains_op(SymbolicIntegration.log_negative_quadratic, u)

@testset "Exact proportionality with named constants" begin
    @variables x a
    c = -2.4674011002723404
    for (args, expected) in (
            ((c, π, -1, π, -2), true),
            ((c, π, -1, Float64(π), -2), false),
            ((-3, ℯ, -2, ℯ, -4), true),
            ((-3, ℯ, -2, Float64(ℯ), -4), false),
            ((-3, ℯ, -2, π, -4), false),
            ((-3, π, -2, a, -4), nothing),
            ((3, 1, π, 1, 2Float64(π)), false),
            ((-3, π, -2, 0, 0), true),
            ((-3, 1, -2, 1 // 10, -0.4), true),
            ((-3, π, -2, 2 * Num(π), -8), true),
            ((-3, ℯ, -2, 2 * Num(ℯ), -8), true),
            ((-3, π, -2, 2Float64(π), -8), false),
            ((-3, π, -2, Num(π) / 2, -2), true),
            ((-3, π, -2, (1 // 2) * Num(π), -2), true),
            ((-3, ℯ, -2, Num(ℯ) / 3, -4 // 3), true),
            ((-3, π, -2, Num(π) / (2 // 3), -6), true),
            ((-3, π, -2, Float64(π) / 2, -2), false),
            ((-3, π, -2, Num(π) / a, -2), nothing),
            ((-3, π, -2, Num(π) / Num(ℯ), -2), nothing),
            ((-3, π, -2, Num(π) / (2 * Num(ℯ)), -2), nothing),
            ((-3, π, -2, Num(π) / Inf, -2), nothing),
            ((-3, π, -2, Num(π) / 0, -2), nothing),
        )
        @test SymbolicIntegration.exact_quadratic_log_match(args...) === expected
    end
    X = Symbolics.value(x)
    δ = 2.0^-55
    for (p, q, expected) in (
            (π - 2x, c + π * x - x^2, true),
            (Float64(π) - 2x, c + π * x - x^2, false),
            (Float64(π) - 2x, x * (π - x) + c, false),
            (1 - 4x, -3 + x - 2x^2, true),
            (π - 2x + δ * x * (1 + x) - δ * x^2, c + π * x - x^2, false),
            (π - 2x + δ * x * (1 + x) - δ * x^2, x * (π - x) + c, false),
            (π - 2x + δ * x * (1 + x) - δ * (x + x^2), c + π * x - x^2, true),
            (π - 2x + δ * x * (1 + x) - δ * (x + x^2), x * (π - x) + c, true),
            (1 - 2x, -1 - x^2 + π * x * (1 + x) - π * x^2 - π * x, false),
            (-2x, -1 - x^2 + π * x * (1 + x) - π * x^2 - π * x, true),
            ((1 - 4x) / 3, -3 + x - 2x^2 + π * x * (1 + x) - π * x^2 - π * x, true),
            ((1 - 3x) / 3, -3 + x - 2x^2 + π * x * (1 + x) - π * x^2 - π * x, false),
            (π - 2x, -3 + π * x - 2x^2, false),
            (π - 4x, -3 + π * x - 2x^2, true),
            (π - 4x, -3 + π * x - 2x^2 + a, false),
        )
        @test SymbolicIntegration.exact_quadratic_log_match(Symbolics.value(p), Symbolics.value(q), X) == expected
    end
end

@testset "Rounded numerator real primitive" begin
    @variables x
    q = -3 + π * x - 2x^2
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((Float64(π) - 4x) / q, x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        @test isfinite(f(0.0))
        setprecision(BigFloat, 256) do
            t, h = big"0.0", big"1e-30"
            slope = (f(t + h) - f(t - h)) / (2h)
            @test isapprox(slope, -BigFloat(Float64(π)) / 3; rtol = big"1e-20")
        end
    end
    for a in (-3, -2.4674011002723404)
        q = a + π * x - x^2
        F = integrate((Float64(π) - 2x) / q, x, RuleBasedMethod())
        f = Symbolics.build_function(F, x; expression = Val(false))
        point, h = 0.5 + 0.2im, 1.0e-5
        @test isfinite(f(point))
        @test (f(point + h) - f(point - h)) / (2h) ≈ (Float64(π) - 2point) / (a + π * point - point^2) rtol = 1.0e-8
    end
end

@testset "Rounded named-constant numerators" begin
    @variables x
    for args in ((), (RuleBasedMethod(),)), catch_errors in (true, false)
        options = (;
            catchNotImplementedError = catch_errors, catchAlgorithmFailedError = catch_errors,
        )
        # Centered slopes within 1e-17 of the vertex; the difference step bounds the error near 1e-25.
        c₀ = -2.4674011002723404
        for (numerator, q) in ((π, c₀ + π * x - x^2), (Float64(π), c₀ + π * x - x^2), (Float64(π), x * (π - x) + c₀))
            result = integrate((numerator - 2x) / q, x, args...; options...)
            exact = numerator === π
            @test precise_quadratic_log(result) == exact
            f = Symbolics.build_function(result, x; expression = Val(false), nanmath = true)
            setprecision(BigFloat, 256) do
                t = BigFloat(π) / 2 + big"1e-17"
                h = big"1e-36"
                slope = (f(t + h) - f(t - h)) / (2h)
                reference = (BigFloat(numerator) - 2t) / (BigFloat(c₀) + BigFloat(π) * t - t^2)
                @test (!exact && !isfinite(slope)) || isapprox(slope, reference; rtol = big"1e-20")
            end
        end
    end
end

@testset "Rounded numerator near the vertex" begin
    @variables x
    a = -2.4674011002723404
    q = a + π * x - x^2
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false), scale in (1, 2)
        F = integrate((scale * Float64(π) - 2scale * x) / q, x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        setprecision(BigFloat, 256) do
            t = BigFloat(π) / 2 + big"1e-17"
            h = big"1e-36"
            slope = (f(t + h) - f(t - h)) / (2h)
            reference = scale * (BigFloat(Float64(π)) - 2t) / (BigFloat(a) + BigFloat(π) * t - t^2)
            @test isfinite(f(t))
            @test isfinite(slope)
            @test isapprox(slope, reference; rtol = big"1e-20")
        end
    end
end

@testset "Scaled named-constant numerators" begin
    @variables x
    q = -3 + π * x - 2x^2
    for (integrand, scale) in (
            ((π - 8x + π) / q, 2),
            (((1 // 2) * Num(π) - 2x) / q, 1 // 2),
            ((Num(π) / 2 - 2x) / q, 1 // 2),
        )
        for method in (nothing, RuleBasedMethod())
            result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
            @test precise_quadratic_log(result)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for nanmath in (true, false)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
                df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath)
                for point in (big"0.5", big"-1.0", big"0.0")
                    ref, dref = setprecision(BigFloat, 512) do
                        X = BigFloat(point)
                        Q = -3 + π * X - 2X^2
                        (scale * log(-Q), scale * (π - 4X) / Q)
                    end
                    value = f(point)
                    @test isfinite(value)
                    @test value ≈ ref
                    @test df(point) ≈ dref
                end
            end
        end
    end
end

@testset "Real quadratic primitive with a named numerator" begin
    @variables x
    for (d, b, e, constant, divisor) in (
                (ℯ, π, -2 * Float64(ℯ) / Float64(π), ℯ, 1),
                (π, ℯ, -2 * Float64(π) / Float64(ℯ), π, 1),
                (Num(π) / 3, π, -2 / 3, π, 3),
                (π, π, -2, π, 1),
            ),
            args in ((), (RuleBasedMethod(),))
        F = integrate((d + e * x) / (-3 + b * x - x^2), x, args...)
        @test precise_quadratic_log(F) == (d === b)
        dF = Symbolics.expand_derivatives(Differential(x)(F))
        for nanmath in (false, true)
            f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
            df = Symbolics.build_function(dF, x; expression = Val(false), nanmath)
            setprecision(BigFloat, 256) do
                vertex = BigFloat(Float64(b)) / 2
                for point in (0.5, vertex)
                    reference = setprecision(BigFloat, 512) do
                        B, D, E, X = BigFloat.((b, constant, e, point))
                        (D / divisor + E * X) / (-3 + B * X - X^2)
                    end
                    @test begin
                        value = f(point)
                        value isa Real && isfinite(value)
                    end
                    @test isapprox(df(point), reference; rtol = 4eps(typeof(point)))
                    if point === vertex
                        h = BigFloat("1e-32")
                        @test isapprox((f(point + h) - f(point - h)) / (2h), reference; rtol = BigFloat("1e-24"))
                    end
                end
            end
        end
    end
end

@testset "Irrational quadratic logarithms" begin
    @variables x a
    lower = big(3141592653589793) // big(10)^15
    upper = big(3141592653589794) // big(10)^15
    π_upper = Rational{BigInt}(BigFloat(π, RoundUp; precision = 512))
    for (constant, linear, quadratic, expected) in (
            (-3, π, -2, true),
            (-3, ℯ, -2, true),
            (-lower^2 / 4, π, -1, false),
            (-upper^2 / 4, π, -1, true),
            (-π_upper^2 / 4, π, -1, false),
            (-1, 2, -1, false),
            (-3, Base.MathConstants.eulergamma, -2, false),
            (-3, a, -2, false),
            (-3, π, -Inf, false),
        )
        @test SymbolicIntegration.negative_definite_quadratic(constant, linear, quadratic) == expected
    end

    for args in ((), (RuleBasedMethod(),)), catch_errors in (true, false)
        options = (;
            catchNotImplementedError = catch_errors, catchAlgorithmFailedError = catch_errors,
        )
        for k in (π, ℯ), q in (-3 + k * x - 2x^2, -3 + x * (k - 2x))
            integrand = (k - 4x) / q
            result = integrate(integrand, x, args...; options...)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for nanmath in (true, false)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
                df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath)
                setprecision(BigFloat, 256) do
                    for T in (Float64, BigFloat), point in (-2, 0, 1, 2)
                        t = T(point)
                        qt = -3 + k * t - 2t^2
                        value = f(t)
                        @test value isa Real && isfinite(value)
                        @test isapprox(value, log(-qt); rtol = 64eps(T))
                        @test isapprox(df(t), (T(k) - 4t) / qt; rtol = 64eps(T))
                    end
                end
            end
        end

        # The constant term puts the maximum of `q` just below zero, at `π / 2`.
        c = -2.46740110027234
        result = integrate((π - 2x) / (c + π * x - x^2), x, args...; options...)
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        for nanmath in (true, false)
            f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
            df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath)
            setprecision(BigFloat, 256) do
                for t in (big"1.57079632", big"1.57079633")
                    qt = BigFloat(c) + BigFloat(π) * t - t^2
                    value = f(t)
                    @test value isa Real && isfinite(value)
                    @test isapprox(value, log(-qt); rtol = big"1e-55")
                    @test isapprox(df(t), (BigFloat(π) - 2t) / qt; rtol = big"1e-55")
                end
            end
            for t in (1.0, 2.0)
                qt = c + π * t - t^2
                @test isapprox(f(t), log(-qt); rtol = 8eps(Float64))
                @test isapprox(df(t), (π - 2t) / qt; rtol = 8eps(Float64))
            end
        end

        # The result must not depend on how the same quadratic is written.
        for q in (c + x * (π - x), (π - x) * x + c, c + π * x - x^2, -x^2 + π * x + c)
            result = integrate((π - 2x) / q, x, args...; options...)
            @test SymbolicIntegration.contains_op(SymbolicIntegration.log_negative_quadratic, result)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for nanmath in (true, false)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
                df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath)
                setprecision(BigFloat, 256) do
                    t = BigFloat(Float64(π)) / 2
                    qt = BigFloat(c) + BigFloat(π) * t - t^2
                    value = f(t)
                    @test value isa Real && isfinite(value)
                    @test isapprox(value, log(-qt); rtol = big"1e-55")
                    @test isapprox(df(t), (BigFloat(π) - 2t) / qt; rtol = big"1e-55")
                end
            end
        end

        # A numerator whose exact coefficient differs from the Float64 sum of its terms is not
        # proportional to the derivative, so the logarithm rule must not certify it.
        c₀ = -2.4674011002723404
        δ = 2.0^-55
        for q in (c₀ + π * x - x^2, c₀ + x * (π - x))
            p = π - 2x + δ * x * (1 + x) - δ * x^2
            @test isnothing(SymbolicIntegration.named_quadratic_log_integral(Symbolics.value(p), Symbolics.value(q), Symbolics.value(x)))
            result = integrate(p / q, x, args...; options...)
            @test !precise_quadratic_log(result)
            exact_p = π - 2x + δ * x * (1 + x) - δ * (x + x^2)
            result = integrate(exact_p / q, x, args...; options...)
            @test precise_quadratic_log(result)
            f = Symbolics.build_function(result, x; expression = Val(false), nanmath = true)
            setprecision(BigFloat, 256) do
                t = BigFloat(π) / 2 + big"1e-17"
                h = big"1e-36"
                slope = (f(t + h) - f(t - h)) / (2h)
                reference = (BigFloat(π) - 2t) / (BigFloat(c₀) + BigFloat(π) * t - t^2)
                @test isapprox(slope, reference; rtol = big"1e-20")
            end
        end

        for (q, sign, point) in (
                (-1 - x - x^2, -1, 1),
                (1 + x + x^2, 1, 1),
                (3 + π * x + 2x^2, 1, 1),
                (-1 + π * x + x^2, 1, 1),
                (-lower^2 / 4 + π * x - x^2, 1, 0),
                (-π_upper^2 / 4 + π * x - x^2, 1, 0),
                (1 + Base.MathConstants.eulergamma * x + x^2, 1, 1),
                (a + x + x^2, 1, 1),
            )
            expected = log(sign * q)
            dq = Symbolics.expand_derivatives(Differential(x)(q))
            result = integrate(dq / q, x, args...; options...)
            @test isequal(simplify(result - expected), 0)
            f = Symbolics.build_function(result, x, a; expression = Val(false))
            reference = Symbolics.build_function(expected, x, a; expression = Val(false))
            for T in (Float64, BigFloat)
                @test isequal(f(T(point), T(2)), reference(T(point), T(2)))
            end
        end
    end
end

@testset "Numerators beyond the exact polynomial degree limit" begin
    @variables x
    q = -3 + x * (π - 2x)
    X = Symbolics.value(x)
    for p in (
            (1 + x + x^2)^4,
            (1 + x^3)^4,
            (1 + x + x^2) * (2 + x + x^2) * (3 + x + x^2) * (1 + x),
        )
        @test isnothing(SymbolicIntegration.exact_polynomial(Symbolics.value(p), X))
        @test isnothing(SymbolicIntegration.named_quadratic_log_integral(Symbolics.value(p), Symbolics.value(q), X))
        for args in ((), (RuleBasedMethod(),))
            result = integrate(p / q, x, args...)
            @test occursin("∫", string(result))
            @test !contains_abs(result)
        end
    end
end

@testset "Logarithm multiplier from exact coefficients" begin
    @variables x
    a = Float16(4096)
    noise = 2a * x * (1 + x) - a * (x + x * (1 + x)) - a * x^2
    for (p, q) in (
            (π - 4x + noise, -3 + x * (π - 2x)),
            (ℯ - 4x + noise, -3 + ℯ * x - 2x^2),
            (π - (2 // 3) * x + noise, -9 + π * x - (1 // 3) * x^2),
        )
        for args in ((), (RuleBasedMethod(),))
            result = integrate(p / q, x, args...)
            @test SymbolicIntegration.contains_op(SymbolicIntegration.log_negative_quadratic, result)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for nanmath in (true, false)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
                df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath)
                reference = Symbolics.build_function(p / q, x; expression = Val(false))
                logarithm = Symbolics.build_function(q, x; expression = Val(false))
                setprecision(BigFloat, 256) do
                    for t in (big"0.75", big"1.25", big"-0.5")
                        qt = logarithm(t)
                        @test qt < 0
                        @test isapprox(f(t), log(-qt); rtol = big"1e-55")
                        @test isapprox(df(t), reference(t); rtol = big"1e-55")
                    end
                end
            end
        end
    end

    multiplier = SymbolicIntegration.exact_quotient_multiplier
    @test isequal(Symbolics.value(multiplier(-8 // 1, -2 // 1)), 2)
    @test isequal(Symbolics.value(multiplier(3 // 1, -12 // 1)), -1 // 8)
    @test isequal(simplify(multiplier(π, -2 // 1) + π / 4), 0)
end

@testset "Logarithm argument from exact coefficients" begin
    @variables x
    for scale in (10^6, 10^12)
        noise = scale * (π * x * (1 + x) - π * x^2 - π * x)
        for (p, q, slope) in (
                (π - 4x, -3 + x * (π - 2x) + noise, -BigFloat(π) / 3),
                (1 - 4x, -3 + x - 2x^2 + noise, -BigFloat(1) / 3),
            )
            for args in ((), (RuleBasedMethod(),))
                result = integrate(p / q, x, args...)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath = true)
                setprecision(BigFloat, 256) do
                    h = big"1e-36"
                    centered = (f(h) - f(-h)) / (2h)
                    @test isfinite(centered)
                    @test isapprox(centered, slope; rtol = big"1e-20")
                end
            end
        end
    end
end

@testset "Logarithm argument evaluates at integer points" begin
    @variables x
    q = -3 + x * (π - 2x)
    point = Int64(10_000_000_000)
    t = Float64(point)
    Q = -3 + t * (π - 2t)
    for args in ((), (RuleBasedMethod(),))
        F = integrate((π - 4x) / q, x, args...)
        dF = Symbolics.expand_derivatives(Differential(x)(F))
        for nanmath in (true, false)
            f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
            df = Symbolics.build_function(dF, x; expression = Val(false), nanmath)
            @test f(point) ≈ log(-Q)
            @test df(point) ≈ (π - 4t) / Q
        end
    end

    noise = π * x * (1 + x) - π * x^2 - π * x
    r = 4728779608739021 // 2251799813685248
    a = -19674011002723404 // 10^16
    for (p, q) in (
            (π - 4.2x, -3 + x * (π - 2.1x)),
            (1 - 4.2x, -3 + x - 2.1x^2 + noise),
            (π - 0.625x, -8.5 + x + π * x + 0.1875x^2 - 0.5 * (1 + x)^2),
            (π - (2 // 3) * x, -(17 // 2) + x + π * x + (1 // 6) * x^2 - (1 // 2) * (1 + x)^2),
            (π - 5x, -3 + x * (π - Float16(2.5) * x)),
            (π - 2r * x, -3 + x * (π - r * x)),
            (π - 2x, a + x + π * x - (1 // 2) * x^2 - (1 // 2) * (1 + x)^2),
        )
        reference = Symbolics.build_function(q, x; expression = Val(false))
        for args in ((), (RuleBasedMethod(),))
            result = integrate(p / q, x, args...)
            for nanmath in (true, false)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
                for point in (49, 101, 200)
                    expected = setprecision(BigFloat, 256) do
                        Float64(log(abs(reference(BigFloat(point)))))
                    end
                    value = f(point)
                    @test isfinite(value)
                    @test value isa Float64
                    @test isapprox(value, expected; rtol = 8eps())
                    @test isapprox(value, f(Float64(point)); rtol = 8eps())
                end
            end
        end
    end
end

@testset "Fractional argument coefficients" begin
    @variables x
    X = Symbolics.value(x)
    named = SymbolicIntegration.named_quadratic_log_integral
    literals = SymbolicIntegration.coefficient_literals

    q = -3 + x * (π - 2.1x)
    @test literals(Symbolics.value(q)) == [-2.1]
    argument = named(Symbolics.value(π - 4.2x), Symbolics.value(q), X)
    @test occursin("2.1", string(argument)) && !occursin("//", string(argument))

    q = -8.5 + x + π * x + 0.1875x^2 - 0.5 * (1 + x)^2
    argument = named(Symbolics.value(π - 0.625x), Symbolics.value(q), X)
    @test occursin("0.3125", string(argument))

    q = -(17 // 2) + x + π * x + (1 // 6) * x^2 - (1 // 2) * (1 + x)^2
    p = π - (2 // 3) * x
    @test !isnothing(named(Symbolics.value(p), Symbolics.value(q), X))
    for args in ((), (RuleBasedMethod(),))
        result = integrate(p / q, x, args...)
        @test SymbolicIntegration.contains_op(SymbolicIntegration.log_negative_quadratic, result)
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        for nanmath in (true, false)
            f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
            df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath)
            @test f(49) isa Float64
            @test isapprox(f(49), log(abs(-9 + 49π - 49^2 / 3)); rtol = 8eps())
            setprecision(BigFloat, 256) do
                t = big"1.0"
                h = big"1e-36"
                qt = -9 + BigFloat(π) * t - (BigFloat(1) / 3) * t^2
                expected_slope = (BigFloat(π) - (BigFloat(2) / 3) * t) / qt
                @test isapprox(f(t), log(-qt); rtol = big"1e-55")
                @test isapprox(df(t), expected_slope; rtol = big"1e-55")
                @test isapprox((f(t + h) - f(t - h)) / (2h), expected_slope; rtol = big"1e-20")
            end
        end
    end

    a = -19674011002723404 // 10^16
    q = a + x + π * x - (1 // 2) * x^2 - (1 // 2) * (1 + x)^2
    p = π - 2x
    @test !isnothing(named(Symbolics.value(p), Symbolics.value(q), X))
    for args in ((), (RuleBasedMethod(),))
        result = integrate(p / q, x, args...)
        @test SymbolicIntegration.contains_op(SymbolicIntegration.log_negative_quadratic, result)
        for nanmath in (true, false)
            f = Symbolics.build_function(result, x; expression = Val(false), nanmath)
            setprecision(BigFloat, 256) do
                t = BigFloat(π) / 2 + big"1e-17"
                h = big"1e-36"
                slope = (f(t + h) - f(t - h)) / (2h)
                reference = (BigFloat(π) - 2t) / (BigFloat(a) - BigFloat(1) / 2 + BigFloat(π) * t - t^2)
                @test isfinite(slope)
                @test isapprox(slope, reference; rtol = big"1e-20")
            end
        end
    end
end

@testset "Named-constant check precedes denominator expansion" begin
    @variables x a[1:12]
    index = findfirst(==("1_1_1_7_6"), SymbolicIntegration.IDENTIFIERS)
    rule = f -> SymbolicIntegration.rule3(SymbolicIntegration.RULES[index], Symbolics.value(f), Symbolics.value(x))
    f = sin(x) / (1 + x + x^2)^40
    p, q, X = Symbolics.value(sin(x)), Symbolics.value((1 + x + x^2)^40), Symbolics.value(x)
    @test isnothing(rule(f))
    @test isnothing(SymbolicIntegration.named_quadratic_log_integral(p, q, X))
    @test SymbolicIntegration.exact_quadratic_log_match(p, q, X)
    rule(f)
    @test @allocated(rule(f)) < 500_000

    f = sin(x) / ((1 + π * x) * prod(x + ai for ai in a))
    @test isnothing(rule(f))
    @test @allocated(rule(f)) < 500_000
end

@testset "Higher-degree composed quadratic with named constants" begin
    @variables x
    for k in (π, ℯ)
        q = -3 + k * x^2 - 2x^4
        @test !SymbolicIntegration.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
        integrand = (2Float64(k) * x - 8x^3) / q
        for args in ((), (RuleBasedMethod(),))
            result = integrate(integrand, x, args...)
            @test isequal(simplify(result - log(q)), 0)
        end
    end
end
@testset "Binomial logarithm domain" begin
    @variables x a
    for (n, c, d) in ((4, 1, 1), (6, 2, 3), (8, 3 // 2, 1 // 2))
        q = -c - d * x^n
        integrand = n * d * x^(n - 1) / q
        for method in (nothing, RuleBasedMethod())
            result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
            @test isequal(simplify(result + log(-q)), 0)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            f = Symbolics.build_function(result, x; expression = Val(false))
            df = Symbolics.build_function(derivative, x; expression = Val(false))
            for T in (Float64, BigFloat), point in (-2, -1, 0, 1, 2)
                v = T(point)
                @test f(v) ≈ -log(T(c) + T(d) * v^n)
                @test df(v) ≈ -T(n * d) * v^(n - 1) / (T(c) + T(d) * v^n)
            end
        end
    end
    for (c, d, n) in ((-1.0, -1.0, 4), (-1, -1.0, 6), (a, -1, 4), (-1, -1, 3))
        @test !SymbolicIntegration.negative_definite_binomial(Symbolics.value(c), Symbolics.value(d), n)
    end
    for q in (-1 - x^3, 1 - x^4, -1 + x^4, 1 + x^4, a - x^4)
        n = isequal(q, -1 - x^3) ? 3 : 4
        integrand = x^(n - 1) / q
        for method in (nothing, RuleBasedMethod())
            result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
            coefficient = isequal(q, 1 + x^4) || isequal(q, -1 + x^4) ? 1 : -1
            @test isequal(simplify(result - (1 // (coefficient * n)) * log(q); expand = true), 0)
        end
    end
end

@testset "Binomial logarithm coefficient and exponent types" begin
    @variables x
    exact(v) = v isa Rational ? big(numerator(v)) // big(denominator(v)) : big(v)
    # (a, b, n) in the integrand x^(n - 1) / (a + b * x^n)
    negated = (
        (-1, -1, Int8(4)),
        (-1, -1, UInt8(4)),
        (-1, Int8(-100), 4),
        (-1, Int64(-2)^61, 4),
        (-1, -3_000_000_000_000_000_000, big(4)),
        (-1, big(-1), UInt64(4)),
        (-1, Int128(-1), UInt64(4)),
        (-3 // 2, -5 // 3, 4),
    )
    declined = (
        (-1, -1, UInt64(4)),
        (-1, -1, UInt128(4)),
        (-1, -3_000_000_000_000_000_000, 4),
        (-1, Int64(-2)^61 - 1, 4),
        (-1, typemin(Int64), big(4)),
        (typemin(Int64), -1, 4),
        (typemin(Int64), big(-1), 4),
    )
    for (cases, negate) in ((negated, true), (declined, false)), (a, b, n) in cases
        @test SymbolicIntegration.negative_definite_binomial(a, b, n) == negate
        q = a + b * x^n
        integrand = x^(n - one(n)) / q
        for method in (nothing, RuleBasedMethod())
            result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
            if negate
                f = Symbolics.build_function(result, x; expression = Val(false))
                for point in big.((-2, 0, 2))
                    @test f(point) ≈ log(-exact(a) - exact(b) * point^4) / (exact(b) * big(n))
                end
            else
                @test isequal(result, log(q) / (b * n))
            end
        end
    end
end

@testset "Affine reciprocal logarithm domain" begin
    @variables x a b
    # (integrand, parameter values, pole, primitive `log(abs(affine)) * scale`)
    cases = (
        (1 / (x + 1), (0, 1), -1, v -> log(abs(v + 1))),
        (1 / (1 - x), (0, 1), 1, v -> -log(abs(1 - v))),
        (3 / (2x + 3), (0, 1), -3 // 2, v -> 3 * log(abs(2v + 3)) / 2),
        (1 / (a + b * x), (2, 5), -2 // 5, v -> log(abs(2 + 5v)) / 5),
        (1 / (a + b * x), (-2, -5), -2 // 5, v -> -log(abs(-2 - 5v)) / 5),
        (1 / (x + a / b), (2, 1), -2, v -> log(abs(v + 2))),
        (1 / (a * (x + b)), (2, 5), -5, v -> log(abs(v + 5)) / 2),
    )
    for (integrand, parameters, pole, primitive) in cases, method in (nothing, RuleBasedMethod())
        result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        for nanmath in (true, false)
            f = Symbolics.build_function(result, x, a, b; expression = Val(false), nanmath)
            df = Symbolics.build_function(derivative, x, a, b; expression = Val(false), nanmath)
            expected = Symbolics.build_function(integrand, x, a, b; expression = Val(false))
            for T in (Float64, BigFloat), offset in (-3, -1 // 2, 1 // 2, 3)
                point = (T(pole + offset), T.(parameters)...)
                @test f(point...) ≈ primitive(point[1])
                @test df(point...) ≈ expected(point...)
            end
        end
    end
end

@testset "Complex affine reciprocal keeps the complex logarithm" begin
    @syms z::Complex{Real} w::Number t::Real
    for (integrand, variable) in (
            (1 / (1 + z), z),
            (1 / (1 + w), w),
            (1 / (t + im), t),
            (1 / (1 + im * t), t),
        )
        result = SymbolicIntegration.integrate_rule_based(integrand, variable)
        @test !SymbolicIntegration.contains_op(abs, result)
        @test SymbolicIntegration.contains_op(log, result)
    end
end

@testset "Irrational quadratic logarithm" begin
    @variables x z
    SI = SymbolicIntegration
    bound(k, p, step) = setprecision(BigFloat, p) do
        Rational{BigInt}(step(BigFloat(k)))
    end
    for k in (π, ℯ)
        for (a, c) in ((-3, -2), (-bound(k, 180, nextfloat)^2 / 4, -1), (-1, -3))
            q = a + k * x + c * x^2
            F = integrate((k + 2c * x) / q, x, RuleBasedMethod())
            @test SI.contains_op(SI.log_negative_quadratic, F)
            dF = Symbolics.expand_derivatives(Differential(x)(F))
            f = Symbolics.build_function(F, x; expression = Val(false))
            df = Symbolics.build_function(dF, x; expression = Val(false))
            setprecision(BigFloat, 256) do
                for T in (Float64, BigFloat)
                    vertex = -T(k) / (2T(c))
                    large = T === BigFloat ? parse(BigFloat, "1e200") : 1.0e200
                    for point in (zero(T), one(T), -one(T), vertex, prevfloat(vertex), nextfloat(vertex), large, -large)
                        ref, dref = setprecision(BigFloat, 1024) do
                            A, B, C, X = BigFloat.((a, k, c, point))
                            s = (C * X + B) * X
                            Q = A + s
                            val = -3 // 2 < Q < -1 // 2 ? log1p(-(A + 1 + s)) : log(-Q)
                            (val, (B + 2C * X) / Q)
                        end
                        for (actual, expected) in ((f(point), T(ref)), (df(point), T(dref)))
                            @test isfinite(actual)
                            @test abs(actual - expected) <= 2eps(expected)
                        end
                    end
                end
            end
        end
    end
    for (a, b, c) in (
            (1, 1, 1), (-3, 1, -2), (-1, 1, 1),
            (z, 1, 1), (-1, 2, -1),
            (-bound(π, 53, prevfloat)^2 / 4, π, -1),
            (-bound(π, 512, nextfloat)^2 / 4, π, -1),
            (-3, Base.MathConstants.eulergamma, -2),
        )
        q = a + b * x + c * x^2
        F = integrate((b + 2c * x) / q, x, RuleBasedMethod())
        @test !SI.contains_op(SI.log_negative_quadratic, F)
        expected = if isequal((a, b, c), (-1, 2, -1))
            2.0 * log(abs(1 - x))
        else
            SI.negative_definite_quadratic(Symbolics.value(a), Symbolics.value(b), Symbolics.value(c)) ? log(-q) : log(q)
        end
        @test isequal(simplify(F - expected), 0)
    end
    setprecision(BigFloat, 8) do
        a = nextfloat(-Float32(Float64(π)^2 / 4))
        F = SI.trinomial_log_primitive(a, π, -1, π, -2, Symbolics.value(x))
        @test !SI.contains_op(SI.log_negative_quadratic, F)
    end
end

@testset "Substitution preserves logarithm phase" begin
    @syms t::Real
    for c in (im, 2)
        F = integrate(Num(1 / (t * (1 + log(c * t)))), Num(t))
        f = build_function(F, t; expression = Val(false), nanmath = false)
        p, h = 1.1, 1.0e-5
        @test (f(p + h) - f(p - h)) / (2h) ≈ 1 / (p * (1 + log(c * p))) rtol = 1.0e-8
    end
    for c in (1, im)
        F = integrate(Num(1 / (1 - cos(c * t) + sin(c * t))), Num(t), RuleBasedMethod())
        @test !SymbolicIntegration.contains_int(F)
        f = build_function(F, t; expression = Val(false), nanmath = false)
        p, h = 1.1, 1.0e-5
        @test (f(p + h) - f(p - h)) / (2h) ≈ 1 / (1 - cos(c * p) + sin(c * p)) rtol = 1.0e-8
    end
end

@testset "Composite substitutions preserve remaining variables" begin
    @syms x::Real u::Real
    SI = SymbolicIntegration
    integrand = 1 / (1 + x)
    @test isequal(SI.int_and_subst(integrand, x, x^2, im * x, "composite"), log(abs(1 + x)))
    @test isequal(SI.int_and_subst(integrand, x, 1 + x, im * x, "composite"), log(im * x))
    marked = SI.SymbolicUtils.setmetadata(u, SI.ComplexSubstitution, (x, x, im * x))
    @test !SI.real_after_substitution(1 + marked)
    @test SI.real_after_substitution(1 - abs(marked))
end

@testset "Repeat affine reciprocal integration" begin
    @variables x
    for (integrand, points, expected) in (
                (1 / (1 + x), (-3.0, 2.0), p -> log(abs(1 + p))),
                (2 / (3 + 2x), (-3.0, 2.0), p -> log(abs(3 + 2p))),
                (1 / x, (0.5, 2.0), log),
            ), method in (nothing, RuleBasedMethod())
        first = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
        second = isnothing(method) ? integrate(first, x) : integrate(first, x, method)
        @test !SymbolicIntegration.contains_int(second)
        if !SymbolicIntegration.contains_int(second)
            f = build_function(second, x; expression = Val(false), nanmath = false)
            for p in points
                h = 1.0e-5
                @test (f(p + h) - f(p - h)) / (2h) ≈ expected(p) rtol = 1.0e-8
            end
        end
    end
end

@testset "Affine absolute logarithm rule guards" begin
    @syms x::Real u::Real z::Complex{Real}
    index = findfirst(==("3_3_affine_abs_log"), SymbolicIntegration.IDENTIFIERS)
    rule = SymbolicIntegration.RULES[index]
    @test SymbolicIntegration.rule3(rule, log(abs(1 + 2x)), x) !== nothing
    @test SymbolicIntegration.rule3(rule, log(abs(1 + x^2)), x) === nothing
    @test SymbolicIntegration.rule3(rule, log(abs(1 + z * x)), x) === nothing
    marked = SymbolicIntegration.SymbolicUtils.setmetadata(u, SymbolicIntegration.ComplexSubstitution, (x, x, im * x))
    @test SymbolicIntegration.rule3(rule, log(abs(1 + marked)), marked) === nothing
end

@testset "Rounded quadratic compiled derivatives" begin
    @variables x
    a = -2.4674011002723404
    point = Float64(π) / 2 + 1.0e-8
    reference = setprecision(BigFloat, 512) do
        A, B, D, X = BigFloat.((a, π, Float64(π), point))
        (D - 2X) / (A + B * X - X^2)
    end
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((Float64(π) - 2x) / (a + π * x - x^2), x, args...)
        df = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F)), x; expression = Val(false), nanmath)
        @test isapprox(df(point), reference; rtol = 1.0e-8)
        D = Differential(x)
        dF = Symbolics.expand_derivatives(D(F))
        ddF = Symbolics.expand_derivatives(D(dF))
        dddF = Symbolics.expand_derivatives(D(ddF))
        refs = setprecision(BigFloat, 512) do
            A, B, N, X = BigFloat.((a, π, Float64(π), 0.5))
            q = A + B * X - X^2
            n = N - 2X
            qp = B - 2X
            (-2 / q - n * qp / q^2, 4qp / q^2 + 2n / q^2 + 2n * qp^2 / q^3)
        end
        for (expr, ref) in zip((ddF, dddF), refs)
            derivative = Symbolics.build_function(expr, x; expression = Val(false), nanmath)
            @test isapprox(derivative(0.5), ref; rtol = 1.0e-12)
        end
    end
end

@testset "Rounded quadratic integer coefficients" begin
    @variables x
    c = -(Int64(1) << 31)
    ref = setprecision(BigFloat, 512) do
        A, B, D, X = BigFloat.((c, π, Float64(π), π))
        scale = one(A)
        root = sqrt(4A^2 - B^2)
        scale * log(-(A + B * X + A * X^2)) + (D - B) * (2 / root) * atan((2A * X + B) / root)
    end
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((Float64(π) + 2c * x) / (c + π * x + c * x^2), x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        @test isfinite(f(π))
        @test isapprox(f(π), ref; rtol = 1.0e-12)
        @test ForwardDiff.derivative(f, 0.5) ≈ (Float64(π) + 2c * 0.5) / (c + π * 0.5 + c * 0.5^2)
    end
end

@testset "Rounded quadratic stationary points" begin
    @variables x
    a = -2.4674011002723404
    d = Float64(π)
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((d - 2x) / (a + π * x - x^2), x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        for point in (d / 2, nextfloat(d / 2))
            dual = f(ForwardDiff.Dual(point, 1.0))
            reference = setprecision(BigFloat, 512) do
                A, B, D, X = BigFloat.((a, π, d, point))
                (D - 2X) / (A + B * X - X^2)
            end
            @test isapprox(ForwardDiff.value(dual), f(point); rtol = 1.0e-12)
            @test isapprox(ForwardDiff.partials(dual)[1], reference; rtol = 1.0e-8, atol = 1.0e-12)
        end
        F = integrate((d - 6x) / (-3 + π * x - 3x^2), x, args...)
        df = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F)), x; expression = Val(false), nanmath)
        root = Rational{BigInt}(d) / 6
        slope = df(root)
        @test slope isa BigFloat
        @test iszero(slope)
        @test begin
            complex_slope = df(complex(root))
            complex_slope isa Complex{BigFloat} && iszero(complex_slope)
        end
        nearby = root + 1 // big(10)^20
        reference = setprecision(BigFloat, 512) do
            B, D, X = BigFloat.((π, d, nearby))
            (D - 6X) / (-3 + B * X - 3X^2)
        end
        @test isfinite(df(nearby))
        @test isapprox(df(nearby), reference; rtol = big"1e-30")
        @test isapprox(df(complex(nearby)), reference; rtol = big"1e-30")
    end
    root = Rational{BigInt}(d) / 6
    @test begin
        slope = SymbolicIntegration.rounded_quadratic_derivative(-3, π, -3, d, -6, complex(root), 1)
        slope isa Complex{BigFloat} && iszero(slope)
    end
    point = complex(root, 1 // big(10)^20)
    reference = setprecision(BigFloat, 512) do
        X = Complex{BigFloat}(point)
        (BigFloat(d) - 6X) / (-3 + BigFloat(π) * X - 3X^2)
    end
    @test isapprox(SymbolicIntegration.rounded_quadratic_derivative(-3, π, -3, d, -6, point, 1), reference; rtol = big"1e-30")
end

@testset "Rounded quadratic zero enclosures" begin
    R = SymbolicIntegration.Nemo.ArbField(256; cached = false)
    small = R("0 +/- 1e-330")
    wide = R("0 +/- 1e-320")
    @test SymbolicIntegration.quadratic_ball_accurate(small, Float64, 53)
    @test !SymbolicIntegration.quadratic_ball_accurate(wide, Float64, 53)
    @test !SymbolicIntegration.quadratic_ball_accurate(small, BigFloat, 256)
end

function quadratic_dual_batch(f, count)
    total = 0.0
    for i in 1:count
        total += ForwardDiff.derivative(f, 0.5 + i * 1.0e-8)
    end
    return total
end

@testset "Float32 rounded quadratic stationary point" begin
    @variables x
    a, d = -1.233701f0, Float32(π)
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((d - 4.0f0 * x) / (a + π * x - 2.0f0 * x^2), x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        point = d / 4
        for t in (prevfloat(point), point, nextfloat(point))
            dual = f(ForwardDiff.Dual(t, 1.0f0))
            reference = setprecision(BigFloat, 512) do
                A, B, D, X = BigFloat.((a, π, d, t))
                (D - 4X) / (A + B * X - 2X^2)
            end
            @test isapprox(ForwardDiff.value(dual), f(t); rtol = 2.0f-6)
            @test isapprox(ForwardDiff.partials(dual)[1], reference; rtol = 5.0f-5, atol = 2.0f-6)
        end
    end
end

@testset "Rounded quadratic repeated dual evaluation" begin
    @variables x
    d = Float64(π)
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((d - 6x) / (-3.0 + π * x - 3.0 * x^2), x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        for t in (0.5, 0.500001, 0.7)
            reference = setprecision(BigFloat, 512) do
                B, D, X = BigFloat.((π, d, t))
                (D - 6X) / (-3 + B * X - 3X^2)
            end
            @test isapprox(ForwardDiff.derivative(f, t), reference; rtol = 1.0e-12)
        end
        quadratic_dual_batch(f, 200)
        bytes = @allocated quadratic_dual_batch(f, 200)
        @test bytes < 256 * 200
    end
end

@testset "Rounded quadratic scaled duals" begin
    @variables x
    for (a, c, point) in (
                (-ldexp(1.0, 43), -ldexp(1.0, -40), 1.0e153),
                (-ldexp(1.0, 43), -ldexp(1.0, -40), 1.0e155),
                (-ldexp(1.0, 43), -ldexp(1.0, -40), 1.0e160),
                (-ldexp(1.0, 43), -ldexp(1.0, -40), 1.0e161),
                (-ldexp(1.0, 523), -ldexp(1.0, -520), 0.5),
            ),
            args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        d, e = Float64(π), 2c
        F = integrate((d + e * x) / (a + π * x + c * x^2), x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        df = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F)), x; expression = Val(false), nanmath)
        reference = setprecision(BigFloat, 512) do
            A, B, C, D, E, X = BigFloat.((a, π, c, d, e, point))
            q = A + B * X + C * X^2
            scale = E / (2C)
            root = sqrt(4A * C - B^2)
            n = D + E * X
            (
                scale * log(-q) + (D - scale * B) * (2 / root) * atan((2C * X + B) / root), n / q,
                (E * q - n * (B + 2C * X)) / q^2,
            )
        end
        dual = f(ForwardDiff.Dual(point, 1.0))
        @test isfinite(ForwardDiff.value(dual))
        @test isapprox(ForwardDiff.value(dual), reference[1]; rtol = 1.0e-12)
        @test isapprox(ForwardDiff.partials(dual)[1], reference[2]; rtol = 1.0e-10)
        derivative_dual = df(ForwardDiff.Dual(point, 1.0))
        @test isapprox(ForwardDiff.value(derivative_dual), reference[2]; rtol = 1.0e-10)
        @test isapprox(ForwardDiff.partials(derivative_dual)[1], reference[3]; rtol = 1.0e-8, atol = 4.0e-323)
    end
end

@testset "Rounded quadratic derivative repeated dual evaluation" begin
    @variables x
    d = Float64(π)
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((d - 4x) / (-3.0 + π * x - 2.0 * x^2), x, args...)
        df = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F)), x; expression = Val(false), nanmath)
        for t in (0.5, 0.500001, 0.7)
            slope, curvature = setprecision(BigFloat, 512) do
                B, D, X = BigFloat.((π, d, t))
                q = -3 + B * X - 2X^2
                n = D - 4X
                (n / q, (-4q - n * (B - 4X)) / q^2)
            end
            dual = df(ForwardDiff.Dual(t, 1.0))
            @test isapprox(ForwardDiff.value(dual), slope; rtol = 1.0e-12)
            @test isapprox(ForwardDiff.partials(dual)[1], curvature; rtol = 1.0e-12)
        end
        quadratic_dual_batch(df, 200)
        bytes = @allocated quadratic_dual_batch(df, 200)
        @test bytes < 256 * 200
    end
end

@testset "Symbolic quadratic logarithm coefficient" begin
    @variables x t
    q = -3 + π * x - x^2
    d = Num(π) * (sin(t)^2 + cos(t)^2)
    for args in ((), (RuleBasedMethod(),)), nanmath in (true, false)
        F = integrate((d - 2x) / q, x, args...)
        f = Symbolics.build_function(F, x, t; expression = Val(false), nanmath)
        df = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F)), x, t; expression = Val(false), nanmath)
        for point in (-1.0, 0.5, 2.0)
            denominator = -3 + Float64(π) * point - point^2
            @test isapprox(f(point, 0.7), log(-denominator); rtol = 1.0e-12)
            @test isapprox(df(point, 0.7), (Float64(π) - 2point) / denominator; rtol = 1.0e-12)
        end
    end
end

@testset "Named quadratic prepared dual evaluation" begin
    @variables x
    e = -2 * Float64(ℯ) / Float64(π)
    for args in ((), (RuleBasedMethod(),)), nanmath in (false, true)
        F = integrate((ℯ + e * x) / (-3 + π * x - x^2), x, args...)
        @test SymbolicIntegration.contains_op(SymbolicIntegration.rounded_quadratic_prepared, F)
        dF = Symbolics.expand_derivatives(Differential(x)(F))
        f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
        df = Symbolics.build_function(dF, x; expression = Val(false), nanmath)
        for t in (0.1, 0.5, 0.9)
            prim, slope, curv = setprecision(BigFloat, 512) do
                A, B, C, D, E, X = BigFloat.((-3, π, -1, ℯ, e, t))
                q = A + B * X + C * X^2
                n = D + E * X
                scale = E / (2C)
                root = sqrt(4A * C - B^2)
                (
                    scale * log(-q) + (D - scale * B) * (2 / root) * atan((2C * X + B) / root),
                    n / q,
                    (E * q - n * (B + 2C * X)) / q^2,
                )
            end
            @test isapprox(f(t), prim; rtol = 1.0e-12)
            @test isapprox(df(t), slope; rtol = 1.0e-12)
            dual = f(ForwardDiff.Dual(t, 1.0))
            @test isapprox(ForwardDiff.value(dual), prim; rtol = 1.0e-12)
            @test isapprox(ForwardDiff.partials(dual)[1], slope; rtol = 1.0e-12)
            ddual = df(ForwardDiff.Dual(t, 1.0))
            @test isapprox(ForwardDiff.value(ddual), slope; rtol = 1.0e-12)
            @test isapprox(ForwardDiff.partials(ddual)[1], curv; rtol = 1.0e-12)
        end
        quadratic_dual_batch(f, 200)
        @test (@allocated quadratic_dual_batch(f, 200)) < 256 * 200
        quadratic_dual_batch(df, 200)
        @test (@allocated quadratic_dual_batch(df, 200)) < 256 * 200
    end
    a_vertex = -2.4674011002723404
    vertex = Float64(π) / 2
    for args in ((), (RuleBasedMethod(),)), nanmath in (false, true)
        F = integrate((ℯ + e * x) / (a_vertex + π * x - x^2), x, args...)
        df = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F)), x; expression = Val(false), nanmath)
        for t in (prevfloat(vertex), vertex, nextfloat(vertex))
            slope, curv = setprecision(BigFloat, 512) do
                A, B, C, D, E, X = BigFloat.((a_vertex, π, -1, ℯ, e, t))
                q = A + B * X + C * X^2
                n = D + E * X
                (n / q, (E * q - n * (B + 2C * X)) / q^2)
            end
            ddual = df(ForwardDiff.Dual(t, 1.0))
            @test isapprox(ForwardDiff.value(ddual), slope; rtol = 1.0e-12)
            @test isapprox(ForwardDiff.partials(ddual)[1], curv; rtol = 1.0e-12)
        end
    end
end

@testset "Float32 promotion with named quadratic coefficients" begin
    @variables x
    consume(y::Float32) = y
    a, b, c, d = -3.0f0, π, -1.0f0, ℯ
    e = -2.0f0 * Float32(d) / Float32(b)
    point = 0.5f0
    prim_ref, slope_ref, curv_ref = setprecision(BigFloat, 512) do
        A, B, C, D, E, X = BigFloat.((a, b, c, d, e, point))
        q = A + B * X + C * X^2
        n = D + E * X
        scale = E / (2C)
        root = sqrt(4A * C - B^2)
        (
            scale * log(-q) + (D - scale * B) * (2 / root) * atan((2C * X + B) / root),
            n / q,
            (E * q - n * (B + 2C * X)) / q^2,
        )
    end
    @test Float32(slope_ref) === -1.1035147f0
    for args in ((), (RuleBasedMethod(),)), nanmath in (false, true), expr_mode in (false, true)
        F = integrate((d + e * x) / (a + b * x + c * x^2), x, args...)
        dF = Symbolics.expand_derivatives(Differential(x)(F))
        build_fn(expr) = expr_mode ?
            Core.eval(@__MODULE__, Symbolics.build_function(expr, x; expression = Val(true), nanmath)) :
            Symbolics.build_function(expr, x; expression = Val(false), nanmath)
        f = build_fn(F)
        df = build_fn(dF)
        val = f(point)
        @test val isa Float32
        @test abs(val - Float32(prim_ref)) <= 2eps(Float32(prim_ref))
        slope = df(point)
        @test slope isa Float32
        @test consume(slope) === slope
        @test abs(slope - Float32(slope_ref)) <= 2eps(abs(Float32(slope_ref)))
        dual = f(ForwardDiff.Dual(point, 1.0f0))
        @test ForwardDiff.value(dual) isa Float32
        @test ForwardDiff.partials(dual)[1] isa Float32
        @test abs(ForwardDiff.value(dual) - Float32(prim_ref)) <= 2eps(Float32(prim_ref))
        @test abs(ForwardDiff.partials(dual)[1] - Float32(slope_ref)) <= 2eps(abs(Float32(slope_ref)))
        ddual = df(ForwardDiff.Dual(point, 1.0f0))
        @test ForwardDiff.value(ddual) isa Float32
        @test ForwardDiff.partials(ddual)[1] isa Float32
        @test abs(ForwardDiff.value(ddual) - Float32(slope_ref)) <= 2eps(abs(Float32(slope_ref)))
        @test abs(ForwardDiff.partials(ddual)[1] - Float32(curv_ref)) <= 2eps(abs(Float32(curv_ref)))
        @test f(0.5) isa Float64 && df(0.5) isa Float64
        @test f(big"0.5") isa BigFloat && df(big"0.5") isa BigFloat
    end
    F_int = Num(SymbolicIntegration.trinomial_log_fallback(-3, π, -1, ℯ, e, Symbolics.value(x)))
    df_int = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F_int)), x; expression = Val(false), nanmath = false)
    @test df_int(0.5f0) isa Float32
    F_div = integrate((Num(π) / 3 - (2 / 3) * x) / (-3 + π * x - x^2), x, RuleBasedMethod())
    df_div = Symbolics.build_function(Symbolics.expand_derivatives(Differential(x)(F_div)), x; expression = Val(false), nanmath = false)
    @test df_div(0.5f0) isa Float64
    d_big = SymbolicIntegration.SymbolicUtils.term(*, BigFloat(2), ℯ)
    e_big = -4 * BigFloat(ℯ) / BigFloat(π)
    F_big = integrate((Num(d_big) + e_big * x) / (-3 + π * x - x^2), x, RuleBasedMethod())
    f_big = Symbolics.build_function(F_big, x; expression = Val(false), nanmath = false)
    @test f_big(0.5f0) isa BigFloat
    @test ForwardDiff.value(f_big(ForwardDiff.Dual(big"0.5", big"1.0"))) isa BigFloat
end
