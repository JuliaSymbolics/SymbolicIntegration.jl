using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

# `exp` and `tan` arguments that are rational multiples of each other share one
# tower generator. `SymbolicUtils.simplify(a / b)` returns a constant node, so the
# ratio must be unwrapped before it is compared with `Integer` and `Rational`.
@testset "[Risch] Commensurate exponential and trigonometric arguments" begin
    @variables x
    u = Symbolics.unwrap

    @test SymbolicIntegration.rational_multiple(u(2x), u(x)) === 2
    @test SymbolicIntegration.rational_multiple(u(x / 2), u(3x)) === 1 // 6
    @test SymbolicIntegration.is_rational_multiple(u(-4x), u(x))
    @test !SymbolicIntegration.is_rational_multiple(u(x^2), u(x))

    cases = Any[
        exp(x) / (1 + exp(2x)),
        exp(2x) / (1 + exp(x)),
        exp(6x) / (1 + exp(4x)),
        exp(x / 2) / (1 + exp(x)),
        exp(0.1x) / (1 + exp(0.2x)),
        sinh(2x) / cosh(x),
        cos(0.1x) + cos(0.2x),
        cos(x) * tan(x),
        sin(2x) * sin(x),
        cos(x) * cos(2x),
        cos(3x) * sin(2x),
        sin(2x) * sin(3x) * sin(x),
        tan(x) + tan(2x),
        cos(x) * tan(big(2) * x),
    ]
    sample_points = (-1.31, -0.55, 0.13, 0.71, 1.41, 2.07)

    for integrand in cases
        @testset "$(integrand)" begin
            r = integrate(integrand, x, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(r))
            residual = Symbolics.derivative(r, x) - integrand
            f = Symbolics.build_function(residual, x; expression = Val(false))
            for v in sample_points
                @test abs(f(v)) < 1.0e-8
            end
        end
    end
end

@testset "[Risch] Commensurate argument expansion bounds" begin
    @variables x
    strict = RischMethod(catch_errors = false)
    default = RischMethod()
    message = "commensurate argument order exceeds 64"

    @test SymbolicIntegration.commensurate_order(-64 // 63) == (-64, 63)
    @test_throws message SymbolicIntegration.commensurate_order(typemin(Int))
    @test_throws message SymbolicIntegration.commensurate_order(1 // 65)

    for integrand in (
            cos(0.1x) + cos(0.3x),
            exp(0.1x) + exp(0.3x),
            cos(x) + cos((100 // 101) * x),
            exp(x) + exp(x / 65),
            exp(x) + exp(x / 8) + exp(x / 9),
            cos(x) + cos(x / 8) + cos(x / 9),
        )
        @test_throws message integrate(integrand, x, strict)
        @test isequal(integrate(integrand, x, default), SymbolicIntegration.∫(integrand, x))
    end
end

@testset "[Risch] Mixed float and rational tower coefficients" begin
    @variables x
    strict = RischMethod(catch_errors = false)
    cases = (
        (sin(x) * tan(0.5x), 1 - cos(x)),
        (log(0.5x)^2 + log((1 // 2) * x), log(x / 2)^2 + log(x / 2)),
    )
    for (integrand, expected_derivative) in cases
        result = integrate(integrand, x, strict)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
        residual = Symbolics.build_function(
            Symbolics.derivative(result, x) - expected_derivative, x; expression = Val(false)
        )
        for point in (0.25, 0.7, 1.3)
            @test abs(residual(point)) < 1.0e-8
        end
    end
end
