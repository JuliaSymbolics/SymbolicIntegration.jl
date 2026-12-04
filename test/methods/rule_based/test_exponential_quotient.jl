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
