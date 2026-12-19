import Nemo

@testset "[Risch] Euler parameter primitives" begin
    @variables u
    QQBar = Nemo.algebraic_closure(Nemo.QQ)
    _, t = Nemo.polynomial_ring(Nemo.QQ, :t)
    _, v = Nemo.polynomial_ring(QQBar, :v)
    scale = sqrt(QQBar(2))

    value_at(f, point) = Symbolics.value(substitute(f, Dict(u => point); fold = Val(true)))
    count_calls(op, e) = SymbolicUtils.iscall(e) ?
        (SymbolicUtils.operation(e) === op) + sum(a -> count_calls(op, a), SymbolicUtils.arguments(e); init = 0) : 0
    numeric(c) = BigFloat(Nemo.ArbField(precision(BigFloat))(c))
    evaluate(p, point) = foldl((acc, i) -> numeric(Nemo.coeff(p, i)) + point * acc, Nemo.degree(p):-1:0; init = zero(point))
    integrand(f, point) = evaluate(Nemo.numerator(f), point) / evaluate(Nemo.denominator(f), point)

    function primitive(f; max_residue_degree = 4)
        F = SymbolicIntegration.euler_primitive(f, Symbolics.unwrap(u); max_residue_degree)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        return F
    end

    # Increments and slopes of the primitive at Float64 points against a 1024-bit reference.
    function check_increment(F, increment, slope, a, b; rtol)
        fa, fb, dfb = value_at(F, a), value_at(F, b), value_at(Symbolics.derivative(F, u), b)
        expected_increment, expected_slope = setprecision(() -> (increment(big(a), big(b)), slope(big(b))), 1024)
        @test all(x -> x isa Real && isfinite(x), (fa, fb, dfb))
        @test isapprox(fb - fa, expected_increment; rtol)
        @test isapprox(dfb, expected_slope; rtol)
    end

    @testset "Grouped conjugate residues" begin
        peak(c) = 1 // ((t - c)^2 + 1)
        f = 2 * peak(2) - 2 * peak(1) - 4 * peak(3) - 4 * peak(4)
        F = primitive(f)
        @test isfinite(value_at(F, BigFloat(2)))
        @test value_at(Symbolics.derivative(F, u), BigFloat(2)) ≈ -9 // 5
    end

    # At 53 bits, the expanded square u^2 - 4u + 4 would cancel to a few digits.
    @testset "Narrow logarithm arguments, width $width" for width in (1 // 10^14, 1 // 10^16)
        F = primitive((t - 2) // ((t - 2)^2 + width))
        a, b = setprecision(() -> (BigFloat(2), BigFloat(2) + BigFloat(1) / 10^7), 53)
        setprecision(53) do
            check_increment(
                F, (a, b) -> (log1p((b - 2)^2 / width) - log1p((a - 2)^2 / width)) / 2,
                b -> (b - 2) / ((b - 2)^2 + width), a, b; rtol = 1.0e-12
            )
        end
    end

    @testset "Numerator with a zero of order $n" for n in (3, 24)
        G(x) = big(10)^71 * (x - 2)^n / (x + 1)^(n + 1)
        f = big(10)^71 * (t - 2)^(n - 1) * (3n + 2 - t) // (t + 1)^(n + 2)
        check_increment(
            primitive(f), (a, b) -> G(b) - G(a), b -> integrand(f, b), 2.002, 2.003; rtol = 1.0e-10
        )
    end

    @testset "Polynomial numerator over a power of a linear factor, n=$n" for n in (2, 5, 9, 13)
        G(x) = (x^n - x + 1) / (x + 1)^(n + 1)
        f = ((t + 1) * (n * t^(n - 1) - 1) - (n + 1) * (t^n - t + 1)) // (t + 1)^(n + 2)
        F = primitive(f)
        @test iszero(count_calls(SymbolicIntegration.algebraic_root_value, Symbolics.unwrap(F)))
        check_increment(F, (a, b) -> G(b) - G(a), b -> integrand(f, b), 0.5, 1.5; rtol = 1.0e-12)
    end

    @testset "Denominator of degree $n" for n in (5, 7)
        G(x) = 1 / (x^n + x + 1)
        f = -(n * t^(n - 1) + 1) // (t^n + t + 1)^2
        check_increment(primitive(f), (a, b) -> G(b) - G(a), b -> integrand(f, b), 1.0, 1.25; rtol = 1.0e-10)
    end

    @testset "Repeated narrow quadratic in a rational denominator" begin
        width = 1 // 10^16
        q = (2t + 1)^3 * ((t - 2)^2 + width)^2
        G(x) = inv((2x + 1)^3 * ((x - 2)^2 + width)^2)
        f = -Nemo.derivative(q) // q^2
        setprecision(53) do
            a, b = BigFloat(2), BigFloat(2.00000001)
            check_increment(primitive(f), (a, b) -> G(b) - G(a), b -> integrand(f, b), a, b; rtol = 1.0e-12)
        end
    end

    @testset "Rational primitives avoid denominator roots" begin
        roots() = error("A rational primitive does not need denominator roots")
        for q in (t^16 + t + 1, v^16 + v + 2, v^7 + v + scale)
            f = -Nemo.derivative(q) // q^2
            rendered = SymbolicIntegration.substitute_euler(1 // q, Symbolics.unwrap(u), roots)
            @test isapprox(value_at(rendered, 1.0), inv(evaluate(q, big(1.0))); rtol = 1.0e-12)
            terms = SymbolicIntegration.IntegrateRationalFunction(
                f; max_residue_degree = 4, denominator_roots = roots
            )
            F = sum(
                term -> SymbolicIntegration.substitute_euler(term, Symbolics.unwrap(u), roots),
                terms; init = 0
            )
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
            check_increment(
                F, (a, b) -> inv(evaluate(q, b)) - inv(evaluate(q, a)),
                b -> integrand(f, b), 1.0, 1.25; rtol = 1.0e-12
            )
            @test isapprox(
                value_at(Symbolics.derivative(F, u), 1.0),
                setprecision(() -> integrand(f, big(1.0)), 1024); rtol = 1.0e-12
            )
        end
    end

    @testset "Vertex-centered and repeated quadratic denominators avoid denominator roots" begin
        roots() = error("A rational primitive does not need denominator roots")
        for (q, a, b, rtol) in (
                (t^2 - 2, 2.0, 2.5, 1.0e-12),
                (v^2 - 2, 2.0, 2.5, 1.0e-12),
                ((v - scale)^2 - 1 // 10^16, 2.0, 2.5, 1.0e-12),
                (((v - scale)^2 + 1 // 10^16)^2 * (v + 1)^2, 1.5, 2.0, 1.0e-12),
            )
            f = -Nemo.derivative(q) // q^2
            rendered = SymbolicIntegration.substitute_euler(1 // q, Symbolics.unwrap(u), roots)
            @test isapprox(value_at(rendered, b), inv(evaluate(q, big(b))); rtol)
            F = primitive(f)
            check_increment(
                F, (lo, hi) -> inv(evaluate(q, hi)) - inv(evaluate(q, lo)),
                x -> integrand(f, x), a, b; rtol
            )
        end
    end

    @testset "Irrational coefficients at increased precision" begin
        for f in (1 // (scale * v^2 + 1), 1 // ((v - scale)^2 + 1))
            F = setprecision(() -> primitive(f), 256)
            setprecision(512) do
                point = BigFloat(1)
                @test isapprox(value_at(Symbolics.derivative(F, u), point), integrand(f, point); rtol = 64eps(point))
            end
        end
    end

    @testset "Residue degree limit" begin
        f = 1 // (t^2 + 1)
        @test_throws SymbolicIntegration.NotImplementedError primitive(f; max_residue_degree = 1)
        @test !isempty(string(primitive(f; max_residue_degree = 2)))
    end
end
