using Test
using SymbolicIntegration
using Symbolics

@testset "Risch textbook rational functions" begin
    @variables x
    # https://rulebasedintegration.org/testProblems.html
    problems = [
        #Ayres Calculus, 1964 edition
        (3 * x - 4 * x^2 + 3 * x^3) / (1 + x^2),
        (5 + 3 * x) / (1 - x - x^2 + x^3),
        (-1 - x - x^3 + x^4) / (-x^2 + x^3),
        (2 + x + x^2 + x^3) / (2 + 3 * x^2 + x^4),
        (-4 + 8 * x - 4 * x^2 + 4 * x^3 - x^4 + x^5) / (2 + x^2)^3,
        (-1 - 3 * x + x^2) / (-2 * x + x^2 + x^3),
        (3 - x + 3 * x^2 - 2 * x^3 + x^4) / (3 * x - 2 * x^2 + x^3),
        (-1 + x + x^3) / (1 + x^2)^2,
        (1 + 2 * x - x^2 + 8 * x^3 + x^4) / ((x + x^2) * (1 + x^3)),
        (15 - 5 * x + x^2 + x^3) / ((5 + x^2) * (3 + 2 * x + x^2)),
        (-3 + 25 * x + 23 * x^2 + 32 * x^3 + 15 * x^4 + 7 * x^5 + x^6) / ((1 + x^2)^2 * (2 + x + x^2)^2),

        #Edwards and Penney Calculus
        1 / ((1 + x^2) * (4 + x^2)),
        #[(a+b*x^3)//(1+x^2),x,5,"1/2*b*x^2+a*atan(x)-1/2*b*log(1+x^2)"],
        (x + x^2) / ((4 + x) * (-4 + x^2)),
        (4 + x^2) / ((1 + x^2) * (2 + x^2)),
        (5 - 4 * x + 3 * x^2 + x^4) / ((-1 + x)^2 * (1 + x^2)),
        (1 + x^4) / (2 + x^2),
        (2 + 2 * x + x^4) / (x^4 + x^5),
        (-1 - 5 * x + 2 * x^2) / (2 - x - 2 * x^2 + x^3),
        (2 + x + x^3) / (1 + 2 * x^2 + x^4),
        (1 + 2 * x + x^2 + x^3) / (1 + 2 * x^2 + x^4),
        (3 + 4 * x) / ((1 + x^2) * (2 + x^2)),
        (2 + x) / ((1 + x^2) * (4 + x^2)),

        #Grossman Calculus
        (2 - x + x^3) / (-7 - 6 * x + x^2),
        (-1 + x^5) / (-1 + x^2),
        (5 + 2 * x - x^2 + x^3) / (1 + x + x^2),
        (-3 + x - 2 * x^3 + x^4) / (10 - 8 * x + 2 * x^2),
        (1 + 2 * x + 3 * x^2 + x^3) / ((-3 + x) * (-2 + x) * (-1 + x)),
        (2 - 7 * x + x^2 - x^3 + x^4) / (-24 - 14 * x + x^2 + x^3),
        (2 + x^2) / ((-1 + x)^2 * x * (1 + x)),
        (3 + x^2 + x^3) / (2 + x^2)^2,
        (-35 + 70 * x - 4 * x^2 + 2 * x^3) / ((26 - 10 * x + x^2) * (17 - 2 * x + x^2)),
        (2 + x^2) / ((-5 + x) * (-3 + x) * (4 + x)),
        x^4 / ((-1 + x) * (2 + x^2)),

        #Spivak Calculus
        (-1 + 7 * x + 2 * x^2) / (-1 - x + x^2 + x^3),
        (1 + 2 * x) / (-1 + 3 * x - 3 * x^2 + x^3),
        (5 - 5 * x + 7 * x^2 + x^3) / ((-1 + x)^2 * (1 + x)^3),
        (1 + 3 * x + 3 * x^2) / (1 + 2 * x + 2 * x^2 + x^3),

        #Stewart Calculus
        (-1 + 2 * x + x^2) / (-2 * x + 3 * x^2 + 2 * x^3),
        (1 + 4 * x - 2 * x^2 + x^4) / (1 - x - x^2 + x^3),
        (4 - x + 2 * x^2) / (4 * x + x^3),
        (1 + x^2 + x^3) / ((-1 + x) * x * (1 + x^2)^3 * (1 + x + x^2)),
        (1 - 3 * x + 2 * x^2 - x^3) / (1 + x^2)^2,
        (1 - 3 * x + 2 * x^2 - x^3) / (x * (1 + x^2)^2),
        (1 - x - x^2 + x^3 + x^4) / (-x + x^3),
        (2 - 4 * x^2 + x^3) / ((1 + x^2) * (2 + x^2)),
        (1 + x^2 + x^4) / ((1 + x^2) * (4 + x^2)^2),
        (1 + x^2 + x^3) / (2 * x^2 + x^3 + x^4),
        (1 - 12 * x + x^2 + x^3) / (-12 + x + x^2),
        (-3 + 5 * x + 6 * x^2) / (-3 * x + 2 * x^2 + x^3),
        (-2 + 3 * x + 5 * x^2) / (2 * x^2 + x^3),
        (18 - 2 * x - 4 * x^2) / (-6 + x + 4 * x^2 + x^3),
        (1 + x - 2 * x^2 + x^3) / (4 + 5 * x^2 + x^4),
        (-32 + 5 * x - 27 * x^2 + 4 * x^3) / (-70 - 299 * x - 286 * x^2 + 50 * x^3 - 13 * x^4 + 30 * x^5),
        (8 - 13 * x^2 - 7 * x^3 + 12 * x^5) / (4 - 20 * x + 41 * x^2 - 80 * x^3 + 116 * x^4 - 80 * x^5 + 100 * x^6),

        #Thomas Calculus, 8th Edition
        (9 + x^4) / (x^2 * (9 + x^2)),
        (2 * x + x^4) / (1 + x^2),
        (-x + x^3) / ((-1 + x)^2 * (1 + x^2)),
        (2 + 5 * x + 3 * x^2 + 2 * x^3) / (1 + x + x^2),
        (3 - 4 * x - 5 * x^2 + 3 * x^3) / (x^3 * (-1 + x + x^2)),
        (4 + 8 * x + 5 * x^2 + 2 * x^3) / (2 + 2 * x + x^2)^2,
        (-1 + x)^4 * x^4 / (1 + x^2),
        (-20 * x + 4 * x^2) / (9 - 10 * x^2 + x^4),
        (-1 + x + 4 * x^3) / ((-1 + x) * x^2 * (1 + x^2)),
        (1 - 3 * x + 2 * x^2 - 4 * x^3 + x^4) / (1 + x^2)^3,
        (1 - 3 * x + 2 * x^2 - 4 * x^3 + x^4) / (1 + 3 * x^2 + 3 * x^4 + x^6),

        #North Texas University Integration Competition
        (1 + x + 2 * x^2 + 2 * x^3) / (x^2 + x^3 + x^4),
    ]
    for (i, f) in enumerate(problems)
        @testset "problem $i" begin
            for catch_errors in (false, true)
                result = integrate(f, x, RischMethod(; catch_errors))
                derivative = Symbolics.expand_derivatives(Differential(x)(result))
                for point in (0.125, 0.25, 0.7)
                    substitutions = Dict(x => point)
                    actual = Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
                    expected = Symbolics.value(substitute(f, substitutions; fold = Val(true)))
                    @test isapprox(actual, expected; rtol = 1.0e-10, atol = 1.0e-10)
                end
            end
        end
    end
end
