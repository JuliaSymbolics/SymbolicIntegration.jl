using Test
using SymbolicIntegration
using SymbolicUtils
using Symbolics

@testset "Exponential quotient on the real line" begin
    @variables x
    for (integrand, sign) in ((x / (exp(x) - 1), 1), (x / (1 - exp(x)), -1))
        F = integrate(integrand, x, RuleBasedMethod())
        f = Symbolics.build_function(F, x; expression = Val(false))
        for t in (-0.6, 0.7)
            h = 1.0e-6
            @test isfinite(f(t))
            @test (f(t + h) - f(t - h)) / (2h) ≈ sign * t / expm1(t) atol = 1.0e-8
        end
    end
end

@testset "Removable exponential quotients at zero" begin
    @variables x a k
    cases = (
        ("positive", x / (exp(x) - 1), 1, 1, false),
        ("negative", x / (1 - exp(x)), -1, 1, false),
        ("weighted", x * exp(x) / (exp(x) - 1), 1, 1, true),
        ("symbolic coefficient and rate", x / (a * exp(k * x) - a), -3, -2, false),
        ("weighted symbolic coefficient and rate", x * exp(k * x) / (a * exp(k * x) - a), 3, -2, true),
        ("large symbolic rate", x / (a * exp(k * x) - a), 3, 10^10, false),
    )
    for (name, integrand, coefficient, rate, weighted) in cases
        F = integrate(integrand, x, RuleBasedMethod())
        f = Symbolics.build_function(F, x, a, k; expression = Val(false))
        if weighted && rate == 1
            @test isfinite(f(4611686018427387905 // 9223372036854775783, coefficient, rate))
        end
        for T in (Float32, Float64, BigFloat)
            @testset "$name, $T" begin
                δ = (T === Float32 ? 1.0f-8 : eps(T) / 8) / abs(rate)
                left, right = f(-δ, coefficient, rate), f(δ, coefficient, rate)
                @test isfinite(left)
                @test isfinite(right)
                @test isfinite(f(zero(T), coefficient, rate))
                @test (right - left) / (2δ) ≈ inv(T(coefficient * rate)) rtol = 8eps(T)

                # A centered difference balances roundoff and truncation at this step.
                step = cbrt(eps(T))
                for (t, h, tolerance) in (
                        (-δ, δ / 2, 8eps(T)),
                        (δ, δ / 2, 8eps(T)),
                        (T(-0.6) / abs(rate), step / abs(rate), 8step^2),
                        (T(0.7) / abs(rate), step / abs(rate), 8step^2),
                    )
                    u = rate * t
                    expected = t / (coefficient * expm1(u))
                    weighted && (expected *= exp(u))
                    derivative = (f(t + h, coefficient, rate) - f(t - h, coefficient, rate)) / (2h)
                    @test derivative ≈ expected rtol = tolerance
                end
            end
        end
    end
end

@testset "Removable exponential quotient parameter types" begin
    @variables x a k l
    # ∫₀ᵛ w / expm1(w) dw by Simpson's rule; the weighted integral adds v²/2.
    function reference(v, weighted)
        g(w) = iszero(w) ? one(w) : w / expm1(w)
        n, h = 256, v / 256
        total = sum(i -> (i in (0, n) ? 1 : iseven(i) ? 2 : 4) * g(i * h), 0:n) * h / 3
        return weighted ? total + v^2 / 2 : total
    end

    rates = Any[true, big(2), -big(10)^30]
    for S in (UInt8, UInt16, UInt32, UInt64, UInt128)
        append!(rates, (S(2), typemax(S)))
    end
    for S in (Int8, Int16, Int32, Int64, Int128)
        append!(rates, (S(2), S(-2), typemax(S), typemin(S)))
    end
    append!(
        rates,
        (
            3 // 7, -3 // 7, UInt(3) // UInt(2), typemax(Int) // 1, typemin(Int) // 1,
            1 // typemax(Int), 2.5f0, -2.5f0, 2.5, -2.5, big"2.5", -big"2.5",
        )
    )

    primitives = map((false, true)) do weighted
        numerator = weighted ? x * exp(k * x) : x
        compound = weighted ? x * exp((k + l) * x) : x
        entry_points = map(((), (RuleBasedMethod(),))) do args
            F = integrate(numerator / (a * exp(k * x) - a), x, args...)
            G = integrate(compound / (a * exp((k + l) * x) - a), x, args...)
            return (
                Symbolics.build_function(F, x, a, k; expression = Val(false)),
                Symbolics.build_function(G, x, a, k, l; expression = Val(false)),
            )
        end
        return weighted, entry_points
    end

    function check(f, T, coefficient, rate, weighted)
        for v in (-0.75, 0.75)
            t = T(v / big(rate))
            u = big(rate) * big(t)
            value = reference(u, weighted) / (coefficient * big(rate)^2)
            @test f(t) ≈ value rtol = max(32eps(T), 1.0e-12)

            h = abs(t) * cbrt(eps(T))
            slope = big(t) / (coefficient * expm1(u))
            weighted && (slope *= exp(u))
            @test (f(t + h) - f(t - h)) / ((t + h) - (t - h)) ≈ slope rtol = 8cbrt(eps(T))^2
        end
        return @test iszero(f(zero(T)))
    end

    for (weighted, functions) in primitives, (f, g) in functions, coefficient in (3, -3)
        @testset "weighted=$weighted, coefficient=$coefficient, rate=$(typeof(rate)) $rate" for rate in rates
            moderate = 1 // 1000 < abs(big(rate)) < 1000
            for T in (moderate ? (Float32, Float64, BigFloat) : (Float64, BigFloat))
                check(t -> f(t, coefficient, rate), T, coefficient, rate, weighted)
            end
        end
        @testset "weighted=$weighted, coefficient=$coefficient, rate=$k₀+$l₀" for (k₀, l₀) in (
                (2.5, UInt(3)), (UInt(3), 2.5), (-1.5f0, UInt8(4)), (UInt(2), UInt(3)),
                (Int8(100), Int16(100)),
            )
            for T in (Float32, Float64, BigFloat)
                check(t -> g(t, coefficient, k₀, l₀), T, coefficient, k₀ + l₀, weighted)
            end
        end
    end

    unsigned_coefficient = primitives[1][2][1][1]
    @test unsigned_coefficient(1, UInt(3), UInt(2)) ≈
        unsigned_coefficient(1.0, 3.0, 2.0) rtol = 4eps()

    narrow = (
        (Float16.((8.0e-5, 1.2e-4)), 1.0e-5, 10_000),
        (Float16.((-5, -2)), Float16(1.0e-5), 1),
        (Float32.((2, 5)), 1.0e-40, 1),
    )
    for weighted in (false, true), args in ((), (RuleBasedMethod(),))
        numerator = weighted ? x * exp(k * x) : x
        integrands = (
            numerator / (a * exp(k * x) - a),
            numerator / a / (exp(k * x) - 1),
        )
        for integrand in integrands
            F = integrate(integrand, x, args...)
            f = Symbolics.build_function(F, x, a, k; expression = Val(false))
            @testset "weighted=$weighted, $integrand, $(eltype(points)), a=$coefficient" for
                (points, coefficient, rate) in narrow

                lo, hi = (reference(big(rate) * big(t), weighted) for t in points)
                expected = (hi - lo) / (big(coefficient) * big(rate)^2)
                difference = f(points[2], coefficient, rate) - f(points[1], coefficient, rate)
                @test difference ≈ expected rtol = 1.0e-8
            end
        end
    end
end

@testset "Removable exponential quotients at tiny scales" begin
    @variables x a k
    # With x = s*z and a = s the integral over [-s, s] is ∫₋₁¹ s*z / expm1(2s*z) dz = 1 + O(s).
    for weighted in (false, true), (method, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))
        numerator = weighted ? x * exp(k * x) : x
        F = integrate(numerator / (a * exp(k * x) - a), x, args...)
        f = Symbolics.build_function(F, x, a, k; expression = Val(false))
        @testset "$method, weighted=$weighted, s=$s" for s in (1.0e-150, 1.0e-160, 1.0e-165)
            @test f(s, s, 2) - f(-s, s, 2) ≈ 1 rtol = 4eps()
        end
    end
end

@testset "Literal coefficients keep their promoted ratio" begin
    @variables x
    entry_points = (("default", ()), ("rule-based", (RuleBasedMethod(),)))

    # The ratio 1e-50 is below the Float32 range but ordinary for the Float64 evaluation point.
    @testset "Float32 ratio below the Float32 range, $name" for (name, args) in entry_points
        d, b = 1.0f-20, 1.0f30
        F = integrate(d * x / (b * exp(x) - b), x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false))
        t, h = 0.5, 1.0e-5
        @test (f(t + h) - f(t - h)) / (2h) ≈ Float64(d) / Float64(b) * t / expm1(t) rtol = 1.0e-8
    end

    # The exact value of each literal is used, not a reciprocal rounded to the literal's type.
    @testset "$T literal at zero, $name" for T in (Float16, Float32, Float64), (name, args) in entry_points
        d, b = T(1) / 5, T(1) / 3
        F = integrate(d * x / (b * exp(x) - b), x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false))
        δ = eps() / 8
        @test (f(δ) - f(-δ)) / (2δ) ≈ Float64(d) / Float64(b) rtol = 8eps()
    end

    @testset "Integer literal $(typeof(b)), weighted=$weighted, $name" for b in (3, UInt(3)),
            weighted in (false, true), (name, args) in entry_points

        integrand = (weighted ? x * exp(x) : x) / (b * exp(x) - b)
        F = integrate(integrand, x, args...)
        f = Symbolics.build_function(F, x; expression = Val(false))
        for t in (log(2.0), -0.6)
            h = 1.0e-6
            expected = t / (3 * expm1(t)) * (weighted ? exp(t) : 1)
            @test (f(t + h) - f(t - h)) / (2h) ≈ expected rtol = 1.0e-8
        end
    end
