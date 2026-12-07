using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Commensurate arguments" begin
    @variables x
    intervals = ((-2.0, -1.8), (-0.5, 0.5), (0.2, 0.3), (1.57, 1.585), (1.8, 2.0))
    cases = (
        (cos(x) * tan(x), t -> -cos(t)),
        (cos(x) * tan(-x / 2), t -> cos(t) - 2log(abs(cos(t / 2)))),
        (cos(x) + cos(31x), t -> sin(t) + sin(31t) / 31),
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

@testset "[Risch] Unsupported commensurate forms" begin
    @variables x
    c = 10^8
    D = 1 + cos(x)^2 + c * cos(4x)^2
    N = sin(2x) + 4c * sin(8x)
    huge = 4 * 10^18
    integrands = (
        N / D,
        N / D^2,
        tan(x) + tan(3x),
        tan(x)^2 + tan(2x),
        sin(x)^2 + cos(2x),
        (sin(x) + 4sin(4x)) / (3 + cos(x) + cos(4x)),
        100000000cot(2x) * sec(4x) * sin(x),
        # These primitives need logarithms of sin(θ) or sin(kθ) ± cos(kθ).
        cot(x) + cot(2x),
        csc(x) + csc(2x),
        sec(x) + sec(2x),
        10^16 * cot(x) + sin(4x),
        # The terms of these primitives cancel where they all vanish.
        tan(x) - tan(2x) / 2,
        sin(x) * sin(2x),
        2sin(x) - sin(2x),
        10^16 * (sin(x) - sin(2x) / 2) + cos(x),
        cos(x) + cos(2x),
        cos(x) + cos(32x),
        # The terms of these primitives cancel at θ = π / 2period: their values, their
        # derivatives next to a small value, with a logarithm, and where only the
        # harmonic terms have period π / 2.
        10^16 * sin(x) - 3 * 10^16 * sin(3x) + sin(2x),
        sin(x) - 3sin(3x) + sin(2x),
        10^16 * cos(x) + 10^16 * cos(2x) + sin(x),
        10^16 * sin(x) - 3 * 10^16 * sin(3x) + tan(x),
        10^16 * sin(2x) - 3 * 10^16 * sin(6x) + tan(x),
        # Floating-point coefficients are not exact.
        0.5 * sin(x) + sin(2x),
        0.5 * tan(x) + tan(2x),
        0.5 * cos(x) * tan(x),
        # These integrands cancel to zero or divide by zero.
        sin(x) + sin(-x),
        cos(x) * (tan(x) + tan(-x)),
        tan(x) + tan(-x),
        sin(x) / (tan(x) + tan(-x)),
        # These coefficients or frequencies overflow machine integers.
        huge * sin(x) - (huge - 1) * sin(2x),
        typemax(Int) * cos(x) * tan(x) + cos(x),
        (typemax(Int) // 3) * tan(x) + (typemax(Int) // 3) * tan(2x),
        sin(huge * x) * sin(2huge * x),
    )
    for integrand in integrands
        @testset "$integrand" begin
            @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(integrand, x))
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, RischMethod(catch_errors = false))
        end
    end
end

