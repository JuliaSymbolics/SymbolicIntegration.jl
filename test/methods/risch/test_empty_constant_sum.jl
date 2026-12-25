using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

@testset "[Risch] Empty constant sum" begin
    @variables x
    f = log(x^4 + 1 / x^4)
    for catch_errors in (true, false)
        result = integrate(f, x, RischMethod(; catch_errors))
        @test !occursin('∫', string(result))
        derivative = Symbolics.derivative(result, x)
        numeric_roots = SymbolicUtils.Postwalk() do term
            if SymbolicUtils.iscall(term) && isequal(SymbolicUtils.operation(term), SymbolicIntegration.Root)
                return Float64(SymbolicUtils.unwrap_const(only(SymbolicUtils.arguments(term))).value)
            end
            return term
        end
        derivative = Symbolics.Num(numeric_roots(Symbolics.unwrap(derivative)))
        evaluate = Symbolics.build_function(derivative, x; expression = Val(false))
        for point in (-2.0, -0.5, 0.5, 2.0)
            actual = evaluate(point)
            expected = log(point^4 + 1 / point^4)
            @test isapprox(actual, expected; rtol = 1.0e-10, atol = 1.0e-10)
        end
    end
end
