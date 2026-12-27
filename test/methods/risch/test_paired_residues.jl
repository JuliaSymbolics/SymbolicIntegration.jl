import Nemo

@testset "[Risch] Real conjugate pairing of rational integrals" begin
    @variables x
    QQBar = Nemo.algebraic_closure(Nemo.QQ)
    _, t = Nemo.polynomial_ring(Nemo.QQ, :t)
    _, v = Nemo.polynomial_ring(QQBar, :v)
    scale = sqrt(QQBar(2))

    function real_terms(f; max_residue_degree = nothing)
        roots = () -> SymbolicIntegration.distinct_euler_roots(Nemo.denominator(f))
        return SymbolicIntegration.IntegrateRationalFunction(f; max_residue_degree, denominator_roots = roots)
    end

    numeric(c) = BigFloat(Nemo.ArbField(precision(BigFloat))(c))
    evaluate(p, point) = foldl((acc, i) -> numeric(Nemo.coeff(p, i)) + point * acc, Nemo.degree(p):-1:0; init = zero(point))

    function check_derivative(f, terms, points)
        primitive = SymbolicIntegration.subst_tower(terms, [Symbolics.unwrap(x)]; real_logs = true)
        slope = Symbolics.build_function(Symbolics.derivative(primitive, x), x; expression = Val(false))
        value = Symbolics.build_function(primitive, x; expression = Val(false))
        for point in points
            expected = evaluate(Nemo.numerator(f), point) / evaluate(Nemo.denominator(f), point)
            @test isfinite(value(point))
            @test isapprox(slope(point), expected; rtol = 1.0e-12)
        end
    end

    atans(terms) = [s for s in terms if s isa SymbolicIntegration.FunctionTerm && s.op === atan]
    center(s) = -Nemo.coeff(s.arg, 0) / Nemo.coeff(s.arg, 1)
    points = big.([-3.5, -1.25, 0.0, 0.75, 2.0, 3.5, 6.0])

    @testset "Arctangents are centered at their poles" begin
        peak(c) = 1 // ((t - c)^2 + 1)
        f = 2 * peak(2) - 2 * peak(1) - 4 * peak(3) - 4 * peak(4)
        terms = real_terms(f)
        check_derivative(f, terms, points)
        @test sort(Rational{BigInt}.(center.(atans(terms)))) == [1, 2, 3, 4]
    end

    @testset "Real poles beside a conjugate pair" begin
        f = (t + 2) // ((t - 1) * (t^2 + 1)) + 1 // (t + 2)^2
        terms = real_terms(f)
        check_derivative(f, terms, points)
        @test length(atans(terms)) == 1
    end

    @testset "Repeated nonreal poles" begin
        f = (t^3 + 1) // (t^2 + 2t + 2)^2
        terms = real_terms(f)
        check_derivative(f, terms, points)
        @test length(atans(terms)) == 1
        @test center(only(atans(terms))) == QQBar(-1)
    end

    @testset "Coefficients in a quadratic field" begin
        for f in ((v + scale) // (v^2 + scale * v + 1), 1 // ((v - scale)^2 + 1))
            terms = real_terms(f)
            check_derivative(f, terms, points)
            @test length(atans(terms)) == 1
        end
        @test center(only(atans(real_terms(1 // ((v - scale)^2 + 1))))) == scale
    end

    @testset "Residue degree limit" begin
        f = 1 // (v^3 + scale * v + 1)
        @test_throws SymbolicIntegration.NotImplementedError real_terms(f; max_residue_degree = 5)
        @test !isempty(real_terms(f; max_residue_degree = 6))
    end
end
