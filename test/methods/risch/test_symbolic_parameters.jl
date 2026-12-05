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

parameter_test_function(x, a) = x^2 + a
@register_symbolic parameter_test_function(x, a)
parameter_test_array(x) = [x, x^2]
@register_array_symbolic parameter_test_array(x) begin
    size = (2,)
    eltype = Real
end

module RegisteredParameterTest
    using Symbolics

    function sin end
    sin(x::Real) = x^2
    @register_symbolic sin(x)
end

@testset "Risch function heads" begin
    @variables x a u(x) v(..) A[1:2]
    strict = RischMethod(catch_errors = false)
    for f in (
            a * atan(x, a) / (1 + x^2),
            atan(x, 2) / (1 + x^2),
            a * atan(a, x),
            a * max(x, a),
            a * u,
            a * v(x, a),
            a * sin(v(x, a)),
            a * parameter_test_function(x, a),
            a * parameter_test_array(x)[1],
            a * RegisteredParameterTest.sin(x),
            A[1] * x,
        )
        @testset "$f" begin
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, strict)
            @test SymbolicIntegration.contains_int(integrate(f, x, RischMethod()))
            g = integrate(f, x)
            if isequal(f, A[1] * x)
                @test isequal(expand_derivatives(Differential(x)(g)), f)
            else
                @test SymbolicIntegration.contains_int(g)
            end
        end
    end
end

@testset "Risch trigonometric products and powers with symbolic parameters" begin
    @variables x a b A[1:2]
    strict = RischMethod(catch_errors = false)
    for f in (
            a * sin(x)^4,
            (a + b^2) * tan(x)^2,
            a * (sin(x) + cos(x))^8,
            a * cos(x)^(-16),
            (a + b^2) * sin(x)^16 * cos(x)^32,
            (a - b) * tan(x)^8 * sin(2x),
            a * sinh(x)^8 * cosh(x)^16,
            a * sin(x) * cosh(x),
            ((a + 1) / (b^2 + 1)) * tanh(x) * coth(2x),
            a * sech(x)^2 / csch(x)^4,
            (a + b) * (sin(x)^2 + sinh(x)^2),
            (a + b) * sin(x)^128,
            (a + b) * tanh(x)^128,
            A[1] * cosh(x)^128,
            (fun(x)^n * a for fun in (sin, cos, tan, sinh, cosh, tanh, sech, csch, coth) for n in (2, 4, 32))...,
        )
        @testset "$f" begin
            unevaluated = Symbolics.unwrap(SymbolicIntegration.∫(f, x))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, strict)
            @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), unevaluated)
        end
    end
end

@testset "Risch multiple tangent generators with symbolic parameters" begin
    @variables x a b
    strict = RischMethod(catch_errors = false)
    for f in (
            a * (sin(x) + sin(4x)),
            a * (sin((2 // 3) * x) + sin((8 // 3) * x)),
            a * sin(x) + cos(b * x),
            a * (tan(x) + tan(2x)),
            exp(x) * sin(x) + a * cos(3x),
        )
        @testset "$f" begin
            unevaluated = Symbolics.unwrap(SymbolicIntegration.∫(f, x))
            @test_throws "at most one tangent generator" integrate(f, x, strict)
            @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), unevaluated)
        end
    end
end

@testset "Automatic selection with symbolic parameters" begin
    @variables x a
    Dx = Differential(x)
    for (f, kwargs) in (
            (a * sin(3x + 5)^2 * cos(3x + 5), (;)),
            (a * sin(x)^2, (; use_gamma = true)),
            (a * (sin(x) + sin(4x)), (;)),
            (a * (sin((2 // 3) * x) + sin((8 // 3) * x)), (;)),
        )
        @testset "$f" begin
            g = integrate(f, x; kwargs...)
            @test !SymbolicIntegration.contains_int(g)
            df = expand_derivatives(Dx(g))
            for (xv, av) in ((-0.8, -2), (0.3, 0), (1.1, 3))
                vals = Dict(x => xv, a => av)
                evaluate(y) = Symbolics.value(substitute(y, vals; fold = Val(true)))
                @test evaluate(df) ≈ evaluate(f)
            end
        end
    end
end

@testset "Supported trigonometric integrands" begin
    @variables x a
    Dx = Differential(x)
    for f in (a * atan(x) / (1 + x^2), a * sin(x), a * cosh(x), a * (sin(x) + cos(x)), sin(x)^4)
        for g in (integrate(f, x, RischMethod(catch_errors = false)), integrate(f, x))
            df = expand_derivatives(Dx(g))
            for (xv, av) in ((-0.8, -2), (0.3, 0), (1.1, 3), (3.4, 2))
                vals = Dict(x => xv, a => av)
                evaluate(y) = Symbolics.value(substitute(y, vals; fold = Val(true)))
                @test evaluate(df) ≈ evaluate(f)
            end
        end
    end
end
