using Test
using SymbolicIntegration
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

@testset "Antiderivatives of removable exponential quotients differentiate symbolically" begin
    @variables x a k
    cases = (
        ("positive", x / (exp(x) - 1), 1, 1, false),
        ("negative", x / (1 - exp(x)), -1, 1, false),
        ("weighted", x * exp(x) / (exp(x) - 1), 1, 1, true),
        ("symbolic coefficient and rate", x / (a * exp(k * x) - a), -3, -2, false),
        ("weighted symbolic coefficient and rate", x * exp(k * x) / (a * exp(k * x) - a), 3, -2, true),
        ("large symbolic rate", x / (a * exp(k * x) - a), 3, 10^10, false),
    )
    @testset "$name, $method" for (name, integrand, coefficient, rate, weighted) in cases,
            (method, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))

        F = integrate(integrand, x, args...)
        slope = Symbolics.build_function(Symbolics.derivative(F, x), x, a, k; expression = Val(false))
        t = log(2.0) / rate
        expected = t / (coefficient * expm1(rate * t)) * (weighted ? exp(rate * t) : 1)
        @test slope(t, coefficient, rate) ≈ expected rtol = 8eps()
        @test slope(0.0, coefficient, rate) ≈ inv(coefficient * rate) rtol = 8eps()
        @test slope(1.0e-300 / rate, coefficient, rate) ≈ inv(coefficient * rate) rtol = 8eps()
    end
end

@testset "Symbolic slope in the decaying tail" begin
    @variables x a k
    cases = (
        ("weighted", x * exp(k * x) / (a * exp(k * x) - a), -710, (t, r, c) -> t * exp(r * t) / (c * expm1(r * t))),
        ("unweighted", x / (a * exp(k * x) - a), 710, (t, r, c) -> t / (c * expm1(r * t))),
    )
    @testset "$name, $method" for (name, integrand, point, analytic) in cases,
            (method, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))

        F = integrate(integrand, x, args...)
        slope = Symbolics.build_function(Symbolics.derivative(F, x), x, a, k; expression = Val(false))
        reference = Float64(analytic(big(point), big(1), big(3)))
        @test !iszero(reference)
        @test slope(Float64(point), 3.0, 1.0) ≈ reference rtol = 1.0e-12
    end
end

@testset "Parameter derivatives of removable exponential quotient antiderivatives" begin
    @variables x a k d
    simpson(g, lo, hi, n = 2048) = sum(
        i -> (i in (0, n) ? 1 : iseven(i) ? 2 : 4) * g(lo + i * (hi - lo) / n), 0:n
    ) * (hi - lo) / n / 3
    lo, hi = 0.3, 0.9
    cases = (
        ("coefficient", false, a, (x, a, k) -> -x / (a^2 * expm1(k * x))),
        ("coefficient, weighted", true, a, (x, a, k) -> -x * exp(k * x) / (a^2 * expm1(k * x))),
        ("rate", false, k, (x, a, k) -> -x^2 * exp(k * x) / (a * expm1(k * x)^2)),
        ("rate, weighted", true, k, (x, a, k) -> -x^2 * exp(k * x) / (a * expm1(k * x)^2)),
    )
    @testset "$name, $method" for (name, weighted, parameter, partial) in cases,
            (method, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))

        integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
        F = integrate(integrand, x, args...)
        dF = Symbolics.build_function(Symbolics.derivative(F, parameter), x, a, k; expression = Val(false))
        for (a₀, k₀) in ((3.0, 1.0), (3.0, 2.0), (-1.5, -2.0))
            expected = simpson(t -> partial(t, a₀, k₀), lo, hi)
            got = dF(hi, a₀, k₀) - dF(lo, a₀, k₀)
            @test got isa AbstractFloat && isapprox(got, expected; rtol = 1.0e-10)
        end
    end

    @testset "rate in the saturated tail, weighted=$weighted, $method" for (weighted, points) in ((true, (1.0e8, 1.0e9)), (false, (-1.0e8, -1.0e9))),
            (method, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))

        integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
        F = integrate(integrand, x, args...)
        dF = Symbolics.build_function(Symbolics.derivative(F, k), x, a, k; expression = Val(false))
        for point in points
            @test dF(point, 3.0, 1.0) ≈ (weighted ? -1 : 1) * π^2 / 9 rtol = 1.0e-10
        end
    end

    @testset "numerator coefficient, $method" for (method, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))
        F = integrate(d * x / (a * exp(x) - a), x, args...)
        dF = Symbolics.build_function(Symbolics.derivative(F, d), x, a, d; expression = Val(false))
        expected = simpson(t -> t / (3.0 * expm1(t)), lo, hi)
        got = dF(hi, 3.0, 1.5) - dF(lo, 3.0, 1.5)
        @test got isa AbstractFloat && isapprox(got, expected; rtol = 1.0e-10)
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
