@testset "Risch integration of quadratic radicals" begin
    @variables x
    evaluate(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    cases = (
        ("positive radicand", 1 / sqrt(x^2 + 1), (-1.0e9, -1.0, 0.0, 1.0, 10.0)),
        ("split domain", 1 / sqrt(x^2 - 2x - 3), (-7.0, -2.0, 4.0, 9.0)),
        ("bounded domain", 1 / sqrt(-x^2 + 2x), (0.1, 0.75, 1.0, 1.25, 1.9)),
        ("irrational leading root", 1 / sqrt(2x^2 + 1), (-3.0, -0.5, 0.0, 0.5, 3.0)),
        ("irrational vertex root", 1 / sqrt(2 - x^2), (-1.3, -0.5, 0.0, 0.5, 1.3)),
        ("irrational bounded radicand with a denominator", 1 / (2 + sqrt(2 - x^2)), (-1.3, -0.5, 0.0, 0.5, 1.3)),
        ("positive half-integer power", (x^2 + 1)^(3 // 2), (-2.0, -0.5, 0.0, 0.5, 2.0)),
        (
            "mixed rational expression",
            (x + sqrt(x^2 + 1)) / (2 + sqrt((x - 1) * (x + 1) + 2)),
            (-4.0, -1.0, 0.0, 1.0, 4.0),
        ),
        ("rational coefficient radicand", sqrt((2 // 1) * x^2 + (-2 // 1) * x + 1), (-2.0, 0.0, 0.5, 2.0)),
        ("rational integer power in the radicand", 1 / sqrt(1 + (x - 2)^(2 // 1)), (-1.0, 2.0, 4.0)),
        ("rational integer denominator power", sqrt(x^2 + 1) / (x + 2)^(2 // 1), (-3.0, 0.0, 3.0)),
        ("negative rational integer power", sqrt(x^2 + 1) * (x + 2)^(-2 // 1), (-3.0, 0.0, 3.0)),
        (
            "negative rational integer power in the radicand",
            1 / sqrt(1 + (x + 1)^(-2 // 1) * (x^2 + 2x + 1) * x^2),
            (-3.0, 0.0, 3.0),
        ),
        ("nonreal residues", 1 / (1 + (x + sqrt(x^2 + 1) - 2)^2), (-3.0, 0.0, 1.0, 4.0)),
        ("irrational scale with nonreal residues", 1 / (1 + (x + sqrt(2x^2 + 1) - 2)^2), (-3.0, 0.0, 3.0)),
        ("negative half-integer power", (x^2 + 1)^(-3 // 2), (-2.0, -0.5, 0.0, 0.5, 2.0)),
        ("perfect square across its zero", sqrt(x^2 - 2x + 1), (-4.0, 0.9, 1.0, 1.1, 4.0)),
        ("reciprocal of a perfect square root", 1 / sqrt(2x^2 - 4x + 2), (-4.0, 0.9, 1.1, 4.0)),
        ("perfect square with an inactive pole", 1 / (x + sqrt(x^2 - 2x + 1)), (-4.0, 1 // 2, 1.0, 1.5, 4.0)),
        ("perfect square regular on the right", 1 / (x + sqrt(x^2)), (0.5, 1.0, 4.0)),
        ("perfect square regular on the left", 1 / (x - sqrt(x^2)), (-4.0, -1.0, -0.5)),
    )

    unsupported = (
        sqrt(-1 - x^2), sqrt(-x^2 + 2x - 1), cbrt(x^2 + 1), sqrt(x^2 + 1) + sqrt(x^2 - 1),
        1 / ((x + sqrt(x^2)) * (x - sqrt(x^2))),
        1 / ((sqrt(x^2 + 1) + x) * (sqrt(x^2 + 1) - x) - 1), sqrt((x^2 - 1) / (x^2 - 1)),
    )

    for use_algebraic_closure in (false, true), catch_errors in (false, true)
        method = RischMethod(; use_algebraic_closure, catch_errors)
        @testset "use_algebraic_closure=$use_algebraic_closure, catch_errors=$catch_errors" begin
            for (name, integrand, points) in cases
                @testset "$name" begin
                    result = integrate(integrand, x, method)
                    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                    @test isequal(collect(Symbolics.get_variables(result)), [Symbolics.unwrap(x)])
                    derivative = Symbolics.expand_derivatives(Differential(x)(result))
                    for point in points
                        primitive = evaluate(result, point)
                        value = evaluate(derivative, point)
                        @test primitive isa Real && isfinite(primitive)
                        @test value isa Real && value ≈ evaluate(integrand, point)
                    end
                end
            end
            @testset "Outside the real Euler substitutions" begin
                for integrand in unsupported
                    if catch_errors
                        @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, method)))
                    else
                        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
                    end
                end
            end
        end
    end

    method = RischMethod(catch_errors = false)
    @testset "Finite primitives at radicand zeros" begin
        for (integrand, interior) in ((sqrt(x^2 - 1), (-1.5, 1.5)), (sqrt(1 - x^2), (-0.5, 0.5)))
            result = integrate(integrand, x, method)
            @test all(point -> isfinite(evaluate(result, point)), (-1, 1))
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for point in interior
                @test evaluate(derivative, point) ≈ evaluate(integrand, point)
            end
        end

        result = integrate(1 / (x + sqrt(x^2 - 2x + 1)), x, method)
        step = 1 // 10_000
        @test (evaluate(result, 1) - evaluate(result, 1 - step)) / step ≈ 1
    end
end

@testset "Quadratic Euler primitive regressions" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    derivative(f) = Symbolics.expand_derivatives(Differential(x)(f))
    s = sqrt(1 + x^2)
    u = x + s
    r(t) = 2 / ((t - 2)^2 + 1) - 2 / ((t - 1)^2 + 1) - 4 / ((t - 3)^2 + 1) - 4 / ((t - 4)^2 + 1)

    @testset "Grouped conjugate residues" begin
        cases = (
            ("distinct roots", (1 + x / s) * r(u), BigFloat(3 // 4), -72 // 25),
            ("repeated root", r(x + sqrt(x^2)), BigFloat(1), -9 // 5),
        )
        for (label, integrand, point, expected) in cases, methods in ((), (RischMethod(),))
            @testset "$label $methods" begin
                primitive = integrate(integrand, x, methods...)
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
                result = value_at(primitive, point)
                @test result isa Real && isfinite(result)
                @test value_at(derivative(primitive), point) ≈ expected
            end
        end
    end

    @testset "Narrow positive logarithm arguments" begin
        widths = (1 // 10^16, 1 // 10^18)
        cases = (
            ("distinct roots", u, 1 + x / s, 2, (0.75, 0.750000003)),
            ("repeated root", sqrt(x^2), 1, 3, (3.0, 3.000000003)),
        )
        for (label, parameter, jacobian, center, (a, b)) in cases, width in widths
            @testset "$label $width" begin
                shifted = parameter - center
                integrand = jacobian * shifted / (shifted^2 + width)
                primitive = integrate(integrand, x, RischMethod())
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
                expected = setprecision(512) do
                    pa = value_at(shifted, BigFloat(a))
                    pb = value_at(shifted, BigFloat(b))
                    (log1p(pb^2 / width) - log1p(pa^2 / width)) / 2
                end
                fa, fb = value_at(primitive, a), value_at(primitive, b)
                @test all(t -> t isa Real && isfinite(t), (fa, fb))
                @test isapprox(fb - fa, expected; rtol = 1.0e-6)
            end
        end
    end

    @testset "Euler scales at increased precision" begin
        cases = (1 + x^2, 1 + 2x^2, 4 - x^2, 2 - x^2)
        for radicand in cases
            @testset "$radicand" begin
                integrand = 1 / sqrt(radicand)
                primitive = setprecision(256) do
                    integrate(integrand, x, RischMethod())
                end
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
                setprecision(512) do
                    point = BigFloat(1)
                    @test isapprox(value_at(derivative(primitive), point), value_at(integrand, point); rtol = 64eps(point))
                end
            end
        end
    end

    @testset "Repeated-root matching at increased precision" begin
        for a in (1, 2, 4)
            @testset "scale squared $a" begin
                integrand = 1 / (2 + sqrt(a * x^2))
                primitive = setprecision(256) do
                    integrate(integrand, x, RischMethod())
                end
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
                setprecision(512) do
                    h = BigFloat("1e-100")
                    scale = sqrt(BigFloat(a))
                    expected = log1p(scale * h / 2) / scale
                    at_root = value_at(primitive, zero(h))
                    @test iszero(at_root)
                    for side in (-1, 1)
                        increment = side * (value_at(primitive, side * h) - at_root)
                        @test isapprox(increment, expected; rtol = big"1e-45")
                    end
                end
            end
        end
    end
end

@testset "Euler primitive derivatives and increments" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    derivative(f) = Symbolics.expand_derivatives(Differential(x)(f))

    function check_primitive(f, points, integrand, increment; rtol)
        primitive = integrate(f, x, RischMethod())
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
        dprimitive = derivative(primitive)
        a, b = points
        setprecision(512) do
            for t in points
                expected = integrand(BigFloat(t))
                # Symmetric factors can leave roundoff when their derivatives cancel.
                atol = iszero(expected) ? eps(Float64) : 0
                @test isapprox(value_at(dprimitive, t), expected; rtol, atol)
            end
            fa, fb = value_at(primitive, a), value_at(primitive, b)
            @test all(t -> t isa Real && isfinite(t), (fa, fb))
            @test isapprox(fb - fa, increment(BigFloat(a), BigFloat(b)); rtol)
        end
    end

    @testset "Grouped logarithms" begin
        s = sqrt(1 + x^2)
        parameter(t) = t + sqrt(1 + t^2)
        for (a, center, width, step, power) in (
                (0.75, 2, 1 // 10^16, 1.0e-4, 4),
                (-0.75, 1 // 2, 1 // 10^20, 5.0e-5, 4),
                (-0.75, 1 // 2, 1 // 10^24, 3.0e-4, 6),
            )
            @testset "center=$center, power=$power" begin
                k = x + s - center
                f = (1 + x / s) * power * k^(power - 1) / (k^power + width)
                integrand(t) = (1 + t / sqrt(1 + t^2)) * power * (parameter(t) - center)^(power - 1) /
                    ((parameter(t) - center)^power + width)
                log_ratio(t) = log1p((parameter(t) - center)^power / width)
                check_primitive(f, (a, a + step), integrand, (l, r) -> log_ratio(r) - log_ratio(l); rtol = 1.0e-6)
            end
        end
    end

    @testset "Rational terms at repeated roots" begin
        for (scale, center, width, step, power) in (
                    (1, 3, 1 // 10^16, 1.0e-8, 2),
                    (2, 5, 1 // 10^12, 5.0e-7, 2),
                    (1, 3, 1 // 10^16, 1.0e-4, 4),
                ), side in (-1, 1)
            @testset "scale=$scale, power=$power, side=$side" begin
                q = sqrt(scale^2 * x^2) - center
                f = power * q^(power - 1) / (q^power + width)^2
                q_at(t) = scale * abs(t) - center
                p_at(t) = q_at(t)^power + width
                integrand(t) = power * q_at(t)^(power - 1) / p_at(t)^2
                increment(l, r) = (inv(p_at(l)) - inv(p_at(r))) / (side * scale)
                a = side * center / scale
                check_primitive(f, minmax(a, a + side * step), integrand, increment; rtol = 1.0e-6)
            end
        end
    end

    @testset "Algebraic residues counted once" begin
        function simpson(f, a, b)
            n = 512
            h = (b - a) / n
            return h / 3 * (f(a) + f(b) + sum(i -> (isodd(i) ? 4 : 2) * f(a + i * h), 1:(n - 1)))
        end
        for (radicand, multiplier, denominator, intervals) in (
                (t -> 1 + 2t^2, t -> 1, t -> 1 + t, ((-2.5, -2.1), (0.31, 0.57))),
                (t -> 1 + 3t^2, t -> 1, t -> 2 + t, ((-3.5, -3.1), (0.31, 0.57))),
                (t -> 3 + 2t + 5t^2, t -> 2 + 5t + t^2, t -> 1 + 4t - 7t^2, ((-1.5, -1.25), (1.25, 1.5))),
            )
            integrand(t) = multiplier(t) * sqrt(radicand(t)) / denominator(t)
            f = integrand(x)
            for points in intervals
                @testset "interval=$points" begin
                    check_primitive(f, points, integrand, (a, b) -> simpson(integrand, a, b); rtol = 1.0e-10)
                end
            end
        end
    end
end

@testset "Euler primitives over residue patterns" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    count_calls(op, t) = SymbolicUtils.iscall(t) ?
        (SymbolicUtils.operation(t) === op) + sum(a -> count_calls(op, a), SymbolicUtils.arguments(t); init = 0) : 0
    function simpson(f, a, b; n = 4096)
        h = (b - a) / n
        return h / 3 * (f(a) + f(b) + sum(i -> (isodd(i) ? 4 : 2) * f(a + i * h), 1:(n - 1)))
    end
    # Float64 endpoints round the Euler parameter by about 1e-16 relative.
    function check_primitive(primitive, integrand, intervals, increment)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
        dprimitive = Symbolics.derivative(primitive, x)
        for (a, b) in intervals
            for t in (a, b)
                @test isapprox(value_at(dprimitive, t), integrand(t); rtol = 1.0e-8)
            end
            expected = setprecision(() -> increment(big(a), big(b)), 512)
            fa, fb = value_at(primitive, a), value_at(primitive, b)
            @test all(t -> t isa Real && isfinite(t), (fa, fb))
            @test isapprox(fb - fa, expected; rtol = 1.0e-15 / (b - a))
        end
    end

    @testset "Residues in the Euler parameter" begin
        euler(t) = t + sqrt(1 + t^2)
        peak(c, w) = t -> 1 / ((t - c)^2 + w^2)
        # The Euler parameter is 2 at x = 3/4, between poles near 1 and 3.
        intervals = ((0.75, 0.750000003), (0.7, 0.8))
        patterns = (
            ("equal, separated", (w, t) -> peak(1, w)(t) + peak(3, w)(t)),
            ("equal, three poles", (w, t) -> peak(1, w)(t) + peak(3, w)(t) + peak(4, w)(t)),
            ("conjugate", (w, t) -> peak(1, w)(t)),
            ("distinct", (w, t) -> peak(1, w)(t) + 2peak(3, w)(t)),
            ("repeated", (w, t) -> peak(1, w)(t)^2 + peak(3, w)(t)^2),
            (
                (
                    "numerator degree $k", (w, t) -> t^k * peak(1, w)(t) * peak(3, w)(t),
                ) for k in 0:3
            )...,
        )
        for (label, rational) in patterns, w in (1 // 10^8, 1 // 2), methods in ((), (RischMethod(catch_errors = false),))
            @testset "$label, width $w, $methods" begin
                integrand(t) = (1 + t / sqrt(1 + t^2)) * rational(w, euler(t))
                primitive = integrate(integrand(x), x, methods...)
                check_primitive(primitive, integrand, intervals, (a, b) -> simpson(integrand, a, b))
            end
        end
    end

    @testset "Polynomial numerators over a power of a linear factor" begin
        for n in (2, 5, 9, 13)
            @testset "n=$n" begin
                closed_form(y) = (y^n - y + 1) / (y + 1)^(n + 1)
                g(y) = ((y + 1) * (n * y^(n - 1) - 1) - (n + 1) * (y^n - y + 1)) / (y + 1)^(n + 2)
                primitive = integrate(g(sqrt(x^2)), x, RischMethod(catch_errors = false))
                @test iszero(count_calls(SymbolicIntegration.algebraic_root_value, Symbolics.unwrap(primitive)))
                increment(a, b) = sign(b) * (closed_form(abs(b)) - closed_form(abs(a)))
                check_primitive(primitive, t -> g(abs(t)), ((-1.5, -0.5), (0.5, 1.5)), increment)
            end
        end
    end

    @testset "Residue degree limit" begin
        f = 1 / (1 + (x + sqrt(x^2 + 1) - 2)^2)
        @test !SymbolicIntegration.contains_int(
            Symbolics.unwrap(integrate(f, x, RischMethod(); max_radical_residue_degree = 2))
        )
        @test SymbolicIntegration.contains_int(
            Symbolics.unwrap(integrate(f, x, RischMethod(); max_radical_residue_degree = 1))
        )
        @test_throws SymbolicIntegration.NotImplementedError integrate(
            f, x, RischMethod(catch_errors = false); max_radical_residue_degree = 1
        )
    end
end

@testset "Euler rational terms at narrow repeated factors" begin
    @variables x s
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    # q(x), the point where q = 0, and the side of it to step to.
    branches = (
        ("|x| - 3, x > 0", sqrt(x^2) - 3, 3.0, 1),
        ("|x| - 3, x < 0", sqrt(x^2) - 3, -3.0, -1),
        ("x + sqrt(1 + x^2) - 3", x + sqrt(1 + x^2) - 3, 4 / 3, 1),
    )
    derivative_in_x(P, qx) = substitute(Symbolics.derivative(P, s), Dict(s => qx)) * Symbolics.derivative(qx, x)
    @testset "rational center, $label, k=$k, w=$w, j=$j" for (label, qx, x0, side) in branches,
            k in (1, 2, 4, 7), w in (1 // 10^12, 1 // 10^6, 1 // 2), j in (0, k, 2k)
        # The numerator s^j vanishes to order j at the peak of width sqrt(w).
        P = s^j / ((s^2 + w)^k * (s^2 + 1))
        integrand = derivative_in_x(P, qx)
        F = integrate(integrand, x, RischMethod(catch_errors = false))
        a, b = minmax(x0, x0 + side * 1.0e-6)
        fa, fb, dfb = value_at(F, a), value_at(F, b), value_at(Symbolics.derivative(F, x), b)
        increment, slope = setprecision(512) do
            P_at(t) = Symbolics.value(substitute(P, Dict(s => value_at(qx, big(t))); fold = Val(true)))
            P_at(b) - P_at(a), value_at(integrand, big(b))
        end
        @test all(isfinite, (fa, fb, dfb))
        # The O(1) integration constant limits 256-bit increments to about 1e-77 absolute.
        @test isapprox(fb - fa, increment; rtol = 1.0e-6, atol = 1.0e-60)
        @test isapprox(dfb, slope; rtol = 1.0e-6, atol = 1.0e-60)
    end
    @testset "quartic center, $label, k=$k" for (label, qx, _, _) in branches, k in (1, 3)
        g = s^2 + 2s - 1
        integrand = derivative_in_x(g^(2k) / ((g^2 + 1 // 10^12)^k * (s^2 + 1)), qx)
        @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, RischMethod())))
        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, RischMethod(catch_errors = false))
    end
end

@testset "Euler primitives at shifted vertices" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    nodes, weights = setprecision(256) do
        n = 20
        legendre(t) = foldl(((p0, p1), k) -> (p1, ((2k - 1) * t * p1 - (k - 1) * p0) / k), 2:n; init = (one(t), t))
        ts = map(1:n) do i
            t = cospi(big(4i - 1) / (4n + 2))
            for _ in 1:10
                p0, p1 = legendre(t)
                t -= p1 / (n * (t * p1 - p0) / (t^2 - 1))
            end
            t
        end
        ts, map(t -> 2 * (1 - t^2) / (n * legendre(t)[1])^2, ts)
    end
    gauss(g, lo, hi) = (hi - lo) / 2 * sum(w * g((hi + lo) / 2 + (hi - lo) / 2 * t) for (t, w) in zip(nodes, weights))
    function quadrature(g, lo, hi, whole = gauss(g, lo, hi))
        mid = (lo + hi) / 2
        left, right = gauss(g, lo, mid), gauss(g, mid, hi)
        abs(left + right - whole) <= 1.0e-40 * abs(whole) + 1.0e-60 && return left + right
        return quadrature(g, lo, mid, left) + quadrature(g, mid, hi, right)
    end
    # Integrands in x, the shift s = x - center, and the root r of a*s^2 + v; the flag marks
    # integrands that are regular at the center.
    shapes = (
        ("1/sqrt(Q)", (x, s, r) -> 1 / r, true),
        ("sqrt(Q)", (x, s, r) -> r, true),
        ("x/sqrt(Q)", (x, s, r) -> x / r, true),
        ("(x - center)^2/sqrt(Q)", (x, s, r) -> s^2 / r, true),
        ("Q^(-3/2)", (x, s, r) -> 1 / r^3, true),
        ("Q^(3/2)", (x, s, r) -> r^3, true),
        ("1/(1 + sqrt(Q))", (x, s, r) -> 1 / (1 + r), true),
        ("1/((x - center) sqrt(Q))", (x, s, r) -> 1 / (s * r), false),
    )
    # Intervals in units of the half-width sqrt(v/|a|) from the center.
    positive_sides = (
        ("at the vertex", 1.0e-6, 1.0e-3), ("above", 0.01, 1.0), ("below", -1.0, -0.01),
        ("far below", -1.0e9, -0.9e9), ("far above", 1.1e6, 1.2e6), ("across", -0.5, 0.7),
    )
    negative_sides = (
        ("at the vertex", 1.0e-6, 1.0e-3), ("above", 0.1, 0.5), ("below", -0.9, -0.5),
        ("near the left zero", -0.999, -0.99), ("near the right zero", 0.99, 0.999), ("across", -0.5, 0.7),
    )
    for a in (1, 2, 1 // 9, -1, -3), center in (0, 1 // 3, 10^4, -10^6), height in (1 // 10^8, 1, 10^6)
        a, center, height = Rational{BigInt}.((a, center, height))
        v = abs(a) * height
        root = sqrt(a * x^2 - 2a * center * x + (a * center^2 + v))
        width = setprecision(() -> sqrt(big(height)), 256)
        for (label, g, regular_at_center) in shapes
            F = integrate(g(x, x - center, root), x, RischMethod(catch_errors = false))
            dF = Symbolics.derivative(F, x)
            @testset "a=$a, center=$center, height=$height, $label, $side" for (side, lo, hi) in (a > 0 ? positive_sides : negative_sides)
                side == "across" && !regular_at_center && continue
                xa, xb = Float64.(center .+ (lo, hi) .* width)
                fa, fb = value_at(F, xa), value_at(F, xb)
                slopes = (value_at(dF, xa), value_at(dF, xb))
                increment, expected_slopes, slope_scales = setprecision(256) do
                    s(t) = a > 0 ? width * sinh(t) : width * sin(t)
                    ds(t) = a > 0 ? width * cosh(t) : width * cos(t)
                    t(z) = a > 0 ? asinh((big(z) - center) / width) : asin((big(z) - center) / width)
                    f(z) = g(z, z - center, sqrt(a * (z - center)^2 + v))
                    scale(z) = sum(term -> abs(value_at(term, big(z))), Symbolics.terms(Symbolics.unwrap(dF)))
                    quadrature(τ -> f(center + s(τ)) * ds(τ), t(xa), t(xb)), f.(big.((xa, xb))), scale.((xa, xb))
                end
                @test all(isfinite, (fa, fb, slopes...))
                @test isapprox(fb - fa, increment; rtol = 1.0e-12)
                # Near the zeros of a bounded radicand the derivative's terms cancel each other,
                # so each term may carry Float64 rounding of powers of x.
                for (slope, expected, scale) in zip(slopes, expected_slopes, slope_scales)
                    @test isapprox(slope, expected; rtol = 1.0e-12, atol = 1.0e-14 * scale)
                end
            end
        end
    end

    # Radicands a*((x - center)^2 - e) with real zeros center ± sqrt(e), exact when e is a
    # rational square. Points are Float64 values of the real domain, starting at the first
    # value on the domain side of each zero.
    split_shapes = filter(((label, _, _),) -> label ∉ ("Q^(-3/2)", "1/((x - center) sqrt(Q))"), shapes)
    toward(t, side) = side > 0 ? nextfloat(t) : prevfloat(t)
    first_inside(z, side) = (t = Float64(z); (side > 0 ? t < z : t > z) ? toward(t, side) : t)
    exact_sqrt(q) = all(n -> isqrt(n)^2 == n, (numerator(q), denominator(q))) ?
        isqrt(numerator(q)) // isqrt(denominator(q)) : nothing
    for a in (1, 3, 1 // 9, -1, -3), (center, e) in (
                (1 // 3, 4 // 9), (1 // 2, 1 // 4), (0, 1), (0, 10^12), (10^4, 1 // 2^40), (10^4, 1 // 10^8),
                (0, 97 // 100), (-10^6, 2), (1 // 3, 2 // 10^12), (10^4, 3 * 10^10),
            )
        a, center, e = Rational{BigInt}.((a, center, e))
        root = sqrt(a * x^2 - 2a * center * x + a * (center^2 - e))
        low, high = setprecision(512) do
            w = something(exact_sqrt(e), sqrt(big(e)))
            (center - w, center + w)
        end
        width = setprecision(() -> sqrt(big(e)), 256)
        # Each zero with the direction into the domain, and offsets from it in units of the width.
        ends = a > 0 ? ((low, -1), (high, 1)) : ((low, 1), (high, -1))
        offsets = a > 0 ? ((1.0e-6, 0.3), (1.0e-3, 2.0), (1.0e6, 1.1e6)) : ((1.0e-6, 0.3), (1.0e-3, 1.0))
        intervals = mapreduce(vcat, ends) do (z, side)
            b0 = first_inside(z, side)
            at(d) = (t = Float64(z + side * d * width); side > 0 ? max(b0, t) : min(b0, t))
            b1 = toward(b0, side)
            b2 = toward(b1, side)
            near = [(b0, b1), (b1, b2), (b0, b2)]
            far = [(b0, at(hi)) for (_, hi) in offsets]
            interior = [(at(lo), at(hi)) for (lo, hi) in offsets]
            [(z, side, minmax(p...)) for p in vcat(near, far, interior)]
        end
        for (label, g, _) in split_shapes
            F = integrate(g(x, x - center, root), x, RischMethod(catch_errors = false))
            @testset "a=$a, center=$center, e=$e, $label, $p" for (z, side, p) in intervals
                fa, fb = value_at(F, p[1]), value_at(F, p[2])
                @test all(isfinite, (fa, fb))
                # x = z + side*2w*sinh(τ/2)^2 for a > 0 and z + side*2w*sin(τ/2)^2 for a < 0.
                increment = setprecision(256) do
                    s(τ) = side * width * (a > 0 ? cosh(τ) : -cos(τ))
                    r(τ) = sqrt(abs(a) * e) * (a > 0 ? sinh(τ) : sin(τ))
                    t(y) = (q = sqrt(side * (big(y) - z) / 2width); 2 * (a > 0 ? asinh(q) : asin(q)))
                    quadrature(τ -> g(center + s(τ), s(τ), r(τ)) * side * width * (a > 0 ? sinh(τ) : sin(τ)), t.(p)...)
                end
                # Each value is accurate to Float64 rounding of its terms, which bounds increments
                # over a few ulps next to a zero.
                scale = sum(term -> sum(t -> abs(value_at(term, t)), p), Symbolics.terms(Symbolics.unwrap(F)))
                @test isapprox(fb - fa, increment; rtol = 1.0e-12, atol = eps() * scale)
            end
        end
    end
end
