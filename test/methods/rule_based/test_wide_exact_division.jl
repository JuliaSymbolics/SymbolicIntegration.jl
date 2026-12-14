using Test
using SymbolicIntegration
using Symbolics

@testset "Wide exact division" begin
    divide = SymbolicIntegration.:⨸
    bigval = big(10)^20
    for (a, b, expected) in ((bigval, 1, bigval), (-bigval, 1, -bigval), (bigval // 3, 1 // 3, bigval), (big(12), 3, 4), (big(1), 2, big(1) // 2))
        @test isequal(divide(a, b), expected)
    end
    @test divide(big(12), 3) isa Int

    @variables x
    for f in (x^2, exp(x)), method in (nothing, RuleBasedMethod(), RischMethod(catch_errors = true), RischMethod(catch_errors = false))
        F = isnothing(method) ? integrate(f, x) : integrate(f, x, method)
        derivative = Symbolics.build_function(Symbolics.derivative(Num(F), x), x; expression = Val(false))
        integrand = Symbolics.build_function(f, x; expression = Val(false))
        for point in (0.5, 1.0, 1.5)
            @test isapprox(derivative(point), integrand(point); rtol = 1.0e-12)
        end
    end

    d = big(1) // bigval
    for f in (x / (1 + bigval * exp(x)), x / (d * exp(x) - d))
        F = integrate(f, x, RuleBasedMethod())
        if !occursin("∫", string(F))
            antiderivative = Symbolics.build_function(F, x; expression = Val(false))
            integrand = Symbolics.build_function(f, x; expression = Val(false))
            for point in (big"0.5", big"1.0", big"1.5")
                h = big"1e-20"
                slope = (antiderivative(point + h) - antiderivative(point - h)) / (2h)
                @test isapprox(slope, integrand(point); rtol = 1.0e-8)
            end
        end
    end
end
