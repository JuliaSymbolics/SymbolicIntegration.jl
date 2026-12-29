using Test
using SymbolicIntegration
using Symbolics

@testset "Near-square quartic antiderivatives" begin
    @variables x
    methods = (
        "default" => (),
        "rule-based" => (RuleBasedMethod(),),
        "Risch" => (RischMethod(),),
        "strict Risch" => (RischMethod(catch_errors = false),),
    )
    near_square = 10^16 + 1 + 2 * 10^8 * x^2 + x^4
    ordinary = 25 + 6x^2 + x^4
    cases = (
        ("near-square", x^2 / near_square, methods),
        ("rounded numerator coefficient", (1.0e8 - x^2) / near_square, methods[1:2]),
        ("ordinary quartic", x^2 / ordinary, methods),
        ("nonzero radical in the rule", (5 - x^2) / ordinary, methods),
    )

    evaluate(f) = Symbolics.build_function(f, x; expression = Val(false))
    @testset "$name" for (name, integrand, apis) in cases
        @testset "$method" for (method, args) in apis
            result = integrate(integrand, x, args...)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            value = evaluate(result)
            slope = evaluate(Symbolics.derivative(result, x))
            expected = evaluate(integrand)
            for point in BigFloat.((-25000, -1 // 4, 1, 9000))
                @test isfinite(value(point))
                @test isapprox(slope(point), expected(point); rtol = 1.0e-12)
            end
        end
    end
end
