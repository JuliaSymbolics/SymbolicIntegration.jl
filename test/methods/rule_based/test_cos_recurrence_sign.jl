using Test
using SymbolicIntegration
using Symbolics

# Regression test for the sign in rule 4_1_10_1_1, the recurrence for
# ∫ (c + d*x)^m * cos(e + f*x) dx. Integration by parts gives
#   (c + d*x)^m * sin(e + f*x)/f - (d*m/f) * ∫ (c + d*x)^(m-1) * sin(e + f*x) dx
# so the recurrence term is subtracted, not added. With the wrong sign,
# x^n*cos(x) (n >= 1) and x^n*sin(x) (n >= 2, via the sine recurrence
# recursing into this one) return antiderivatives whose derivative differs
# from the integrand. Each case below is checked by differentiation.

@testset "[RuleBased] (c+d*x)^m cos/sin recurrence (rule 4_1_10_1_1)" begin
    @variables x

    function check_antiderivative(f)
        F = integrate(f, x, RuleBasedMethod())
        @test !occursin("∫", string(F))
        @test isequal(simplify(Symbolics.derivative(Num(F), x) - f; expand = true), 0)
    end

    @testset "x^n*cos(x) and x^n*sin(x)" for n in 1:4
        check_antiderivative(x^n * cos(x))
        check_antiderivative(x^n * sin(x))
    end

    @testset "scaled argument" for n in 1:3
        check_antiderivative(x^n * cos(3x))
        check_antiderivative(x^n * sin(2x))
    end

    @testset "general (c+d*x)^m * cos/sin(e+f*x)" begin
        check_antiderivative((2 + 3x)^2 * cos(1 + 4x))
        check_antiderivative((2 + 3x)^2 * sin(1 + 4x))
        check_antiderivative((1 + 2x) * cos(3 + 5x))
        check_antiderivative((3 - 2x)^3 * cos(2 - 3x))
        check_antiderivative((3 - 2x)^3 * sin(2 - 3x))
    end
end
