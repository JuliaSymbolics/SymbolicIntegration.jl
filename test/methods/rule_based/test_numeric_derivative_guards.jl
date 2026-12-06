using Test
using SymbolicIntegration
using Symbolics

@testset "[RuleBased] Numeric derivative guards" begin
    @variables x b c
    f = (b * x + c * x^2) / 2
    for method in (nothing, RuleBasedMethod())
        F = isnothing(method) ? integrate(f, x) : integrate(f, x, method)
        @test !occursin("∫", string(F))
        derivative = Symbolics.derivative(Num(F), x)
        for (xval, bval, cval) in ((1, 2, 3), (2, -1, 4), (-1, 3, -2))
            values = Dict(x => xval, b => bval, c => cval)
            @test isequal(simplify(substitute(derivative - f, values); expand = true), 0)
        end
    end

    for f in (x^2, 1 / (1 + x^2))
        for method in (nothing, RuleBasedMethod(), RischMethod(), RischMethod(catch_errors = false))
            F = isnothing(method) ? integrate(f, x) : integrate(f, x, method)
            @test !occursin("∫", string(F))
            derivative = Symbolics.derivative(Num(F), x)
            for xval in (-1, 0, 2)
                @test isequal(simplify(substitute(derivative - f, Dict(x => xval)); expand = true), 0)
            end
        end
    end
end