end

@testset "Removable exponential quotient span across the origin" begin
    @variables x a k
    simpson(g, lo, hi, n = 2048) = sum(
        i -> (i in (0, n) ? 1 : iseven(i) ? 2 : 4) * g(lo + i * (hi - lo) / n), 0:n
    ) * (hi - lo) / n / 3
    lo, hi, coefficient, rate = -0.5, 0.75, 3.0, 2.0
    @testset "$method, weighted=$weighted" for (method, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),))),
            weighted in (false, true)

        integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
        F = integrate(integrand, x, args...)
        f = Symbolics.build_function(F, x, a, k; expression = Val(false))
        analytic(t) = t / (coefficient * expm1(rate * t)) * (weighted ? exp(rate * t) : 1)
        @test iszero(f(0.0, coefficient, rate))
        @test f(hi, coefficient, rate) - f(lo, coefficient, rate) ≈ simpson(analytic, lo, hi) rtol = 1.0e-12
    end
end

@testset "Rounded exponential bases" begin
    @variables x
    setprecision(BigFloat, 160) do
        for B in (Float16(ℯ), Float32(ℯ))
            F = integrate(x * B^x / (1 - B^x), x)
            f = Symbolics.build_function(F, x; expression = Val(false))
            t = BigFloat(-20)
            h = BigFloat("1e-16")
            derivative = (f(t + h) - f(t - h)) / (2h)
            reference = t / expm1(-t * log(BigFloat(B)))
            @test derivative ≈ reference rtol = eps(typeof(B))
        end
    end
