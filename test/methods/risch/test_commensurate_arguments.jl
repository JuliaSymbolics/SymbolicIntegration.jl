using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Commensurate arguments" begin
    @variables x
    cases = [
        (cos(x) * tan(x), [-2.0, -1.0, 0.5, 2.0]),
        (exp(x) / (1 + exp(2x)), [-2.0, -0.5, 0.5, 2.0]),
        (exp(x) / (1 + exp(-2x)), [-2.0, -0.5, 0.5, 2.0]),
        (exp(x / 2) / (1 + exp(x)), [-2.0, -0.5, 0.5, 2.0]),
        (cos(x) * tan(-x / 2), [-2.0, -0.5, 0.5, 2.0]),
    ]
    for (integrand, points) in cases
        @testset "$integrand" begin
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            @test !occursin('∫', string(result))
            residual = Symbolics.derivative(result, x) - integrand
            f = Symbolics.build_function(residual, x; expression = Val(false))
            for point in points
                @test isapprox(Float64(f(point)), 0.0; atol = 1.0e-10)
            end
        end
    end
end

@testset "[Risch] Harmonic regressions" begin
    @variables x
    for n in (2, big(2))
        @testset "Tangent multiple $(typeof(n))" begin
            integrand = tan(x) + tan(n * x)
            result = integrate(integrand, x, RischMethod())
            @test !SymbolicIntegration.contains_int(result)
            eval_at = Symbolics.build_function(result, x; expression = Val(false))
            reference(z) = -log(abs(cos(z))) - log(abs(cos(2z))) / 2
            for (a, b) in ((0.0, 0.2), (0.9, 1.1), (-1.2, -0.9))
                values = eval_at.((a, b))
                @test all(value -> value isa Real && isfinite(value), values)
                @test values[2] - values[1] ≈ reference(b) - reference(a) atol = 1.0e-10
            end
        end
    end

    large_tangent = tan(x) + tan(67x)
    @test isequal(integrate(large_tangent, x, RischMethod()), SymbolicIntegration.∫(large_tangent, x))
    @test_throws SymbolicIntegration.NotImplementedError integrate(large_tangent, x, RischMethod(catch_errors = false))

    automatic = cos(x) * tan(big(2) * x)
    result = integrate(automatic, x)
    if SymbolicIntegration.contains_int(result)
        @test isequal(result, SymbolicIntegration.∫(automatic, x))
    else
        f = Symbolics.build_function(result, x; expression = Val(false))
        for point in (-1.1, 0.0, 1.1)
            @test isfinite(f(point))
            @test (f(point + 1.0e-5) - f(point - 1.0e-5)) / 2.0e-5 ≈ cos(point) * tan(2point) atol = 1.0e-8
        end
    end

    exponential = exp(2x) / ((1 + exp(3x)) * (1 + exp(-5x)))
    @test isequal(integrate(exponential, x, RischMethod()), SymbolicIntegration.∫(exponential, x))
end

@testset "[Risch] Real harmonic antiderivatives" begin
    @variables x
    cases = (
        (sin, z -> -cos(z), (-2.2, -0.2, pi, 4.1)),
        (cos, sin, (-2.2, -0.2, pi, 4.1)),
        (tan, z -> -log(abs(cos(z))), (-0.9, 0.0, 0.9, 2.2)),
        (cot, z -> log(abs(sin(z))), (-2.2, -0.9, 0.2, 2.2)),
        (sec, z -> log(abs(sec(z) + tan(z))), (-0.9, 0.2, 0.9, pi)),
        (csc, z -> log(abs(tan(z / 2))), (-2.2, -0.9, 0.2, 2.2)),
        (sinh, cosh, (-200.0, -0.9, 0.2, 200.0)),
        (cosh, sinh, (-200.0, -0.9, 0.2, 200.0)),
        (tanh, z -> log(cosh(z)), (-200.0, -0.9, 0.2, 200.0)),
        (coth, z -> log(abs(sinh(z))), (-200.0, -0.9, 0.2, 200.0)),
        (sech, z -> atan(sinh(z)), (-2.2, -0.9, 0.2, 2.2)),
        (csch, z -> log(abs(tanh(z / 2))), (-200.0, -0.9, 0.2, 200.0)),
        (exp, exp, (-200.0, -0.9, 0.2, 200.0)),
    )
    integer_types = (Int8, Int16, Int32, Int64, Int128, UInt8, UInt16, UInt32, UInt64, UInt128, BigInt)
    for (f, antiderivative, points) in cases
        @testset "$f" begin
            for T in (Bool, integer_types...)
                m, n = T(1), T === Bool ? 2 : T(2)
                integrand = f(m * x) + f(n * x)
                result = integrate(integrand, x, RischMethod())
                @test !SymbolicIntegration.contains_int(result)
                eval_at = Symbolics.build_function(result, x; expression = Val(false))
                reference(z) = antiderivative(z) + antiderivative(2z) / 2
                for point in points
                    a, b = point - 0.015, point + 0.015
                    values = eval_at.((a, point, b))
                    @test all(value -> value isa Real && isfinite(value), values)
                    @test values[3] - values[1] ≈ reference(b) - reference(a) rtol = 1.0e-10 atol = 1.0e-10
                end
            end
            for n in (map(T -> T(67), integer_types)..., typemin(Int), typemin(Int128), typemax(UInt128), big(2)^128)
                integrand = f(x) + f(n * x)
                @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(integrand, x))
            end
        end
    end
