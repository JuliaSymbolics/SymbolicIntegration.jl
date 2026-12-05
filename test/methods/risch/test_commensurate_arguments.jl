using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Commensurate arguments" begin
    @variables x
    intervals = ((-2.0, -1.8), (-0.5, 0.5), (0.2, 0.3), (1.57, 1.585), (1.8, 2.0))
    D4(t) = 3 + cos(t) + cos(4t)
    cases = (
        (cos(x) * tan(x), t -> -cos(t)),
        (cos(x) * tan(-x / 2), t -> cos(t) - 2log(abs(cos(t / 2)))),
        (cos(x) + cos(32x), t -> sin(t) + sin(32t) / 32),
        ((sin(x) + 4sin(4x)) / D4(x), t -> -log(D4(t))),
        ((sin(x) + 4sin(4x)) / D4(x)^2, t -> inv(D4(t))),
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

@testset "[Risch] High-degree commensurate reconstruction" begin
    @variables x
    D = 3 + cos(x) + cos(32x)
    N = sin(x) + 32sin(32x)
    for integrand in (N / D, N / D^2)
        @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(integrand, x))
        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, RischMethod(catch_errors = false))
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