end

@testset "Shifted and scaled exponential quotients" begin
    @variables x
    cases = (
        (x / (exp(x + 1) - 1), t -> t / expm1(t + 1), (-1.6, 0.7)),
        (x / (exp(2x) - 1), t -> t / expm1(2t), (-0.6, 0.7)),
        (x / (2^x - 1), t -> t / expm1(t * log(2)), (-0.6, 0.7)),
    )
    for (integrand, reference, points) in cases
        F = integrate(integrand, x, RuleBasedMethod())
        f = Symbolics.build_function(F, x; expression = Val(false))
        for t in points
            h = 1.0e-6
            @test isfinite(f(t))
            @test (f(t + h) - f(t - h)) / (2h) ≈ reference(t) atol = 1.0e-8
        end
    end
end

@testset "Factored exponential coefficients" begin
    @variables x
    for (integrand, sign) in ((x / (2exp(x) - 1), 1), (x / (1 - 2exp(x)), -1))
        for integrate_case in ((f, x) -> integrate(f, x), (f, x) -> integrate(f, x, RuleBasedMethod()))
            F = integrate_case(integrand, x)
            f = Symbolics.build_function(F, x; expression = Val(false))
            for t in (-1.2, 0.7)
                h = 1.0e-6
                @test isfinite(f(t))
                @test (f(t + h) - f(t - h)) / (2h) ≈ sign * t / expm1(t + log(2)) atol = 1.0e-8
            end
        end
    end
