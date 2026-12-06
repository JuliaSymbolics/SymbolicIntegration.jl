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
        @test !occursin("abs", string(F_complex))
    end
end
