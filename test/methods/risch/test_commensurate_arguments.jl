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
