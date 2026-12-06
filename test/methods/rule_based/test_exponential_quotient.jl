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
