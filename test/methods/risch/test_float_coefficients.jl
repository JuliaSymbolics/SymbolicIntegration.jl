@testset "Floating-point coefficients" begin
    @variables x
    D = Differential(x)
    for f in (2.5x, 0.1x, 1 / (1 + 2.5x), exp(2.5x), log(2.5x))
        @testset "$f" begin
            result = integrate(f, x, RischMethod(catch_errors = false))
            derivative = expand_derivatives(D(result))
            residual = Symbolics.build_function(derivative - f, x; expression = Val(false))
            for value in (0.5, 1.0, 2.0)
                @test isapprox(residual(value), 0.0; atol = 1.0e-12)
            end
        end
    end
    exact = Rational{BigInt}(0.1) / 2
    @test isequal(simplify(integrate(0.1x, x, RischMethod()) - exact * x^2; expand = true), 0)
end
