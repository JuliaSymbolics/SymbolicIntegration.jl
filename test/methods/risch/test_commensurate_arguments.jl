using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Commensurate arguments" begin
    @variables x
    intervals = ((-2.0, -1.8), (-0.5, 0.5), (0.2, 0.3), (1.8, 2.0))
    cases = (
        (cos(x) * tan(x), t -> -cos(t)),
        (exp(x) / (1 + exp(2x)), t -> atan(exp(t))),
        (exp(x) / (1 + exp(-2x)), t -> exp(t) - atan(exp(t))),
        (exp(x / 2) / (1 + exp(x)), t -> 2atan(exp(t / 2))),
        (cos(x) * tan(-x / 2), t -> cos(t) - 2log(abs(cos(t / 2)))),
        (cos(x) + cos(32x), t -> sin(t) + sin(32t) / 32),
    )
    for (integrand, reference) in cases
        @testset "$integrand" begin
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(result)
            at = Symbolics.build_function(result, x; expression = Val(false))
            for (a, b) in intervals
                fa, fb = at(a), at(b)
                @test all(value -> value isa Real && isfinite(value), (fa, fb))
                @test fb - fa ≈ reference(b) - reference(a) atol = 1.0e-10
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
        at = Symbolics.build_function(result, x; expression = Val(false))
        c = inv(sqrt(2))
        reference(t) = -cos(t) - c / 2 * log(abs((cos(t) - c) / (cos(t) + c)))
        for (a, b) in ((-1.1, -0.9), (0.0, 0.2), (0.9, 1.1))
            fa, fb = at(a), at(b)
            @test all(value -> value isa Real && isfinite(value), (fa, fb))
            @test fb - fa ≈ reference(b) - reference(a) atol = 1.0e-10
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

@testset "[Risch] Exponential primitive differences" begin
    @variables x
    scale = 10^18
    regular_interval = ((0.2, 0.3),)
    cases = (
        (
            "small logarithm increment", scale * (exp(x) + 2exp(2x)) / (1 + exp(x) + exp(2x)),
            t -> scale * log1p(exp(t) + exp(2t)), ((-41.0, -40.0), (39.0, 40.0)),
        ),
        (
            "negative exponential argument", -scale * (exp(-x) + 32exp(-32x)) / (1 + exp(-x) + exp(-32x)),
            t -> scale * log1p(exp(-t) + exp(-32t)), ((40.0, 41.0),),
        ),
        (
            "signed logarithm", (exp(x) + 2exp(2x)) / (-2 + exp(x) + exp(2x)),
            t -> log(abs(exp(t) + exp(2t) - 2)), ((-0.3, -0.2), (0.2, 0.3)),
        ),
        (
            "rational primitive", exp(x) / (1 + 2exp(x) + exp(2x)),
            t -> -inv(1 + exp(t)), regular_interval,
        ),
        (
            "logarithms with distinct limits",
            exp(x) / (1 + exp(x)) - 2exp(x) / (1 + 2exp(x)) + exp(2x) / (1 + exp(2x)) - exp(2x) / (1 + exp(2x)),
            t -> log1p(exp(t)) - log1p(2exp(t)), regular_interval,
        ),
        (
            "scaled arctangent", scale * exp(x) / (1 + exp(2x)),
            t -> scale * atan(exp(t)), regular_interval,
        ),
        (
            "scaled rational primitive", scale * exp(x) / (1 + 2exp(x) + exp(2x)),
            t -> -scale / (1 + exp(t)), regular_interval,
        ),
        (
            "scaled logarithms", scale * exp(x) / (1 + 3exp(x) + 2exp(2x)),
            t -> scale * (log1p(2exp(t)) - log1p(exp(t))), regular_interval,
        ),
        (
            "independent polynomial term", x + exp(x) + exp(2x),
            t -> t^2 / 2 + exp(t) + exp(2t) / 2, regular_interval,
        ),
        (
            "large logarithm coefficient", 256exp(x) / (1 + exp(x)) + (exp(x) + 2exp(2x)) / (1 + exp(x) + exp(2x)),
            t -> 256log1p(exp(t)) + log1p(exp(t) + exp(2t)), regular_interval,
        ),
    )
    for (label, integrand, reference, intervals) in cases
        @testset "$label" begin
            primitive = integrate(integrand, x, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(primitive)
            at = Symbolics.build_function(primitive, x; expression = Val(false))
            for (a, b) in intervals
                fa, fb = at(a), at(b)
                @test all(value -> value isa Real && isfinite(value), (fa, fb))
                expected = setprecision(BigFloat, 512) do
                    reference(BigFloat(b)) - reference(BigFloat(a))
                end
                @test fb - fa ≈ expected rtol = 2.0e-10
            end
        end
    end
end
