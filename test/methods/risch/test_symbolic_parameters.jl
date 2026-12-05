@testset "Risch symbolic parameters" begin
    @variables x a b
    method = RischMethod(catch_errors = false)
    Dx = Differential(x)

    cases = (
        (a, [(0, 2, 1), (-2, 2, -1)]),
        ((a * x^2 + b) / (1 + a^2), [(3, 2, 2), (-2, -1, 3), (0, 2, -1)]),
        (1 / (x + a), [(2, 0, -3), (2, 0, 0), (0, 0, -1), (0, 0, 1)]),
        (a / (x + a) + b / (x + b), [(-2, 1, -3), (-2, 1, 0), (-2, 1, 3), (2, 2, -3), (2, 2, 0)]),
        (1 / (x + a)^2, [(2, 0, -3), (2, 0, 0), (0, 0, -1), (0, 0, 1)]),
        (a / (1 + a * x), [(2, 0, -1), (2, 0, 0), (0, 0, -1), (-2, 0, 1)]),
        (1 / (a * (x + b)), [(2, -1, 0), (2, -1, 2), (-1, 0, 1)]),
        (0.5 * a * x, [(0, 0, 1), (3, 0, 2)]),
        (a * exp(a * x), [(-2, 0, -1), (0, 0, 0), (1, 0, 1)]),
        (b * exp(x), [(0, -2, -1), (0, 0, 0), (0, 3, 1)]),
        (exp(x) / (a + exp(x)), [(-2, 0, 0), (-2, 0, 1), (0, 0, 1), (1, 0, -1)]),
        (log(x + a), [(-2, 0, 3), (0, 0, 1), (1, 0, 0)]),
        (a * cosh(x), [(-2, 0, 3), (0, 0, 4), (2, 0, 4)]),
        (a * tan(x), [(-2, 0, 1), (-2, 0, 2), (0, 0, 2)]),
    )
    # Every supported shape, with parameters in the coefficient and offset.
    c = (a^2 + b) / (1 + a^2)
    u = 2x + a^2 + b
    v = x - a * b
    shapes = (
        c * x^4 + a * x + b,
        c / u + b / v,
        a * sinh(a * x + b^2),
        a * tan(a * x),
        a * atan(a * x + b) / (1 + (a * x + b)^2),
        c / u^2 + x^3,
        c * exp(u),
        c * log(u),
        c * tan(u),
        c * sinh(u),
        c * cosh(u),
        c * atan(u) / (1 + u^2),
        c * exp(u) / (a^2 + 1 + exp(u)),
        a * exp(0.5 * x + b),
    )
    shape_points = [(0, 0, 0.3), (-2, -1, 3.7), (2, 3, 0.45)]
    for (f, points) in (cases..., ((f, shape_points) for f in shapes)...)
        antiderivative = integrate(f, x, method)
        df = expand_derivatives(Dx(antiderivative))
        for (av, bv, xv) in points
            values = Dict(a => av, b => bv, x => xv)
            evaluate(expr) = Symbolics.value(substitute(expr, values; fold = Val(true)))
            @test isfinite(evaluate(antiderivative))
            @test evaluate(df) ≈ evaluate(f)
        end
    end

    for (f, reason) in (
            (1 / (a * x + 1), "singular"),
            (exp(a * x), "singular"),
            (1 / (a * x + 1)^2, "singular"),
        )
        @test SymbolicIntegration.contains_int(integrate(f, x, RischMethod()))
        @test_throws reason integrate(f, x, method)
    end
end

parameter_test_function(x, a) = x^2 + a
@register_symbolic parameter_test_function(x, a)
parameter_test_array(x) = [x, x^2]
@register_array_symbolic parameter_test_array(x) begin
    size = (2,)
    eltype = Real
end

@testset "Risch function heads" begin
    @variables x a u(x) v(..) A[1:2]
    strict = RischMethod(catch_errors = false)
    for f in (
            a * atan(x, a) / (1 + x^2),
            a * atan(a, x),
            a * max(x, a),
            a * u,
            a * parameter_test_function(x, a),
            a * parameter_test_array(x)[1],
        )
        @testset "$f" begin
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, strict)
            @test SymbolicIntegration.contains_int(integrate(f, x, RischMethod()))
        end
    end
    # Whether main's frontend raises for a symbolic function call depends on the Julia version.
    for f in (a * v(x, a), a * sin(v(x, a)))
        @test isempty(SymbolicIntegration.supported_parameters(Symbolics.unwrap(f), Symbolics.unwrap(x)))
    end
end