end

@testset "Exponential quotient with symbolic coefficient" begin
    @variables x a
    F = integrate(x / (a - a * exp(x)), x, RuleBasedMethod())
    f = Symbolics.build_function(F, x, a; expression = Val(false))
    t, coefficient, h = -0.8, 3, 1.0e-6
    @test (f(t + h, coefficient) - f(t - h, coefficient)) / (2h) ≈ -t / (coefficient * expm1(t)) atol = 1.0e-8
end

@testset "Scaled exponential quotients with opposite coefficients" begin
    @variables x a
    coefficient = 3
    cases = (
        ("symbolic", x / (a - a * exp(2x)), coefficient),
        ("literal", x / (1 - exp(2x)), 1),
    )
    for (name, integrand, scale) in cases
        for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
            @testset "$name, $method" begin
                F = integrate(integrand, x, args...)
                f = Symbolics.build_function(F, x, a; expression = Val(false))
                h = 1.0e-6
                for t in (0.6, -0.6)
                    @test isfinite(f(t, coefficient))
                    derivative = (f(t + h, coefficient) - f(t - h, coefficient)) / (2h)
                    @test derivative ≈ -t / (scale * expm1(2t)) atol = 1.0e-8
                end
            end
        end
    end
end

@testset "Exponential quotients with symbolic real exponents" begin
    @variables x a k p
    h = 1.0e-6
    for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
        @testset "Symbolic rate, $method" begin
            F = integrate(x / (a - a * exp(k * x)), x, args...)
            f = Symbolics.build_function(F, x, a, k; expression = Val(false))
            coefficient = 3
            for rate in (2, -2), t in (0.6, -0.6)
                @test isfinite(f(t, coefficient, rate))
                derivative = (f(t + h, coefficient, rate) - f(t - h, coefficient, rate)) / (2h)
                @test derivative ≈ -t / (coefficient * expm1(rate * t)) atol = 1.0e-8
            end
        end
        @testset "Symbolic shift, $method" begin
            F = integrate(x / (exp(x + p) - 1), x, args...)
            f = Symbolics.build_function(F, x, p; expression = Val(false))
            shift = 1
            for t in (-1.6, 0.7)
                @test isfinite(f(t, shift))
                derivative = (f(t + h, shift) - f(t - h, shift)) / (2h)
                @test derivative ≈ t / expm1(t + shift) atol = 1.0e-8
            end
        end
    end
end

@testset "Exponential quotients with unequal coefficients" begin
    @variables x a k
    coefficient, rate, h = 3, 2, 1.0e-6
    cases = (
        ("scaled", x / (a - 2a * exp(k * x)), coefficient),
        ("normalized", x / (1 - 2exp(k * x)), 1),
    )
    for (name, integrand, scale) in cases
        for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
            @testset "$name, $method" begin
                F = integrate(integrand, x, args...)
                f = Symbolics.build_function(F, x, a, k; expression = Val(false))
                for t in (-0.6, 0.65)
                    @test isfinite(f(t, coefficient, rate))
                    derivative = (f(t + h, coefficient, rate) - f(t - h, coefficient, rate)) / (2h)
                    @test derivative ≈ t / (scale * (1 - 2exp(rate * t))) atol = 1.0e-8
                end
            end
        end
    end
end