end
@testset "[Risch] Stable harmonic primitive differences" begin
    @variables x
    scale = 10^18
    tiny = (1.0e-9, 2.0e-9)
    tiny_linear = (1.0e-18, 2.0e-18)
    wide_scale = big(10)^350
    cases = (
        (
            "exponential logarithm", scale * (exp(x) + 2exp(2x)) / (1 + exp(x) + exp(2x)),
            t -> scale * log1p(exp(t) + exp(2t)), ((-41.0, -40.0), tiny_linear, (39.0, 40.0)),
        ),
        (
            "exponential logarithm beyond the Float64 exponential range",
            wide_scale * (exp(x) + 2exp(2x)) / (1 + exp(x) + exp(2x)),
            t -> wide_scale * log1p(exp(t) + exp(2t)), ((-806.0, -805.0), (0.0, 0.2), (39.0, 40.0)),
        ),
        (
            "cancelling exponential logarithms",
            big(scale)^2 * exp(2x) * (2 + exp(x)) / ((1 + exp(x)) * (1 + exp(x) + exp(2x))),
            t -> big(scale)^2 * log1p(exp(2t) / (1 + exp(t))), ((-41.0, -40.0), (0.0, 0.2), (39.0, 40.0)),
        ),
        (
            "signed exponential logarithm", (exp(x) + 2exp(2x)) / (-2 + exp(x) + exp(2x)),
            t -> log(abs(expm1(t) + expm1(2t))), ((-41.0, -40.0), tiny, (39.0, 40.0)),
        ),
        (
            "negative exponential harmonic", -scale * (exp(-x) + 32exp(-32x)) / (1 + exp(-x) + exp(-32x)),
            t -> scale * log1p(exp(-t) + exp(-32t)), ((-40.0, -39.0), (0.0, 0.2), (40.0, 41.0)),
        ),
        (
            "exponential powers", scale * (32exp(32x) - exp(x)),
            t -> scale * (exp(32t) - exp(t)), ((-41.0, -40.0), tiny_linear, (19.0, 20.0)),
        ),
        (
            "hyperbolic logarithms in the tails",
            scale * (coth(x) - tanh(x) + 2coth(2x) - 2tanh(2x)),
            t -> scale * (log(abs(tanh(t))) + log(abs(tanh(2t)))),
            ((-22.0, -21.0), (0.2, 0.3), (21.0, 22.0)),
        ),
        (
            "hyperbolic logarithms at the origin", scale * (tanh(x) + tanh(2x)),
            t -> scale * (log(cosh(t)) + log(cosh(2t)) / 2),
            ((-41.0, -40.0), tiny, (40.0, 41.0)),
        ),
        (
            "trigonometric logarithms", scale * (tan(x) + tan(2x)),
            t -> -scale * (log(abs(cos(t))) + log(abs(cos(2t))) / 2),
            ((-40.0, -39.99), tiny, (39.99, 40.0)),
        ),
        (
            "cancelling trigonometric logarithms", big(scale)^2 * (tan(x) - tan(2x) / 2),
            t -> big(scale)^2 * (-log(abs(cos(t))) + log(abs(cos(2t))) / 4),
            ((-40.0, -39.99), tiny, (39.99, 40.0)),
        ),
        (
            "hyperbolic powers", scale * (cosh(x) - cosh(2x)),
            t -> scale * (sinh(t) - sinh(2t) / 2),
            ((-41.0, -40.0), (1.0e-6, 2.0e-6), (40.0, 41.0)),
        ),
        (
            "trigonometric powers", scale * (sin(x) + sin(-2x)),
            t -> scale * (cos(2t) / 2 - cos(t)),
            ((-40.0, -39.99), tiny, (39.99, 40.0)),
        ),
        (
            "large trigonometric harmonic", cos(x) + cos(32x),
            t -> sin(t) + sin(32t) / 32, ((-40.0, -39.99), (1.55, 1.57), (39.99, 40.0)),
        ),
        (
            "exponential arctangent", exp(x) / (1 + exp(2x)),
            t -> atan(exp(t)), ((-41.0, -40.0), tiny_linear, (40.0, 41.0)),
        ),
        (
            "hyperbolic arctangents", sech(x) + sech(-2x),
            t -> 2atan(exp(t)) + atan(exp(2t)), ((-41.0, -40.0), tiny_linear, (40.0, 41.0)),
        ),
    )
    for (label, integrand, reference, windows) in cases
        @testset "$label" begin
            result = integrate(integrand, x, RischMethod())
            @test !SymbolicIntegration.contains_int(result)
            if !SymbolicIntegration.contains_int(result)
                at = Symbolics.build_function(result, x; expression = Val(false))
                for T in (Float64, BigFloat), (lo, hi) in windows
                    a, b = T(lo), T(hi)
                    expected = setprecision(BigFloat, 512) do
                        reference(BigFloat(b)) - reference(BigFloat(a))
                    end
                    actual = at(b) - at(a)
                    @test isfinite(actual)
                    @test isapprox(actual, expected; rtol = T === Float64 ? 2.0e-10 : big"1e-55")
                end
            end
        end
    end
end

@testset "[Risch] Harmonic primitive fallback on plateaus" begin
    @variables x
    scale = 10^18
    for integrand in (
            scale * exp(x) / (1 + exp(2x)),
            scale * exp(x) / (1 + 2exp(x) + exp(2x)),
            scale * exp(x) / (1 + 3exp(x) + 2exp(2x)),
        )
        @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(integrand, x))
        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, RischMethod(catch_errors = false))
    end
end
