using Test
using SymbolicIntegration
using Symbolics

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
                for (p, q, value_at_zero, expected_slope) in (
                        (π + 2c * x, a + x * (π + c * x), expected, slope),
                        (π - 6x, -3 + x * (π - (big(5) // 2) * x) - (1 // big(2)) * x^2, log(BigFloat(3)), -BigFloat(π) / 3),
                    )
                    for args in ((), (RuleBasedMethod(),))
                        F = integrate(p / q, x, args...)
                        dF = Symbolics.expand_derivatives(Differential(x)(F))
                        for nanmath in (true, false)
                            f = Symbolics.build_function(F, x; expression = Val(false), nanmath)
                            value = f(0.0)
                            @test value isa BigFloat
                            @test abs(value - value_at_zero) <= 2eps(value_at_zero)
                        end
                        df = Symbolics.build_function(dF, x; expression = Val(false))
                        derivative = df(0.0)
                        @test derivative isa BigFloat
                        @test abs(derivative - expected_slope) <= 2eps(BigFloat(expected_slope))
                    end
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

function contains_abs(u)
    u = Symbolics.unwrap(u)
    return Symbolics.iscall(u) && (Symbolics.operation(u) === abs || any(contains_abs, Symbolics.arguments(u)))
end

precise_quadratic_log(u) = contains_abs(u) ||
    SymbolicIntegration.contains_op(SymbolicIntegration.log_negative_quadratic, u)

@testset "Exact proportionality with named constants" begin
    @variables x a
    c = -2.4674011002723404
    for (args, expected) in (
            ((c, π, -1, π, -2), true),
            ((c, π, -1, Float64(π), -2), false),
            ((-3, ℯ, -2, ℯ, -4), true),
            ((-3, ℯ, -2, Float64(ℯ), -4), false),
            ((-3, ℯ, -2, π, -4), false),
            ((-3, π, -2, a, -4), false),
            ((3, 1, π, 1, 2Float64(π)), false),
            ((-3, π, -2, 0, 0), true),
            ((-3, 1, -2, 1 // 10, -0.4), true),
        )
        @test SymbolicIntegration.exact_quadratic_log_match(args...) == expected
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
            2.0 * log(1 - x)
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