@testset "Same-sign exponential quotients with exact coefficients" begin
    @variables x
    large = big(10)^20
    cases = (
        ("Rational{BigInt}", big(1) // large, 1),
        ("BigInt", 1, large),
    )
    left, right = -0.6, 0.65
    panels = 512
    step = (right - left) / panels
    for (name, a, b) in cases
        integrand = x * exp(x) / (a + b * exp(x))
        numeric(t) = t / (a * exp(-t) + b)
        inner = sum((isodd(i) ? 4 : 2) * numeric(left + i * step) for i in 1:(panels - 1))
        expected = step / 3 * (numeric(left) + inner + numeric(right))
        for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
            @testset "$name, $method" begin
                F = integrate(integrand, x, args...)
                f = Symbolics.build_function(F, x; expression = Val(false))
                lower, upper = f(left), f(right)
                @test isfinite(lower)
                @test isfinite(upper)
                @test upper - lower ≈ expected rtol = 1.0e-8
            end
        end
    end
end

@testset "Exponential quotients with a quadratic numerator" begin
    @variables x a b c k p
    entry_points = (("default", ()), ("rule-based", (RuleBasedMethod(),)))
    primitive(integrand, args, vars...) = begin
        F = integrate(integrand, x, args...)
        @test !SymbolicIntegration.contains_int(F)
        Symbolics.build_function(F, x, vars...; expression = Val(false))
    end

    @testset "Result composes with other expressions, $method" for (method, args) in entry_points
        F = integrate(x^2 / (2exp(x) - 1), x, args...)
        @test F isa Num
        @test SymbolicUtils.symtype(Symbolics.unwrap(F)) === Real
        G = Symbolics.build_function(F + x, x; expression = Val(false))
        @test G(1.0) - 1 == Symbolics.build_function(F, x; expression = Val(false))(1.0)
        # No derivative rule is registered; this must not be mistaken for an array expression.
        @test Symbolics.derivative(F, x) isa Num
    end

    cases = (
        ("issue", x^2 / (2exp(x) - 1), t -> t^2 / (2exp(t) - 1)),
        ("negated", x^2 / (1 - 2exp(x)), t -> t^2 / (1 - 2exp(t))),
        ("weighted", x^2 * exp(x) / (2exp(x) - 1), t -> t^2 * exp(t) / (2exp(t) - 1)),
        ("shifted and scaled", (1 + 2x)^2 / (3 - 5exp(1 - 2x)), t -> (1 + 2t)^2 / (3 - 5exp(1 - 2t))),
        ("base 2", x^2 / (3 * 2^x - 1), t -> t^2 / (3 * 2^t - 1)),
    )
    @testset "$name, $method" for (name, integrand, reference) in cases, (method, args) in entry_points
        f = primitive(integrand, args)
        for t in (-2.0, 1.0)
            h = 1.0e-6
            @test isfinite(f(t))
            @test (f(t + h) - f(t - h)) / (2h) ≈ reference(t) atol = 1.0e-8
            setprecision(BigFloat, 256) do
                s, δ = big(t), big"1e-25"
                @test (f(s + δ) - f(s - δ)) / (2δ) ≈ reference(s) rtol = 1.0e-40
            end
        end
    end

    @testset "Symbolic coefficients and rate, $method" for (method, args) in entry_points
        f = primitive((1 // 2 + x)^2 / (a - 2a * exp(k * x + p)), args, a, k, p)
        shifted = primitive((c + x)^2 / (1 - 2exp(k * x + p)), args, c, k, p)
        g = primitive(x^2 * exp(k * x) / (a - a * exp(k * x)), args, a, k)
        for rate in (2, -2, Int8(100)), t in (-2.0, 1.0)
            h = 1.0e-6 / abs(rate)
            s = t / abs(rate)
            slope(F) = (F(s + h) - F(s - h)) / (2h)
            @test slope(u -> f(u, 3, rate, 0.25)) ≈
                (0.5 + s)^2 / (3 - 6exp(rate * s + 0.25)) rtol = 1.0e-7
            @test slope(u -> shifted(u, 1.5, rate, 0.25)) ≈
                (1.5 + s)^2 / (1 - 2exp(rate * s + 0.25)) rtol = 1.0e-7
            @test slope(u -> g(u, 3, rate)) ≈ s^2 * exp(rate * s) / (3 - 3exp(rate * s)) rtol = 1.0e-7
        end
    end

    simpson(g, lo, hi, n = 4096) = sum(
        i -> (i in (0, n) ? 1 : iseven(i) ? 2 : 4) * g(lo + i * (hi - lo) / n), 0:n
    ) * (hi - lo) / n / 3
    ζ3 = 1.2020569031595942854  # OEIS A002117

    @testset "Removable singularity at zero, $method" for (method, args) in entry_points
        f = primitive(x^2 / (exp(x) - 1), args)
        integrand(t) = iszero(t) ? zero(t) : t^2 / expm1(t)
        @test isfinite(f(0.0))
        @test f(0.75) - f(-0.5) ≈ simpson(integrand, -0.5, 0.75) rtol = 1.0e-12
        # ∫₀^∞ x² / (eˣ - 1) dx = 2ζ(3)
        @test f(800.0) - f(0.0) ≈ 2ζ3 rtol = 8eps()
    end

    @testset "Large arguments, $method" for (method, args) in entry_points
        f = primitive(x^2 / (2exp(x) - 1), args)
        g = primitive(x^2 * exp(x) / (2exp(x) - 1), args)
        # ∫₀^∞ x² / (2eˣ - 1) dx = 2Li₃(1/2) = 2Σ 2⁻ʲ/j³. The pole at -log(2) is left of the interval.
        @test f(800.0) - f(0.0) ≈ 2 * sum(j -> 0.5^j / j^3, 60:-1:1) rtol = 8eps()
        @test f(40.0) - f(1.0) ≈ simpson(t -> t^2 / (2exp(t) - 1), 1.0, 40.0) rtol = 1.0e-9
        for t in (710.0, 1.0e4, 1.0e200)
            @test isfinite(f(t))
            @test f(t) == f(800.0)
        end
        # Far right the weighted integrand is x²/2, far left the unweighted one is -x².
        @test g(800.0) - g(710.0) ≈ (800.0^3 - 710.0^3) / 6 rtol = 1.0e-12
        @test f(-710.0) - f(-800.0) ≈ -(800.0^3 - 710.0^3) / 3 rtol = 1.0e-12
        @test iszero(g(-800.0))
    end
end

@testset "Common constant denominator factoring" begin
    @variables x a b k
    ux = Symbolics.unwrap(x)
    for (expr, expected_factor, expected_reduced) in (
            (x / (a - a * exp(x)), 1 / a, x / (1 - exp(x))),
            (x / (a - 2a * exp(k * x)), 1 / a, x / (1 - 2exp(k * x))),
            (x / (a^2 - 2a^2 * exp(k * x)), 1 / a^2, x / (1 - 2exp(k * x))),
            (x / (a * b - 2a * b * exp(k * x)), 1 / (a * b), x / (1 - 2exp(k * x))),
            (x / (a * b * (1 - 2exp(k * x))), 1 / (a * b), x / (1 - 2exp(k * x))),
            (1 / (a * x * (1 - exp(x))), 1 / a, 1 / (x * (1 - exp(x)))),
        )
        res = SymbolicIntegration.factor_constant_denominator(
            SymbolicIntegration.∫(Symbolics.unwrap(expr), ux)
        )
        @test res !== nothing
        factor, reduced = res
        @test isequal(factor, Symbolics.unwrap(expected_factor))
        @test isequal(reduced, SymbolicIntegration.∫(Symbolics.unwrap(expected_reduced), ux))
    end

    for expr in (x / (x - x * exp(x)), x / (2 - 4 * exp(x)), x / (a + b * exp(x)))
        @test SymbolicIntegration.factor_constant_denominator(
            SymbolicIntegration.∫(Symbolics.unwrap(expr), ux)
        ) === nothing
    end

    h = 1.0e-6
    coeff_a, coeff_b, rate = 3, 5, 2
    for (name, integrand, reference) in (
            ("product", x / (a * b - 2a * b * exp(k * x)), (t, ca, cb, r) -> t / (ca * cb * (1 - 2exp(r * t)))),
            ("power", x / (a^2 - 2a^2 * exp(k * x)), (t, ca, cb, r) -> t / (ca^2 * (1 - 2exp(r * t)))),
        )
        for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
            @testset "$name, $method" begin
                F = integrate(integrand, x, args...)
                f = Symbolics.build_function(F, x, a, b, k; expression = Val(false))
                for t in (-0.6, 0.65)
                    @test isfinite(f(t, coeff_a, coeff_b, rate))
                    derivative = (f(t + h, coeff_a, coeff_b, rate) - f(t - h, coeff_a, coeff_b, rate)) / (2h)
                    @test derivative ≈ reference(t, coeff_a, coeff_b, rate) atol = 1.0e-8
                end
            end
        end
    end
end

@testset "Powered exponential quotients" begin
    @variables x a k
    h = 1.0e-6
    cases = (
        ("exp(x)^2 - 1", x / (exp(x)^2 - 1), t -> t / expm1(2t), (-0.3, 0.3, 0.7)),
        ("1 - exp(x)^2", x / (1 - exp(x)^2), t -> -t / expm1(2t), (-0.3, 0.3, 0.7)),
        ("x * exp(x)^2 / (exp(x)^2 - 1)", x * exp(x)^2 / (exp(x)^2 - 1), t -> t * exp(2t) / expm1(2t), (-0.3, 0.3, 0.7)),
        ("(2^x)^2 - 1", x / ((2^x)^2 - 1), t -> t / expm1(2t * log(2)), (-0.6, 0.3)),
        ("(Float64(ℯ)^x)^2 - 1", x / ((Float64(ℯ)^x)^2 - 1), t -> t / expm1(2t * log(Float64(ℯ))), (-0.6, 0.3)),
        ("exp(x)^3 - 1", x / (exp(x)^3 - 1), t -> t / expm1(3t), (-0.6, 0.3)),
        ("2exp(x)^2 - 1", x / (2exp(x)^2 - 1), t -> t / expm1(2t + log(2)), (-1.2, 0.3)),
        ("exp(x)^(-2) - 1", x / (exp(x)^(-2) - 1), t -> t / expm1(-2t), (-0.3, 0.6)),
        ("exp(x)^(1 // 2) - 1", x / (exp(x)^(1 // 2) - 1), t -> t / expm1(t / 2), (-0.6, 0.3)),
    )
    for (name, integrand, reference, points) in cases
        for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
            @testset "$name, $method" begin
                F = integrate(integrand, x, args...)
                f = Symbolics.build_function(F, x; expression = Val(false))
                for t in points
                    @test isfinite(f(t))
                    @test (f(t + h) - f(t - h)) / (2h) ≈ reference(t) atol = 1.0e-8
                end
            end
        end
    end

    for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
        @testset "Symbolic outer power, $method" begin
            F = integrate(x / (exp(x)^k - 1), x, args...)
            f = Symbolics.build_function(F, x, k; expression = Val(false))
            for rate in (2, -2, 3), t in (-0.6, 0.3)
                @test isfinite(f(t, rate))
                @test (f(t + h, rate) - f(t - h, rate)) / (2h) ≈ t / expm1(rate * t) atol = 1.0e-8
            end

            F_scaled = integrate(x / (a - a * exp(x)^k), x, args...)
            f_scaled = Symbolics.build_function(F_scaled, x, a, k; expression = Val(false))
            coefficient = 3
            for rate in (2, -2, 3), t in (-0.6, 0.3)
                @test isfinite(f_scaled(t, coefficient, rate))
                @test (f_scaled(t + h, coefficient, rate) - f_scaled(t - h, coefficient, rate)) / (2h) ≈
                    -t / (coefficient * expm1(rate * t)) atol = 1.0e-8
            end
        end

        @testset "Same-sign powered quotient guard, $method" begin
            F_same = integrate(x / (exp(x)^2 + 1), x, args...)
            @test !occursin("abs", string(F_same))
            f_same = Symbolics.build_function(F_same, x; expression = Val(false))
            for t in (-0.6, 0.3)
                @test isfinite(f_same(t))
                @test (f_same(t + h) - f_same(t - h)) / (2h) ≈ t / (exp(2t) + 1) atol = 1.0e-8
            end
        end
    end

    @testset "Complex outer power guard" begin
        z = Symbolics.variable(:z; T = Complex{Real})
        integrand = Symbolics.Num(SymbolicUtils.unwrap(x) / (1 - SymbolicUtils.unwrap(exp(x))^SymbolicUtils.unwrap(z)))
        F_complex = integrate(integrand, x, RuleBasedMethod())
        @test !SymbolicIntegration.contains_int(F_complex)
        @test !occursin("abs", string(F_complex))
    end
end

@testset "Exponential quotients with independent symbolic coefficients" begin
    @variables x a b c d k
    h = 1.0e-6

    @testset "x / (a + b * exp(k * x))" begin
        points = (
            (0.8, 3, -2, 2),
            (-0.8, 3, -2, 2),
            (0.8, 3, 2, 2),
            (0.8, -3, -2, 2),
            (-0.8, -3, 2, -2),
        )
        for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
            @testset "$method" begin
                F = integrate(x / (a + b * exp(k * x)), x, args...)
                @test !SymbolicIntegration.contains_int(F)
                f = Symbolics.build_function(F, x, a, b, k; expression = Val(false))
                for (t, av, bv, kv) in points
                    @test isfinite(f(t, av, bv, kv))
                    derivative = (f(t + h, av, bv, kv) - f(t - h, av, bv, kv)) / (2h)
                    @test derivative ≈ t / (av + bv * exp(kv * t)) atol = 1.0e-8
                end
            end
        end
    end

    @testset "Related symbolic exponential quotient variants" begin
        t, av, bv, cv, dv, kv = 0.8, 3, -2, 1.5, -2.0, 2
        variants = (
            ("direct 2_2_1", x * exp(k * x) / (a + b * exp(k * x)), (x, a, b, k), (t, av, bv, kv), t * exp(kv * t) / (av + bv * exp(kv * t))),
            ("affine numerator", (c + d * x) / (a + b * exp(k * x)), (x, a, b, c, d, k), (t, av, bv, cv, dv, kv), (cv + dv * t) / (av + bv * exp(kv * t))),
            ("shifted exponent", x / (a + b * exp(c + k * x)), (x, a, b, c, k), (t, av, bv, cv, kv), t / (av + bv * exp(cv + kv * t))),
            ("base 2 exponent", x / (a + b * 2^(k * x)), (x, a, b, k), (t, av, bv, kv), t / (av + bv * 2^(kv * t))),
            ("quotient coefficient", x / (a + (b / c) * exp(k * x)), (x, a, b, c, k), (t, av, bv, cv, kv), t / (av + (bv / cv) * exp(kv * t))),
        )
        for (name, integrand, vars, vals, expected) in variants
            @testset "$name" begin
                F = integrate(integrand, x, RuleBasedMethod())
                @test !SymbolicIntegration.contains_int(F)
                f = Symbolics.build_function(F, vars...; expression = Val(false))
                @test isfinite(f(vals...))
                val_plus = f(vals[1] + h, vals[2:end]...)
                val_minus = f(vals[1] - h, vals[2:end]...)
                @test (val_plus - val_minus) / (2h) ≈ expected atol = 1.0e-8
            end
        end
    end

    @testset "Non-real parameter keeps complex logarithm" begin
        @variables z_sym::Number
        idx = findfirst(==("2_2_1"), SymbolicIntegration.IDENTIFIERS)
        rule = SymbolicIntegration.RULES[idx]
        integrand = Symbolics.unwrap(x * exp(k * x) / (Symbolics.Num(z_sym) + b * exp(k * x)))
        result = SymbolicIntegration.rule3(rule, integrand, Symbolics.unwrap(x))
        @test result !== nothing
        @test !SymbolicIntegration.contains_op(abs, result)

        F_same_sign = integrate(x * exp(k * x) / (a + 2a * exp(k * x)), x, RuleBasedMethod())
        @test !SymbolicIntegration.contains_int(F_same_sign)
        @test !SymbolicIntegration.contains_op(abs, F_same_sign)
    end

    @testset "Opposite runtime specialization at removable singularity" begin
        δ = eps(Float64) / 16
        for (label, integrand, weighted) in (
                ("unweighted", x / (a + b * exp(k * x)), false),
                ("weighted", x * exp(k * x) / (a + b * exp(k * x)), true),
            )
            for (method, args) in (("rule-based", (RuleBasedMethod(),)), ("default", ()))
                @testset "$label, $method" begin
                    F = integrate(integrand, x, args...)
                    @test !SymbolicIntegration.contains_int(F)
                    f = Symbolics.build_function(F, x, a, b, k; expression = Val(false))

                    left, right = f(-δ, 3, -3, 2), f(δ, 3, -3, 2)
                    @test isfinite(f(0.0, 3, -3, 2))
                    @test isfinite(left)
                    @test isfinite(right)
                    @test (right - left) / (2δ) ≈ -1 / 6 rtol = 8eps(Float64)

                    t = 0.8
                    expected = (weighted ? t * exp(2t) : t) / (3 - 2exp(2t))
                    @test isfinite(f(t, 3, -2, 2))
                    @test (f(t + h, 3, -2, 2) - f(t - h, 3, -2, 2)) / (2h) ≈ expected atol = 1.0e-8
                end
            end
        end
    end
end

@testset "Number-typed exponential quotient coefficients" begin
    @variables x b k
    @variables coefficient::Number
    exponential = exp(k * x)
    denominator = Symbolics.Num(coefficient) + b * exponential

    for integrand in (x / denominator, x * exponential / denominator)
        @test SymbolicIntegration.contains_int(integrate(integrand, x))
        @test SymbolicIntegration.contains_int(integrate(integrand, x, RuleBasedMethod()))
    end
end
