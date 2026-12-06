using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Two-argument atan" begin
    @variables x a
    for integrand in (atan(x, a), atan(x, 2), atan(x, -1), atan(1, x))
        @testset "$integrand" begin
            @test SymbolicIntegration.contains_int(integrate(integrand, x, RischMethod()))
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, RischMethod(catch_errors = false))
        end
    end
    for (integrand, methods) in (
            (atan(x), ((), (RuleBasedMethod(),), (RischMethod(),), (RischMethod(catch_errors = false),))),
            (atan(x, 1), ((), (RischMethod(),), (RischMethod(catch_errors = false),))),
        )
        for method in methods
            result = integrate(integrand, x, method...)
            @test !SymbolicIntegration.contains_int(result)
            f = Symbolics.build_function(result, x; expression = Val(false))
            for point in (-2.0, -0.5, 0.0, 0.5, 2.0)
                h = 1.0e-6
                @test isapprox((f(point + h) - f(point - h)) / (2h), atan(point); atol = 1.0e-8)
            end
        end
    end
    @test SymbolicIntegration.contains_int(integrate(atan(x, 1), x, RuleBasedMethod()))
end
