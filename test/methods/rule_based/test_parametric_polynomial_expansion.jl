using Test
using SymbolicIntegration
using Symbolics

@testset "Polynomials with parametric coefficients times a linear power" begin
    @variables x a b c d
    vars = [x, a, b, c, d]
    compile(f) = Symbolics.build_function(f, vars...; expression = Val(false))
    params = (big"3.1", big"0.37", big"1.7", big"0.6")
    points = (big"0.2", big"0.5", big"0.9")

    # Mathematica's antiderivative, as quoted in issue #161
    reference = compile(
        (a - x)^(2 - b) * (2 * a^2 - 2 * a * (-2 + b) * x + (6 - 5 * b + b^2) * x^2) /
            ((-2 + b) * (-3 + b) * (-4 + b))
    )
    F = compile(integrate(x^2 * (a - x)^(1 - b), x))
    for point in points[2:end]
        @test F(point, params...) - F(points[1], params...) ≈
            reference(point, params...) - reference(points[1], params...) rtol = 1.0e-30
    end

    integrands = (
        x^2 * (a - x)^(1 - b),
        x^3 * (a - x)^(1 - b),
        x^2 * (a + x)^(1 - b),
        x^2 * (a - 2x)^(1 - b),
        x^2 * (a^2 - x)^(1 - b),
        x^2 * (a - x)^b,
        x^2 / (a - x)^b,
        (x^2 + d^2) * (a - x)^(1 - b),
        (d + c * x)^2 * (a - x)^b,
    )
    @testset "$f" for f in integrands
        F = compile(integrate(f, x, RuleBasedMethod()))
        integrand = compile(f)
        h = big"1.0e-25"
        for point in points
            slope = (F(point + h, params...) - F(point - h, params...)) / (2h)
            @test slope ≈ integrand(point, params...) rtol = 1.0e-30
        end
    end

    X, A, B = Symbolics.unwrap.((x, a, b))
    degree(u) = SymbolicIntegration.poly_degree(Symbolics.unwrap(u), X)
    @test degree(a^2 - 2a * x + x^2) == 2
    @test degree(x^2 / b^2 - 2a * x / b^2 + a^2 / b^2) == 2
    @test degree(a * b) == 0
    @test degree(x / (a + x)) === nothing
end
