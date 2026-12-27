import Nemo

@testset "Risch integration of quadratic radicals" begin
    @variables x
    evaluate(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    cases = (
        ("positive radicand", 1 / sqrt(x^2 + 1), (-1.0e9, -1.0, 0.0, 1.0, 10.0)),
        ("irrational leading root", 1 / sqrt(2x^2 + 1), (-3.0, -0.5, 0.0, 0.5, 3.0)),
        ("positive half-integer power", (x^2 + 1)^(3 // 2), (-2.0, -0.5, 0.0, 0.5, 2.0)),
        (
            "mixed rational expression",
            (x + sqrt(x^2 + 1)) / (2 + sqrt((x - 1) * (x + 1) + 2)),
            (-4.0, -1.0, 0.0, 1.0, 4.0),
        ),
        ("rational coefficient radicand", sqrt((2 // 1) * x^2 + (-2 // 1) * x + 1), (-2.0, 0.0, 0.5, 2.0)),
        ("rational integer power in the radicand", 1 / sqrt(1 + (x - 2)^(2 // 1)), (-1.0, 2.0, 4.0)),
        ("rational integer denominator power", sqrt(x^2 + 1) / (x^2 + 2)^(2 // 1), (-3.0, 0.0, 3.0)),
        ("negative rational integer power", sqrt(x^2 + 1) * (x^2 + 2)^(-2 // 1), (-3.0, 0.0, 3.0)),
        (
            "negative rational integer power in the radicand",
            1 / sqrt(1 + (x + 1)^(-2 // 1) * (x^2 + 2x + 1) * x^2),
            (-3.0, 0.0, 3.0),
        ),
        ("nonreal residues", 1 / (1 + (x + sqrt(x^2 + 1) - 2)^2), (-3.0, 0.0, 1.0, 4.0)),
        ("irrational scale with nonreal residues", 1 / (1 + (x + sqrt(2x^2 + 1) - 2)^2), (-3.0, 0.0, 3.0)),
        ("negative half-integer power", (x^2 + 1)^(-3 // 2), (-2.0, -0.5, 0.0, 0.5, 2.0)),
        ("perfect square across its zero", sqrt(x^2 - 2x + 1), (-4.0, 0.9, 1.0, 1.1, 4.0)),
        ("perfect square with an inactive pole", 1 / (x + sqrt(x^2 - 2x + 1)), (-4.0, 1 // 2, 1.0, 1.5, 4.0)),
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

    @testset "Repeated complex poles at the matching point" begin
        setprecision(256) do
            s = sqrt(x^2 - 2x + 1)
            integrand(q) = 1 / (x + s) + (q^2 + (x + s - 1)^2)^(-8)
            f = integrand(1 // 10^6)
            for meth in ((), (RischMethod(),))
                @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(f, x, meth...)))
            end
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))

            q = 1 // 10
            A = (big(1) // big(2)^15 - big(1) // big(4)^15) / 30
            lower = log(BigFloat(5) / 3) / 2 + (1 - 2q^2) * A
            upper = log(BigFloat(5) / 3) / 2 + A
            for meth in ((), (RischMethod(),), (RischMethod(catch_errors = false),))
                F = integrate(integrand(q), x, meth...)
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
                compiled = Symbolics.build_function(F, x; expression = Val(false))
                for value in (t -> evaluate(F, t), compiled)
                    increment = value(big(3)) - value(big(2))
                    @test lower < increment < upper
                end
            end
        end
    end

    method = RischMethod(catch_errors = false)
    @testset "Perfect square at its zero" begin
        result = integrate(1 / (x + sqrt(x^2 - 2x + 1)), x, method)
        step = 1 // 10_000
        @test (evaluate(result, 1) - evaluate(result, 1 - step)) / step ≈ 1
    end

    s = sqrt(x^2 - 2x + 1)
    @testset "$reason" for (reason, integrand) in (
            ("Large branch-matching offset", 1 / (x + s) + (s + 1 // 10^6)^(-16)),
            ("Unequal one-sided limits at the vertex", 1 / (x + s) + s / (x - 1)),
        )
        @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, RischMethod())))
        @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x)))
        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
    end
end

@testset "Quadratic radicand classes" begin
    @variables x
    evaluate(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    # Radicand, whether RischMethod integrates 1/sqrt(Q) and sqrt(Q)/(1 + x^2), and a point
    # of the domain; 1/sqrt(Q) is singular at a repeated zero.
    classes = (
        ("two zeros, a > 0, rational", x^2 - 2x - 3, (false, false), nothing),
        ("two zeros, a > 0, irrational", x^2 - 2, (false, false), nothing),
        ("two zeros, a < 0, rational", -x^2 + 2x, (false, false), nothing),
        ("two zeros, a < 0, irrational", 2 - x^2, (false, false), nothing),
        ("no zero, a > 0, rational scale", x^2 + 2x + 5, (true, true), 0.5),
        ("no zero, a > 0, irrational scale", 2x^2 + 1, (true, true), 0.5),
        ("no zero, a < 0", -x^2 - 1, (false, false), nothing),
        ("repeated zero, a > 0", x^2 - 2x + 1, (false, true), 2.0),
        ("repeated zero, a < 0", -x^2 + 2x - 1, (false, false), nothing),
        ("repeated zero, center not a binary float", 9x^2 - 6x + 1, (false, false), nothing),
        ("no zero, binary center, narrow vertex", x^2 - 2x + (1 + 1 // big(10)^300), (true, false), 1.5),
        ("no zero, center not a binary float, wide vertex", x^2 - 2x / 3 + (1 // 9 + 1 // 10^8), (true, false), 0.5),
        (
            "no zero, center not a binary float, narrow vertex", x^2 - 2x / 3 + (1 // 9 + 1 // big(10)^30),
            (false, false), nothing,
        ),
        ("constant", (x^2 - 1) / (x^2 - 1), (false, false), nothing),
    )
    @testset "$label, $shape, catch_errors=$catch_errors" for (label, radicand, supports, point) in classes,
            (shape, integrand, supported) in zip(
                ("1/sqrt(Q)", "sqrt(Q)/(1 + x^2)"), (1 / sqrt(radicand), sqrt(radicand) / (1 + x^2)), supports
            ),
            catch_errors in (false, true)
        method = RischMethod(; catch_errors)
        if supported
            result = integrate(integrand, x, method)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            @test evaluate(derivative, point) ≈ evaluate(integrand, point)
        elseif catch_errors
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, method)))
        else
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
        end
    end
end

@testset "Radicands without real zeros across vertex sizes and precisions" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    # Integrands, primitives and their logarithm coefficients in s = x - center and
    # r = sqrt(a*s^2 + v).
    shapes = (
        ("1/sqrt(Q)", (s, r, a, v) -> 1 / r, (s, r, a, v) -> asinh(sqrt(a / v) * s) / sqrt(a), (a, v) -> 1 / sqrt(a)),
        (
            "sqrt(Q)", (s, r, a, v) -> r, (s, r, a, v) -> (s * r + v / sqrt(a) * asinh(sqrt(a / v) * s)) / 2,
            (a, v) -> v / (2sqrt(a)),
        ),
    )
    # (center, e) with v/a = 10^e; a center that is not a binary float needs a wide vertex.
    vertices = vcat(
        [(c, e) for c in (0, 1, -10^4) for e in (-300, -30, 0, 30, 200)], [(1 // 3, e) for e in (-8, 0, 30)]
    )
    @testset "a=$a, center=$center, v/a=1e$e, $label" for a in (1, 2), (center, e) in vertices, (label, g, G, k) in shapes
        a, center = Rational{BigInt}(a), Rational{BigInt}(center)
        v = a * (big(10) // 1)^e
        radicand = a * x^2 - 2a * center * x + (a * center^2 + v)
        F = integrate(g(x - center, sqrt(radicand), a, v), x, RischMethod(catch_errors = false))
        dF = Symbolics.derivative(F, x)
        exact(p) = (s = big(p) - center; r = sqrt(a * s^2 + v); (G(s, r, a, v), g(s, r, a, v)))
        offset = setprecision(() -> value_at(F, big(center)) - first(exact(center)), 4096)
        for precision in (53, 64, 256)
            T = precision == 53 ? Float64 : BigFloat
            tol = 2.0^(1 - precision)
            # Rounding the center perturbs x - center by up to tol*|center|.
            shift = Float64(center) == center ? 0.0 : Float64(tol * abs(center) / sqrt(v / a))
            values = setprecision(max(precision, 256)) do
                h, c = sqrt(BigFloat(v / a)), BigFloat(center)
                setprecision(() -> T.((c, nextfloat(T(c)), nextfloat(T(c), 4), c - h, c + h, c + 1000h)), precision)
            end
            # Float64 points evaluate with the default BigFloat precision.
            points, Fs, dFs, scales = setprecision(T === Float64 ? 256 : precision) do
                terms = Symbolics.terms(Symbolics.unwrap(F))
                values, value_at.(Ref(F), values), value_at.(Ref(dF), values),
                    map(p -> sum(t -> abs(value_at(t, p)), terms), values)
            end
            reference = setprecision(() -> map(p -> exact(p) .+ (offset, 0), points), 4096)
            @test all(isfinite, Fs) && all(isfinite, dFs)
            for (dFp, (_, fp)) in zip(dFs, reference)
                @test isapprox(dFp, fp; rtol = 64tol + shift)
            end
            # Increments allow for rounding of the two primitive values, whose logarithm has an
            # absolute rounding error of tol times its coefficient.
            for (i, j) in ((1, 2), (1, 3), (4, 5), (5, 6))
                @test isapprox(
                    Fs[j] - Fs[i], first(reference[j]) - first(reference[i]);
                    rtol = 64tol + shift, atol = 8tol * (scales[i] + scales[j] + 2k(a, v))
                )
            end
        end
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
        widths = (1 // 10^10, 1 // 10^11)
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
        cases = (1 + x^2, 1 + 2x^2)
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
                    (1, 3, 1 // 10^10, 1.0e-6, 2),
                    (2, 5, 1 // 10^10, 5.0e-6, 2),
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
                (t -> 1 + 2t^2, t -> 1, t -> 1 + t^2, ((-2.5, -2.1), (0.31, 0.57))),
                (t -> 1 + 3t^2, t -> 1, t -> 2 + t + t^2, ((-3.5, -3.1), (0.31, 0.57))),
                (t -> 3 + 2t + 5t^2, t -> 2 + 5t + t^2, t -> 1 + 4t + 7t^2, ((-1.5, -1.25), (1.25, 1.5))),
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
        for (label, rational) in patterns, w in (1 // 10^5, 1 // 2), methods in ((), (RischMethod(catch_errors = false),))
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

@testset "Declined quadratic fallback runs once" begin
    active_project = Base.active_project()
    project_root = active_project === nothing ? dirname(dirname(dirname(@__DIR__))) : dirname(active_project)
    child_code = """
    using SymbolicIntegration, Symbolics
    @variables x
    calls = Ref(0)
    function SymbolicIntegration.integrate_quadratic_radicals(
            f::SymbolicUtils.BasicSymbolic, variable::SymbolicUtils.BasicSymbolic;
            max_residue_degree::Integer
        )
        calls[] += 1
        return invoke(
            SymbolicIntegration.integrate_quadratic_radicals, Tuple{Any, Any},
            f, variable; max_residue_degree
        )
    end
    integrand = inv((x + sqrt(x^2 + 1))^4 + 1 // big(10)^16)
    result = integrate(integrand, x, RischMethod())
    println("DEFAULT_CALLS=", calls[])
    println("DEFAULT_DECLINED=", SymbolicIntegration.contains_int(Symbolics.unwrap(result)))
    calls[] = 0
    strict_threw = Ref(false)
    try
        integrate(integrand, x, RischMethod(catch_errors = false))
    catch err
        strict_threw[] = err isa SymbolicIntegration.NotImplementedError
    end
    println("STRICT_CALLS=", calls[])
    println("STRICT_THREW=", strict_threw[])
    """
    mktempdir() do dir
        script = joinpath(dir, "child.jl")
        write(script, child_code)
        out_path = joinpath(dir, "stdout.txt")
        err_path = joinpath(dir, "stderr.txt")
        cmd = `$(Base.julia_cmd()) --startup-file=no --project=$(project_root) $(script)`
        out_io = open(out_path, "w")
        err_io = open(err_path, "w")
        proc = run(pipeline(cmd; stdout = out_io, stderr = err_io); wait = false)
        close(out_io)
        close(err_io)
        timedwait(() -> process_exited(proc), 180.0; pollint = 0.5)
        timed_out = !process_exited(proc)
        if timed_out
            kill(proc)
            wait(proc)
        end
        output = read(out_path, String)
        @test !timed_out
        @test success(proc)
        @test occursin("DEFAULT_CALLS=1", output)
        @test occursin("DEFAULT_DECLINED=true", output)
        @test occursin("STRICT_CALLS=1", output)
        @test occursin("STRICT_THREW=true", output)
    end
end

@testset "Euler rational terms at repeated poles" begin
    @variables x s
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    derivative_in_x(P, qx) = substitute(Symbolics.derivative(P, s), Dict(s => qx)) * Symbolics.derivative(qx, x)
    # Integrates the derivative of P(q(x)) and returns whether it was accepted; an accepted
    # primitive must match the increment of P and the integrand at Float64 points.
    function accurate_or_declined(P, qx, a, b; vertex_parameter = nothing)
        if vertex_parameter !== nothing
            # Remove the slope at the vertex while preserving the poles.
            slope = Symbolics.value(substitute(Symbolics.derivative(P, s), Dict(s => big(vertex_parameter)); fold = Val(true)))
            P -= slope * (s - vertex_parameter)
        end
        integrand = derivative_in_x(P, qx)
        F = try
            integrate(integrand, x, RischMethod(catch_errors = false))
        catch e
            e isa SymbolicIntegration.NotImplementedError || rethrow()
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, RischMethod())))
            return false
        end
        fa, fb, dfb = value_at(F, a), value_at(F, b), value_at(Symbolics.derivative(F, x), b)
        increment, slope = setprecision(1024) do
            P_at(t) = Symbolics.value(substitute(P, Dict(s => value_at(qx, big(t))); fold = Val(true)))
            P_at(b) - P_at(a), value_at(integrand, big(b))
        end
        @test all(isfinite, (fa, fb, dfb))
        # The O(1) integration constant limits 256-bit increments to about 1e-77 absolute.
        @test isapprox(fb - fa, increment; rtol = 1.0e-6, atol = 1.0e-60)
        @test isapprox(dfb, slope; rtol = 1.0e-6, atol = 1.0e-60)
        return true
    end

    # q(x), the point where q = 0, the side to step to, and q at the vertex if present.
    branches = (
        ("|x| - 3, x > 0", sqrt(x^2) - 3, 3.0, 1, -3),
        ("|x| - 3, x < 0", sqrt(x^2) - 3, -3.0, -1, -3),
        ("x + sqrt(1 + x^2) - 3", x + sqrt(1 + x^2) - 3, 4 / 3, 1, nothing),
        ("sqrt(1 + x^2) - 3, x > 0", sqrt(1 + x^2) - 3, sqrt(8.0), 1, nothing),
    )
    @testset "narrow pair, $label, k=$k, w=$w, j=$j" for (label, qx, x0, side, vertex_parameter) in branches,
            k in (1, 2, 4, 7), w in (1 // 10^10, 1 // 10^6, 1 // 2), j in (0, k, 2k)
        # The numerator s^j vanishes to order j at the peak of width sqrt(w).
        accepted = accurate_or_declined(s^j / ((s^2 + w)^k * (s^2 + 1)), qx, minmax(x0, x0 + side * 1.0e-6)...; vertex_parameter)
        w == 1 // 2 && @test accepted
        w == 1 // 10^10 && k >= 4 && @test !accepted
    end
    # Clustered real poles outside the range of the Euler parameter.
    @testset "inactive real poles, k=$k" for k in (7, 9)
        P = 1 / ((s + 1)^k * (s + 1 + 1 // 2^17)^k)
        @test accurate_or_declined(P, x + sqrt(1 + x^2), -0.25, 0.5)
        @test accurate_or_declined(P, sqrt(x^2), 0.125, 0.25; vertex_parameter = 0)
        @test accurate_or_declined(P, sqrt(x^2), -0.25, -0.125; vertex_parameter = 0)
    end
    # Closely spaced poles at negative values of the substituted radical.
    u = sqrt(1 + x^2)
    function accurate_rational_in_radical(f, a, b)
        F = try
            integrate(f, x, RischMethod(catch_errors = false))
        catch e
            e isa SymbolicIntegration.NotImplementedError || rethrow()
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(f, x, RischMethod())))
            return false
        end
        reference = setprecision(256) do
            g(t) = value_at(f, big(t))
            n = 2000
            h = (big(b) - big(a)) / n
            sum(g(a + i * h) * (i == 0 || i == n ? 1 : iseven(i) ? 2 : 4) for i in 0:n) * h / 3
        end
        increment = value_at(F, b) - value_at(F, a)
        @test isapprox(increment, reference; rtol = 1.0e-6)
        @test isapprox(value_at(Symbolics.derivative(F, x), b), value_at(f, b); rtol = 1.0e-6)
        @test isapprox(value_at(Symbolics.derivative(F, x), -b), value_at(f, -b); rtol = 1.0e-6)
        @test isapprox(value_at(F, -b) - value_at(F, -a), reference; rtol = 1.0e-6)
        return true
    end
    @testset "negative clustered poles of sqrt(1 + x^2), k=$k, w=$w" for k in (1, 2, 3), w in (1 // 10^6, 1 // 10^3)
        f = x / ((1 + u)^k * (1 + w + u)^k)
        @test SymbolicIntegration.integrate_factor_substitution(Symbolics.unwrap(f), Symbolics.unwrap(x); max_residue_degree = 4) === nothing
        accepted = accurate_rational_in_radical(f, 0.5, 0.75)
        k == 3 && w == 1 // 10^6 ? (@test !accepted) : (@test accepted)
    end
    # A single negative pole keeps the exact rational primitive.
    for f in (x / (1 + u)^3, x / (1 + u))
        @test SymbolicIntegration.integrate_factor_substitution(Symbolics.unwrap(f), Symbolics.unwrap(x); max_residue_degree = 4) !== nothing
        @test accurate_rational_in_radical(f, 0.5, 0.75)
    end
end

@testset "Clustered poles, repeated numerator factors and high-degree denominators" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    root = sqrt(1 + x^2)
    u, du = x + root, 1 + x / root
    euler(t) = t + sqrt(1 + t^2)
    function check(integrand, increment, a, b; rtol)
        F = integrate(integrand, x, RischMethod(catch_errors = false))
        dF = Symbolics.derivative(F, x)
        fa, fb, slope = value_at(F, a), value_at(F, b), value_at(dF, b)
        expected_increment, expected_slope = setprecision(1024) do
            increment(euler(big(a)), euler(big(b))), value_at(integrand, big(b))
        end
        @test all(t -> t isa Real && isfinite(t), (fa, fb, slope))
        @test isapprox(fb - fa, expected_increment; rtol)
        @test isapprox(slope, expected_slope; rtol)
    end

    # 1/((v - δ)^m v^m) with v = u + 1 + δ, expanded in powers of δ/v and integrated in u.
    δ = 1 // 2^17
    series(m) = (p, q) -> sum(0:60) do k
        n = 2m + k - 1
        binomial(big(m + k - 1), big(k)) * big(δ)^k * ((p + 1 + δ)^-n - (q + 1 + δ)^-n) / n
    end
    clustered(m) = du / ((u + 1)^m * (u + 1 + δ)^m)
    @testset "clustered real poles with residues, multiplicity $m" for m in (2, 3)
        check(clustered(m), series(m), 0.0, 0.225; rtol = 1.0e-10)
    end
    @testset "clustered real poles with residues, multiplicity $m" for m in (5, 9)
        @test_throws SymbolicIntegration.NotImplementedError integrate(clustered(m), x, RischMethod(catch_errors = false))
        @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(clustered(m), x, RischMethod())))
    end

    @testset "numerator with a zero of order $n" for n in (3, 24)
        G(t) = big(10)^71 * (t - 2)^n / (t + 1)^(n + 1)
        integrand = du * big(10)^71 * (u - 2)^(n - 1) * (3n + 2 - u) / (u + 1)^(n + 2)
        check(integrand, (p, q) -> G(q) - G(p), 0.751, 0.752; rtol = 1.0e-10)
    end

    @testset "repeated factors with irrational coefficients" begin
        QQBar = Nemo.algebraic_closure(Nemo.QQ)
        R, z = polynomial_ring(QQBar, :z)
        a = sqrt(QQBar(2))
        # An irrational double zero, a rational triple zero times an irrational scale, and
        # simple zeros, each with the multiplicity of its highest squarefree part.
        for (p, multiplicity) in ((a * (z - a)^2 * (z + 1), 2), (a * (z - 2)^3, 3), (a * z^2 + z + 1, 1))
            parts = SymbolicIntegration.euler_squarefree_parts(p)
            @test length(parts) == multiplicity
            y = value_at(SymbolicIntegration.substitute_euler_factored(p, x), big(3))
            @test isapprox(y, value_at(SymbolicIntegration.substitute_euler(p, x), big(3)); rtol = 64eps(BigFloat))
        end
    end

    @testset "denominator of degree $n" for n in (5, 7)
        integrand = -du * (n * u^(n - 1) + 1) / (u^n + u + 1)^2
        G(t) = 1 / (t^n + t + 1)
        check(integrand, (p, q) -> G(q) - G(p), 0.0, 0.225; rtol = 1.0e-10)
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
    # Integrands in x, the shift s = x - center, and the root r of a*s^2 + v, and whether v is
    # supported. For v < 1, 1/(1 + sqrt(Q)) has an Euler pole sqrt(v)/2 times the half-width.
    shapes = (
        ("1/sqrt(Q)", (x, s, r) -> 1 / r, Returns(true)),
        ("sqrt(Q)", (x, s, r) -> r, Returns(true)),
        ("x/sqrt(Q)", (x, s, r) -> x / r, Returns(true)),
        ("(x - center)^2/sqrt(Q)", (x, s, r) -> s^2 / r, Returns(true)),
        ("Q^(-3/2)", (x, s, r) -> 1 / r^3, Returns(true)),
        ("Q^(3/2)", (x, s, r) -> r^3, Returns(true)),
        ("1/(1 + sqrt(Q))", (x, s, r) -> 1 / (1 + r), v -> v >= 1 // 2^18),
    )
    # Intervals in units of the half-width sqrt(v/a) from the center.
    sides = (
        ("at the vertex", 1.0e-6, 1.0e-3), ("above", 0.01, 1.0), ("below", -1.0, -0.01),
        ("far below", -1.0e9, -0.9e9), ("far above", 1.1e6, 1.2e6), ("across", -0.5, 0.7),
    )
    for a in (1, 2, 1 // 9), center in (0, 1 // 3, 10^4, -10^6), height in (1 // 10^8, 1, 10^6)
        a, center, height = Rational{BigInt}.((a, center, height))
        v = a * height
        root = sqrt(a * x^2 - 2a * center * x + (a * center^2 + v))
        width = setprecision(() -> sqrt(big(height)), 256)
        for (label, g, supported) in shapes
            if !supported(v)
                @test_throws SymbolicIntegration.NotImplementedError integrate(
                    g(x, x - center, root), x, RischMethod(catch_errors = false)
                )
                continue
            end
            F = integrate(g(x, x - center, root), x, RischMethod(catch_errors = false))
            dF = Symbolics.derivative(F, x)
            @testset "a=$a, center=$center, height=$height, $label, $side" for (side, lo, hi) in sides
                xa, xb = Float64.(center .+ (lo, hi) .* width)
                fa, fb = value_at(F, xa), value_at(F, xb)
                slopes = (value_at(dF, xa), value_at(dF, xb))
                increment, expected_slopes = setprecision(256) do
                    s(t) = width * sinh(t)
                    ds(t) = width * cosh(t)
                    t(z) = asinh((big(z) - center) / width)
                    f(z) = g(z, z - center, sqrt(a * (z - center)^2 + v))
                    quadrature(τ -> f(center + s(τ)) * ds(τ), t(xa), t(xb)), f.(big.((xa, xb)))
                end
                @test all(isfinite, (fa, fb, slopes...))
                @test isapprox(fb - fa, increment; rtol = 1.0e-12)
                for (slope, expected) in zip(slopes, expected_slopes)
                    @test isapprox(slope, expected; rtol = 1.0e-12)
                end
            end
        end
    end
end

@testset "Poles of the integrand in the Euler parameter" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    s = sqrt(x^2 + 1)
    du = 1 + x / s
    peak(t, c, h) = 1 / ((t - c)^2 + h^2)
    euler_peak(c, h, u = c) = (t -> atan((t + sqrt(1 + t^2) - c) / h) / h, (u - 1 // u) / 2)
    # The Euler parameter is u = x + s > 0, or x on each side of the repeated zero of x^2.
    # Poles of the integrand in u at c ± i*h are declined when h <= 2^-20 |c|, and so are real
    # poles in the range of u and poles more than 2^10 times nearer to 0 or farther from it than
    # the vertex half-width. Accepted rows give the primitive, the peak points in x and a width.
    rows = (
        ("real pole at x = 3/4", 1 / (x + s - 2), nothing),
        ("real pole at the vertex", 1 / sqrt(x^2 - 2x + 1), nothing),
        ("real pole of the rational part", 1 / ((x - 1) * s), nothing),
        ("singular for x < 0", 1 / (x + sqrt(x^2)), nothing),
        ("singular for x > 0", 1 / (x - sqrt(x^2)), nothing),
        ("peak at u = 2, h = 2^-19", du * peak(x + s, 2, 1 // big(2)^19), nothing),
        ("peak at |x| = 3, h = 3 * 2^-20", peak(sqrt(x^2), 3, 3 // big(2)^20), nothing),
        ("peak at u = 2, h = 2^-18", du * peak(x + s, 2, 1 // big(2)^18), (euler_peak(2, 1 // big(2)^18)..., 1 // big(2)^18)),
        (
            "peak at |x| = 3, h = 3 * 2^-19", peak(sqrt(x^2), 3, 3 // big(2)^19),
            (t -> sign(t) * atan((abs(t) - 3) / (3 // big(2)^19)) / (3 // big(2)^19), (3, -3), 3 // big(2)^19),
        ),
        ("pole pair at u = -2, h = 10^-30", du * peak(x + s, -2, 1 // big(10)^30), nothing),
        ("pole pair at |x| = -3, h = 3 * 2^-20", peak(sqrt(x^2), -3, 3 // big(2)^20), nothing),
        ("poles at |u| = 2^-11", du * peak(x + s, 0, 1 // big(2)^11), nothing),
        ("poles at |u| = 2^11", du * peak(x + s, 0, big(2)^11), nothing),
        ("pole pair at u = -2, h = 1/2", du * peak(x + s, -2, 1 // 2), (euler_peak(-2, 1 // 2)..., 1)),
        ("poles at |u| = 2^-9", du * peak(x + s, 0, 1 // big(2)^9), (euler_peak(0, 1 // big(2)^9, 1 // big(2)^9)..., 1)),
        ("poles at |u| = 2^9", du * peak(x + s, 0, big(2)^9), (euler_peak(0, big(2)^9, big(2)^9)..., 1)),
    )
    @testset "$label, catch_errors=$catch_errors" for (label, integrand, accepted) in rows, catch_errors in (false, true)
        method = RischMethod(; catch_errors)
        if accepted === nothing
            if catch_errors
                @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, method)))
            else
                @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
            end
            continue
        end
        primitive, centers, width = accepted
        F = integrate(integrand, x, method)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        dF = Symbolics.derivative(F, x)
        for precision in (53, 64, 256), center in centers, (lo, hi) in ((-1, 1), (0, 3), (-30, -1))
            T = precision == 53 ? Float64 : BigFloat
            # Float64 points evaluate with the default BigFloat precision. Rounding u - c is
            # amplified by at most |c|/h < 2^20.
            working = T === Float64 ? 256 : precision
            rtol = 64 * 2.0^(21 - working)
            a, b = setprecision(() -> T.(center .+ (lo, hi) .* width), precision)
            fa, fb, slope = setprecision(() -> (value_at(F, a), value_at(F, b), value_at(dF, b)), working)
            increment, expected_slope = setprecision(2048) do
                primitive(big(b)) - primitive(big(a)), value_at(integrand, big(b))
            end
            @test all(isfinite, (fa, fb, slope))
            @test isapprox(fb - fa, increment; rtol)
            @test isapprox(slope, expected_slope; rtol)
        end
    end
end

@testset "Completed square at extreme argument and vertex scales" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    # a*x^2 + v with the integrand 1/sqrt(Q) or sqrt(Q), its primitive in x, and an interval.
    shapes = (
        ("1/sqrt(Q)", (t, a, v) -> 1 / sqrt(a * t^2 + v), (t, a, v) -> asinh(sqrt(a / v) * t) / sqrt(a)),
        (
            "sqrt(Q)", (t, a, v) -> sqrt(a * t^2 + v),
            (t, a, v) -> (t * sqrt(a * t^2 + v) + v / sqrt(a) * asinh(sqrt(a / v) * t)) / 2,
        ),
    )
    rows = (
        (1, 1, (1.0e160, 2.0e160)),
        (1, 1, (-2.0e160, -1.0e160)),
        (1, 1, (-1.0e300, 1.0e300)),
        (2, 1, (1.0e160, 2.0e160)),
        (1, 1 // big(10)^350, (1.0e-175, 2.0e-175)),
        (1, 1 // big(10)^350, (-2.0e-175, -1.0e-175)),
        (1, 1 // big(10)^350, (1.0e160, 2.0e160)),
        (1, big(10)^300, (-2.0e160, 1.0e160)),
    )
    @testset "a=$a, v=$(Float64(v)), $interval, $label" for (a, v, interval) in rows, (label, g, G) in shapes
        integrand = g(x, a, v)
        F = integrate(integrand, x, RischMethod(catch_errors = false))
        dF = Symbolics.derivative(F, x)
        for T in (Float64, BigFloat)
            p, q = T.(interval)
            fp, fq, slope = value_at(F, p), value_at(F, q), value_at(dF, q)
            increment, expected_slope = setprecision(2048) do
                G(big(q), a, v) - G(big(p), a, v), g(big(q), a, v)
            end
            @test all(isfinite, (fp, fq, slope))
            @test isapprox(fq - fp, increment; rtol = 64eps(Float64))
            @test isapprox(slope, expected_slope; rtol = 64eps(Float64))
        end
    end
end

@testset "Cancellation in centered quadratic primitives" begin
    @variables x
    q = sqrt(1 + x^2)
    u = x + q
    scale = big(1000)^40
    δ = 1 // 2^17
    function check(f, a, b, expected_slope, expected_increment; rtol)
        F = integrate(f, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        evaluate(g) = Symbolics.build_function(g, x; expression = Val(false))
        value = evaluate(F)
        slope = evaluate(Symbolics.derivative(F, x))
        @test isapprox(slope(b), expected_slope; rtol)
        @test isapprox(value(b) - value(a), expected_increment; rtol)
    end
    @testset "Laurent and logarithm terms" begin
        a, b = 0.00098, 0.001
        slope, increment = setprecision(1024) do
            left, right = BigFloat(a), BigFloat(b)
            series = sum(0:60) do k
                n = 41 + 2k
                binomial(big(2k), k) * (-1 // big(4))^k * (right^n - left^n) / n
            end
            scale * right^40 / sqrt(1 + right^2), scale * series
        end
        check(scale * x^40 / q, a, b, slope, increment; rtol = 1.0e-14)
    end
    @testset "Close poles at 64-bit precision" begin
        setprecision(64) do
            a, b = BigFloat(0), BigFloat("0.225")
            slope, increment = setprecision(1024) do
                t = BigFloat(b; precision = 1024)
                root = sqrt(1 + t^2)
                v = t + root + 1 + δ
                v0 = 2 + big(δ)
                series = sum(0:30) do k
                    n = 5 + k
                    binomial(big(k + 2), 2) * big(δ)^k * (v0^-n - v^-n) / n
                end
                (1 + t / root) / ((v - δ)^3 * v^3), series
            end
            check((1 + x / q) / ((u + 1)^3 * (u + 1 + δ)^3), a, b, slope, increment; rtol = 1.0e-17)
        end
    end
end

@testset "Unsupported high-degree cube root" begin
    @variables x
    reject(f, method) = integrate(f, x, method)
    method = RischMethod()
    f = cbrt(1 + (1 + x)^8192)
    @test SymbolicIntegration.contains_int(Symbolics.unwrap(reject(f, method)))
    @test_throws SymbolicIntegration.NotImplementedError reject(f, RischMethod(catch_errors = false))
    @test (@allocated reject(f, method)) < 100_000
end

@testset "Centered primitive near a high-order zero" begin
    @variables x
    q = sqrt(1 + x^2)
    scale = big(1000)^40
    @testset "catch_errors=$catch_errors" for catch_errors in (true, false)
        F = integrate(scale * x^40 / q, x, RischMethod(; catch_errors))
        dF = Symbolics.derivative(F, x)
        primitive = Symbolics.build_function(F, x; expression = Val(false))
        slope = Symbolics.build_function(dF, x; expression = Val(false))
        @test iszero(primitive(0))
        @test iszero(slope(0))
        setprecision(256) do
            t = ldexp(BigFloat(1), -512)
            @test isapprox(slope(t), scale * t^40; rtol = 64eps(BigFloat))
            @test isapprox(primitive(t) - primitive(0), scale * t^41 / 41; rtol = 64eps(BigFloat))
        end
    end
end

@testset "Exact cancellation of centered logarithms" begin
    @variables x
    q = sqrt(1 + x^2)
    u = x + q
    f = (1 + x / q) * (1 / (u + 7 // 9) - 2 / (u + 3))
    @testset "catch_errors=$catch_errors" for catch_errors in (true, false)
        F = integrate(f, x, RischMethod(; catch_errors))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        primitive = Symbolics.build_function(F, x; expression = Val(false))
        slope = Symbolics.build_function(Symbolics.derivative(F, x), x; expression = Val(false))
        for t in (0.0, 0.75)
            @test iszero(Symbolics.value(substitute(F, Dict(x => t); fold = Val(true))))
            @test iszero(primitive(t))
        end
        @test isapprox(slope(0.75), -8 // 125; rtol = 1.0e-14)
    end
end

@testset "Repeated-root primitives near a high-order zero" begin
    @variables x
    value_at(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    function check_evaluator(eval_fn, deval, f, rhs_lo, rhs_hi, lhs_val, rhs_slope, lhs_slope)
        setprecision(256) do
            h = BigFloat("1e-8")
            @test iszero(eval_fn(zero(h)))
            right_inc = eval_fn(h) - eval_fn(zero(h))
            @test rhs_lo(h) < right_inc < rhs_hi(h)
            left_inc = eval_fn(-h) - eval_fn(zero(h))
            @test isapprox(left_inc, lhs_val(h); rtol = 64eps(BigFloat))

            t = ldexp(BigFloat(1), -512)
            @test isapprox(eval_fn(t) - eval_fn(zero(t)), t^11 / 11; rtol = 64eps(BigFloat))
            @test isapprox(eval_fn(-t) - eval_fn(zero(t)), -t^11 / 11; rtol = 64eps(BigFloat))

            @test iszero(deval(zero(h)))
            @test isapprox(deval(h), rhs_slope(h); rtol = 64eps(BigFloat))
            @test isapprox(deval(-h), lhs_slope(h); rtol = 64eps(BigFloat))
        end
        setprecision(256) do
            h64 = BigFloat(1.0e-8)
            right_inc64 = eval_fn(1.0e-8) - eval_fn(0.0)
            @test rhs_lo(h64) < right_inc64 < rhs_hi(h64)
        end
    end

    @testset "Mixed radical with logarithmic remainder" begin
        f = x^10 / (1 + x + sqrt(x^2))
        for meth in ((), (RischMethod(),), (RischMethod(catch_errors = false),))
            F = integrate(f, x, meth...)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
            dF = Symbolics.derivative(F, x)
            compiled = Symbolics.build_function(F, x; expression = Val(false))
            dcompiled = Symbolics.build_function(dF, x; expression = Val(false))
            for (eval_fn, deval) in (
                    (t -> value_at(F, t), t -> value_at(dF, t)),
                    (compiled, dcompiled),
                )
                check_evaluator(
                    eval_fn,
                    deval,
                    f,
                    h -> h^11 / (11 * (1 + 2h)),
                    h -> h^11 / 11,
                    h -> -h^11 / 11,
                    h -> h^10 / (1 + 2h),
                    h -> (-h)^10,
                )
            end
        end
    end

    @testset "Purely rational repeated-root primitive" begin
        g = x^10 / (1 + x + sqrt(x^2))^12
        for meth in ((), (RischMethod(catch_errors = false),))
            F = integrate(g, x, meth...)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
            dF = Symbolics.derivative(F, x)
            compiled = Symbolics.build_function(F, x; expression = Val(false))
            dcompiled = Symbolics.build_function(dF, x; expression = Val(false))
            for (eval_fn, deval) in (
                    (t -> value_at(F, t), t -> value_at(dF, t)),
                    (compiled, dcompiled),
                )
                setprecision(256) do
                    h = BigFloat("1e-8")
                    @test iszero(eval_fn(zero(h)))
                    right_inc = eval_fn(h) - eval_fn(zero(h))
                    @test h^11 / (11 * (1 + 2h)^12) < right_inc < h^11 / 11
                    left_inc = eval_fn(-h) - eval_fn(zero(h))
                    @test isapprox(left_inc, -h^11 / 11; rtol = 64eps(BigFloat))
                    @test iszero(deval(zero(h)))
                    @test isapprox(deval(h), h^10 / (1 + 2h)^12; rtol = 64eps(BigFloat))
                    @test isapprox(deval(-h), (-h)^10; rtol = 64eps(BigFloat))
                end
            end
        end
    end
end

@testset "Exact cancellation of centered arctangents" begin
    @variables x
    r = sqrt(1 + x^2)
    u = x + r
    cases = (
        (
            "equal centered angles",
            (1 / (1 + (u - 1)^2) - 1 / (1 + (u - 2)^2)) * u / r,
            -4 // 5,
        ),
        (
            "rational multiple angles",
            (2 / (1 + (u - 1)^2) - 2 / (1 + (2u - 3)^2)) * u / r,
            0 // 1,
        ),
        (
            "combined logarithm and arctangent cancellation",
            (1 / (u + 7 // 9) - 2 / (u + 3) + 1 / (1 + (u - 1)^2) - 1 / (1 + (u - 2)^2)) * u / r,
            -8 // 125 - 4 // 5,
        ),
    )
    @testset "$name, catch_errors=$catch_errors" for (name, f, expected_slope) in cases,
            catch_errors in (true, false)
        F = integrate(f, x, RischMethod(; catch_errors))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        primitive = Symbolics.build_function(F, x; expression = Val(false))
        slope = Symbolics.build_function(Symbolics.derivative(F, x), x; expression = Val(false))
        for t in (0, 3 // 4, 0.75)
            @test iszero(Symbolics.value(substitute(F, Dict(x => t); fold = Val(true))))
            @test iszero(primitive(t))
        end
        @test isapprox(slope(3 // 4), expected_slope; rtol = 1.0e-14, atol = 1.0e-14)
    end
    @testset "non-zero 2pi multiple is not certified as zero" begin
        f = (6 / (1 + (2u - 3)^2) + 2 / (1 + (u - 1)^2)) * u / r
        F = integrate(f, x, RischMethod(catch_errors = false))
        raw = Symbolics.unwrap(F)
        p = SymbolicUtils.operation(raw)
        QQBar = Nemo.algebraic_closure(Nemo.QQ)
        @test !SymbolicIntegration.euler_exact_zero(p, QQBar(2), QQBar(1), 16640)
        primitive = Symbolics.build_function(F, x; expression = Val(false))
        @test isapprox(primitive(3 // 4), 2pi; rtol = 1.0e-14)
    end
end

@testset "Rounded irrational input near the center" begin
    @variables x
    g = Base.MathConstants.golden
    center = Rational{BigInt}(Float64(g))
    f = inv(sqrt(x^2 - 2center * x + (center^2 + 1)))
    F = integrate(f, x, RischMethod(catch_errors = false))
    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
    evaluate = Symbolics.build_function(F, x; expression = Val(false))
    slope = Symbolics.build_function(Symbolics.derivative(F, x), x; expression = Val(false))
    true_golden = setprecision(1024) do
        (1 + sqrt(BigFloat(5))) / 2
    end
    expected, expected_slope = setprecision(1024) do
        s = true_golden - BigFloat(center)
        asinh(s), inv(sqrt(s^2 + 1))
    end
    for bits in (53, 256)
        tol = setprecision(() -> 4eps(BigFloat), bits)
        got = setprecision(() -> evaluate(g), bits)
        got_slope = setprecision(() -> slope(g), bits)
        relative = setprecision(() -> abs((got - expected) / expected), 1024)
        slope_relative = setprecision(() -> abs((got_slope - expected_slope) / expected_slope), 1024)
        @test relative <= tol
        @test slope_relative <= tol
    end
end