@testset "Risch unsupported shapes with symbolic parameters" begin
    @variables x a b c d t1 A[1:2]
    strict = RischMethod(catch_errors = false)
    zero_slope = (a + 1)^2 - a^2 - 2a - 1
    for f in (
            a * (sinh(x) + sinh(2x)),
            a * (sinh(x) + sin(x)),
            a * (csc(x) + sec(x)),
            a * (log(x) + sin(x)),
            a * (sinh(x) + sinh(4x)),
            a * (sin(x) + cos(x) + csc(x) + sec(x)),
            a * (sin(x) + sin(4x)),
            a * (sin((2 // 3) * x) + sin((8 // 3) * x)),
            a * (tan(x) + tan(2x)),
            a * sin(x) + cos(b * x),
            a * exp(a * x) + b * exp(x),
            exp(x) * sin(x) + a * cos(3x),
            a * exp(exp(x)),
            a * exp(x^2),
            exp(x) / (a + exp(x)^3),
            a * sin(x)^4,
            (a - b) * tan(x)^8 * sin(2x),
            a * sech(x)^2 / csch(x)^4,
            (a + b) * sin(x)^128,
            A[1] * cosh(x)^128,
            (fun(x)^n * a for fun in (sin, cos, tan, sinh, cosh, tanh, sech, csch, coth) for n in (2, 4, 32))...,
            1 / ((x + a) * (x + b)),
            1 / (x^2 + a),
            1 / (a^2 * sin(x)^2 + b^2 * cos(x)^2),
            1 / (x + a)^3,
            a * x^5,
            x^a,
            a * atan(x),
            a * sin(x),
            a * cos(a * x),
            a * (sin(x) + cos(x)),
            (a^2 + b) * sin(2x + a),
            (-2 // 3) * (cos(c + 1000x) + sin(c + 1000x)),
            a * exp(x) * sin(x),
            (a^2 + b^2) * exp(a * x) * sin(b * x),
            a * csc(x),
            a * exp(1000 * x) * exp(x^2),
            (a + b + c + d) * x,
            a^5 * x,
            t1 * x,
            1 / (zero_slope * x),
            exp(zero_slope * x) * a,
            x / zero_slope,
        )
        @testset "$f" begin
            unevaluated = Symbolics.unwrap(SymbolicIntegration.∫(f, x))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, strict)
            @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), unevaluated)
        end
    end
end

@testset "Automatic selection with symbolic parameters" begin
    @variables x a
    Dx = Differential(x)
    trig_points = ((-0.8, -2), (0.3, 0), (1.1, 3))
    for (f, kwargs, points) in (
            (a * sin(3x + 5)^2 * cos(3x + 5), (;), trig_points),
            (a * sin(x)^2, (; use_gamma = true), trig_points),
            (a * (sin(x) + sin(4x)), (;), trig_points),
            (a * (sin((2 // 3) * x) + sin((8 // 3) * x)), (;), trig_points),
            (a * (csc(x) + sec(x)), (;), trig_points),
            (a * (sin(x) + cos(x) + csc(x) + sec(x)), (;), trig_points),
            (a * (log(x) + sin(x)), (;), ((0.8, -2), (0.3, 0), (1.1, 3))),
        )
        @testset "$f" begin
            g = integrate(f, x; kwargs...)
            @test !SymbolicIntegration.contains_int(g)
            df = expand_derivatives(Dx(g))
            for (xv, av) in points
                vals = Dict(x => xv, a => av)
                evaluate(y) = Symbolics.value(substitute(y, vals; fold = Val(true)))
                @test evaluate(df) ≈ evaluate(f)
            end
        end
    end
    for f in (a * (sinh(x) + sinh(2x)), a * (sinh(x) + sin(x)), a * (sinh(x) + sinh(4x)))
        @test isequal(Symbolics.unwrap(integrate(f, x)), Symbolics.unwrap(SymbolicIntegration.∫(f, x)))
    end
end

@testset "Supported trigonometric integrands" begin
    @variables x a
    Dx = Differential(x)
    strict = RischMethod(catch_errors = false)
    for (f, methods) in (
            (a * atan(x) / (1 + x^2), (strict, nothing)),
            (a * cosh(x), (strict, nothing)),
            (a * tan(x), (strict, nothing)),
            (a * sin(x), (nothing,)),
            (a * (sin(x) + cos(x)), (nothing,)),
            (sin(x)^4, (strict, nothing)),
        )
        for method in methods
            g = method === nothing ? integrate(f, x) : integrate(f, x, method)
            df = expand_derivatives(Dx(g))
            for (xv, av) in ((-0.8, -2), (0.3, 0), (1.1, 3), (3.4, 2))
                vals = Dict(x => xv, a => av)
                evaluate(y) = Symbolics.value(substitute(y, vals; fold = Val(true)))
                @test evaluate(df) ≈ evaluate(f)
            end
        end
    end
end
