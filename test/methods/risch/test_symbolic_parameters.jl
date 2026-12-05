@testset "Risch symbolic parameters" begin
    @variables x a b t1
    method = RischMethod(catch_errors = false)
    Dx = Differential(x)

    cases = (
        (a, [(0, 2, 3, 1), (-2, 2, 3, -1)]),
        ((a * x^2 + b) / (1 + a^2), [(3, 2, 0, 2), (-2, -1, 0, 3), (0, 2, 0, -1)]),
        (1 / (x + a), [(2, 0, 0, -3), (2, 0, 0, 0), (0, 0, 0, -1), (0, 0, 0, 1)]),
        (a / (x + a) + b / (x + b), [(-2, 1, 0, -3), (-2, 1, 0, 0), (-2, 1, 0, 3), (2, 2, 0, -3), (2, 2, 0, 0)]),
        (1 / (x + a)^2, [(2, 0, 0, -3), (2, 0, 0, 0), (0, 0, 0, -1), (0, 0, 0, 1)]),
        (a / (1 + a * x), [(2, 0, 0, -1), (2, 0, 0, 0), (0, 0, 0, -1), (-2, 0, 0, 1)]),
        (1 / (a * (x + b)), [(2, -1, 0, 0), (2, -1, 0, 2), (-1, 0, 0, 1)]),
        (0.5 * a * x, [(0, 0, 0, 1), (3, 0, 0, 2)]),
        (a * exp(a * x) + t1 * exp(x), [(-2, 0, 3, -1), (0, 0, 3, 0), (1, 0, 3, 1)]),
        (exp(x) / (a + exp(x)), [(-2, 0, 0, 0), (-2, 0, 0, 1), (0, 0, 0, 1), (1, 0, 0, -1)]),
        (log(x + a), [(-2, 0, 0, 3), (0, 0, 0, 1), (1, 0, 0, 0)]),
        (a * cos(x), [(-2, 0, 0, 3), (0, 0, 0, 4), (2, 0, 0, 4)]),
        (a * tan(x), [(-2, 0, 0, 1), (-2, 0, 0, 2), (0, 0, 0, 2)]),
        (a * exp(x) * sin(x), [(0, 0, 0, 1), (-2, 0, 0, -1), (-1, 0, 0, 4)]),
        ((a^2 + b^2) * exp(a * x) * sin(b * x), [(0, 0, 0, 0), (0, 2, 0, -1), (-1, 2, 0, 2)]),
    )
    for (f, points) in cases
        antiderivative = integrate(f, x, method)
        df = expand_derivatives(Dx(antiderivative))
        for (av, bv, tv, xv) in points
            values = Dict(a => av, b => bv, t1 => tv, x => xv)
            evaluate(expr) = Symbolics.value(substitute(expr, values; fold = Val(true)))
            @test isfinite(evaluate(antiderivative))
            @test evaluate(df) ≈ evaluate(f)
        end
    end

    for (f, reason) in (
            (1 / (a * x + 1), "singular"),
            (1 / ((x + a) * (x + b)), "singular"),
            (1 / (x^2 + a), "algebraic"),
            (1 / (a^2 * sin(x)^2 + b^2 * cos(x)^2), "algebraic"),
            (exp(a * x), "singular"),
            (exp(a * x) * sin(b * x), "singular"),
            (x^a, "unsupported exponent"),
        )
        @test SymbolicIntegration.contains_int(integrate(f, x, RischMethod()))
        @test_throws reason integrate(f, x, method)
    end
end