@testset "[Risch] Large commensurate coefficients" begin
    @variables x
    points = (-2.9, -0.9, -1.0e-4, 0.2, 1.5, 4.1)
    for (a, b) in ((10^18, 1), (1, 10^18), (big(10)^30, 1), (1, 1 // 10^12))
        wa, wb = big(a), big(b)
        cases = (
            (a * cos(x) + b * cos(31x), t -> wa * sin(t) + wb * sin(31t) / 31),
            (a * sin(x) + b * sin(2x), t -> -wa * cos(t) - wb * cos(2t) / 2),
            (a * tan(x) + b * tan(2x), t -> -wa * log(abs(cos(t))) - wb * log(abs(cos(2t))) / 2),
        )
        for (integrand, reference) in cases
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            at = Symbolics.build_function(result, x; expression = Val(false))
            setprecision(BigFloat, 512) do
                offset = at(0.37) - reference(big(0.37))
                tolerance = 1.0e-12 * Float64(abs(wa) + abs(wb))
                for point in points
                    @test Float64(at(point)) ≈ Float64(reference(big(point)) + offset) atol = tolerance
                end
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
end

@testset "[Risch] Real harmonic antiderivatives" begin
    @variables x
    cases = (
        (sin, 2, z -> -cos(z) - cos(2z) / 2, (-2.2, -0.2, pi, 4.1)),
        (cos, 3, z -> sin(z) + sin(3z) / 3, (-2.2, -0.2, pi, 4.1)),
        (tan, 2, z -> -log(abs(cos(z))) - log(abs(cos(2z))) / 2, (-0.9, 0.0, 0.9, 2.2)),
        (cot, 2, nothing, ()),
        (sec, 2, nothing, ()),
        (csc, 2, nothing, ()),
    )
    integer_types = (Int8, Int16, Int32, Int64, Int128, UInt8, UInt16, UInt32, UInt64, UInt128, BigInt)
    unevaluated(f) = isequal(integrate(f, x, RischMethod()), SymbolicIntegration.∫(f, x))
    for (f, harmonic, reference, points) in cases
        @testset "$f" begin
            for T in (Bool, integer_types...)
                m, n = T(1), T === Bool ? harmonic : T(harmonic)
                integrand = f(m * x) + f(n * x)
                if isnothing(reference)
                    @test unevaluated(integrand)
                    continue
                end
                result = integrate(integrand, x, RischMethod())
                @test !SymbolicIntegration.contains_int(result)
                eval_at = Symbolics.build_function(result, x; expression = Val(false))
                for point in points
                    a, b = point - 0.015, point + 0.015
                    values = eval_at.((a, point, b))
                    @test all(value -> value isa Real && isfinite(value), values)
                    @test values[3] - values[1] ≈ reference(b) - reference(a) rtol = 1.0e-10 atol = 1.0e-10
                end
            end
            for n in (map(T -> T(67), integer_types)..., typemin(Int), typemin(Int128), typemax(UInt128), big(2)^128)
                @test unevaluated(f(x) + f(n * x))
            end
        end
    end
end

# The references vanish at x = 0, so the values themselves must be accurate.
@testset "[Risch] Commensurate primitives keep small values" begin
    @variables x
    c = 10^16
    sines(a, b) = t -> a * (1 - cos(t)) + b * (1 - cos(2t)) / 2
    tangents(a, b) = t -> -a * log(abs(cos(t))) - b * log(abs(cos(2t))) / 2
    small = (7.0e-9, -7.0e-9, 1.0e-4)
    cases = (
        (c * sin(x) + c * sin(2x), sines(c, c), (small..., 2.0 * pi)),
        (c * sin(x) + sin(2x), sines(c, 1), small),
        (sin(x) - c * sin(2x), sines(1, -c), small),
        (c * tan(x) + c * tan(2x), tangents(c, c), (small..., Float64(pi))),
        (c * tan(x) + tan(2x), tangents(c, 1), (small..., Float64(pi))),
        (tan(x) - c * tan(2x), tangents(1, -c), (small..., Float64(pi))),
        (cos(x) * tan(x), t -> 1 - cos(t), (small..., 2.0 * pi)),
        (cos(x) * tan(-x / 2), t -> cos(t) - 1 - 2log(abs(cos(t / 2))), small),
    )
    for (integrand, reference, points) in cases
        @testset "$integrand" begin
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            at = Symbolics.build_function(result, x; expression = Val(false))
            for point in points
                value = at(point)
                precise = setprecision(() -> at(big(point)), BigFloat, 256)
                setprecision(BigFloat, 1024) do
                    expected = reference(big(point))
                    @test value ≈ expected rtol = 2.0e-10
                    @test precise ≈ expected rtol = 1.0e-60
                end
            end
        end
    end
end

# Terms take values at x = π that do not cancel, or outweigh the derivatives that do.
@testset "[Risch] Commensurate primitives with terms at the second chart" begin
    @variables x
    c = 10^16
    cases = (
        (c * sin(x) - c * sin(3x), t -> c * ((1 - cos(t)) - (1 - cos(3t)) / 3)),
        (c * sin(x) + cos(x) + cos(2x), t -> c * (1 - cos(t)) + sin(t) + sin(2t) / 2),
        (c * sin(x) + c * sin(3x) + sin(2x), t -> c * ((1 - cos(t)) + (1 - cos(3t)) / 3) + (1 - cos(2t)) / 2),
    )
    for (integrand, reference) in cases
        @testset "$integrand" begin
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            at = Symbolics.build_function(result, x; expression = Val(false))
            for point in (Float64(pi) - 1.0e-4, Float64(pi), Float64(pi) + 7.0e-9)
                @test at(point) ≈ setprecision(() -> reference(big(point)), BigFloat, 512) rtol = 2.0e-10
            end
        end
    end
end

# Points near zeros, near the poles of the logarithms and near |tan(kθ)| = 1.
# Every squared sine and tangent at them is above floatmin(Float16).
@testset "[Risch] Commensurate primitives in several float types" begin
    @variables x
    lc(t) = log(abs(cos(t)))
    cases = (
        (cos(x) * tan(-x / 2), t -> cos(t) - 1 - 2lc(t / 2), (0.02, 1.5, 1.6, 3.12890625, 3.13671875, 3.15)),
        (tan(x) + tan(2x), t -> -lc(t) - lc(2t) / 2, (0.02, 0.39, 0.4, 0.78, 0.79, 1.56, 1.58)),
        (tan(x) - 10^16 * tan(2x), t -> -lc(t) + 10^16 * lc(2t) / 2, (0.02, 0.39, 0.4, 0.78, 0.79, 1.56)),
    )
    for (integrand, reference, points) in cases
        @testset "$integrand" begin
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            at = Symbolics.build_function(result, x; expression = Val(false))
            derivative = Symbolics.build_function(Symbolics.derivative(result, x), x; expression = Val(false))
            exact = Symbolics.build_function(integrand, x; expression = Val(false))
            for T in (Float16, Float32, Float64, BigFloat), point in T.(points)
                value = at(point)
                expected = setprecision(() -> reference(big(point)), BigFloat, 1024)
                @test value isa Real && isfinite(value)
                @test abs(value - expected) <= 8 * eps(T) * abs(expected)
                @test derivative(point) ≈ setprecision(() -> exact(big(point)), BigFloat, 1024) rtol = 64 * eps(T)
            end
        end
    end
    at = Symbolics.build_function(
        integrate(cos(x) * tan(-x / 2), x, RischMethod(catch_errors = false)), x; expression = Val(false)
    )
    a, b = Float16(3.12890625), Float16(3.13671875)
    increment = setprecision(BigFloat, 1024) do
        cos(big(b)) - cos(big(a)) - 2log(abs(cos(big(b) / 2) / cos(big(a) / 2)))
    end
    @test abs(at(b) - at(a) - increment) <= 2 * eps(Float16(max(abs(at(a)), abs(at(b)))))
end

# The squared sines and tangents at these points are subnormal in Float16.
@testset "[Risch] Commensurate primitives with subnormal Float16 squares" begin
    @variables x
    lc(t) = log(abs(cos(t)))
    cases = (
        (100 * cos(x) * tan(-x / 2), t -> 100 * (cos(t) - 1 - 2lc(t / 2)), Float16(0.0017604827880859375)),
        (100 * (tan(x) + tan(2x)), t -> -100lc(t) - 50lc(2t), Float16(0.001220703125)),
    )
    for (integrand, reference, point) in cases
        @testset "$integrand" begin
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            at = Symbolics.build_function(result, x; expression = Val(false))
            expected = setprecision(() -> reference(big(point)), BigFloat, 512)
            @test abs(at(point) - at(zero(point)) - expected) <= 2 * eps(Float16(expected))
        end
    end
end

@testset "[Risch] Commensurate exponentials stay unsupported" begin
    @variables x
    integrands = (
        exp(x) / (1 + exp(2x)),
        exp(x) / (1 + exp(-2x)),
        exp(x / 2) / (1 + exp(x)),
        10^18 * (exp(x) + 2exp(2x)) / (1 + exp(x) + exp(2x)),
        sinh(x) / (1 + cosh(2x)),
        tanh(x) + tanh(2x),
        exp(x) * (sin(x) + sin(2x)),
    )
    for integrand in integrands
        @testset "$integrand" begin
            @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(integrand, x))
            @test_throws "hidden algebraic dependency" integrate(integrand, x, RischMethod(catch_errors = false))
        end
    end
end
