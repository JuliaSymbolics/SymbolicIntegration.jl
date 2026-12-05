using Symbolics: Integral
using SymbolicUtils: term

@testset "Risch constant integrands" begin
    @variables x a
    for f in (Num(0), Num(2), Num(1 // 3), a, sin(a) + a^2)
        @testset "$f" begin
            result = integrate(f, x, RischMethod())
            @test isequal(simplify(expand_derivatives(Differential(x)(result)) - f), 0)
        end
    end
    result = integrate(sin(x), x, RischMethod())
    @test isequal(simplify(expand_derivatives(Differential(x)(result)) - sin(x)), 0)
end

@testset "Risch exact constant substitution" begin
    @variables x a
    unsigned_third = UInt(1) // UInt(3)
    unsigned_sum = term(+, unsigned_third, unsigned_third; type = Real)
    cases = (
        ("unsigned integer", Num(UInt(2)), 2, 2),
        ("unsigned rational", Num(UInt(1) // UInt(3)), 2, 1 // 3),
        ("unsigned sum", Num(term(+, UInt(2), UInt(3); type = Real)), 2, 5),
        ("nested unsigned rational division", Num(term(/, unsigned_sum, 2; type = Real)), 2, 1 // 3),
        ("narrow signed integer", Num(Int8(100)), typemax(Int), 100),
        ("narrow signed rational", Num(Int8(101) // Int8(3)), typemax(Int), 101 // 3),
        ("narrow signed product", Num(term(*, Int8(20), Int8(20); type = Real)), 2, 400),
        ("narrow symbolic product", Int8(100) * a, Int8(2), 800),
        ("narrow symbolic rational sum", a + (Int8(125) // Int8(3)), Int8(2), 149 // 3),
        ("machine signed integer", Num(typemax(Int)), 2, typemax(Int)),
    )
    for (name, f, point, coefficient) in cases, catch_errors in (true, false)
        @testset "$name, catch_errors=$catch_errors" begin
            result = integrate(f, x, RischMethod(; catch_errors))
            for at in (-point, point)
                @test isequal(
                    Symbolics.value(substitute(result, Dict(x => at, a => Int8(8)))),
                    big(coefficient) * at
                )
            end
        end
    end
end

@testset "Risch mixed constant substitution" begin
    @variables x a b::Float16
    held(op, args...) = Num(term(op, args...; type = Real))
    function float_cases(T)
        v = ldexp(one(T), precision(T))
        fraction = T(0.1)
        third = Int8(1) // Int8(3)
        return (
            ("$T sum", held(+, v, 1), v + 1),
            ("$T product", held(*, fraction, UInt(3)), fraction * UInt(3)),
            ("$T rational product", held(*, one(T), third), one(T) * third),
            ("$T nested sum", held(-, held(+, v, 1), v), (v + 1) - v),
            ("$T nested product", held(*, held(-, held(+, v, 1), v), 3), ((v + 1) - v) * 3),
            ("$T parameter", held(-, held(+, v, 1), held(+, v, a)), (v + 1) - (v + Int8(1))),
            ("$T signed zero", Num(-zero(T)), -zero(T)),
        )
    end
    cases = (
        (case for T in (Float16, Float32, Float64, BigFloat) for case in float_cases(T))...,
        ("BigFloat outer product", held(*, big"0.25", held(+, Float16(2048), 1)), BigFloat(512)),
        ("typed floating parameter", held(-, held(+, b, 1), b), Float16(0)),
        ("held integer division", held(/, 1, 3), 1 / 3),
        ("held transcendental", held(sin, 1), sin(1)),
    )
    at = Dict{Num, Real}(x => 2, a => Int8(1), b => Float16(2048))
    evaluate(expr) = Symbolics.value(substitute(expr, at; fold = Val(true)))
    for (name, f, expected) in cases, catch_errors in (true, false)
        @testset "$name, catch_errors=$catch_errors" begin
            result = integrate(f, x, RischMethod(; catch_errors))
            derivative = expand_derivatives(Differential(x)(result))
            @test isequal(evaluate(f), expected)
            @test isequal(evaluate(derivative), expected)
            @test typeof(evaluate(derivative)) === typeof(expected)
            @test isequal(evaluate(result), expected * 2)
        end
    end
end

@testset "Risch untyped coefficient substitution" begin
    @variables x a
    cases = (
        (2049 - a, Float16(2048), 2049 - Float16(2048)),
        (1 + a, Float32(0.1), 1 + Float32(0.1)),
    )
    for (f, parameter, expected) in cases, catch_errors in (true, false)
        @testset "$f, catch_errors=$catch_errors" begin
            at = Dict{Num, Real}(a => parameter, x => 2)
            result = integrate(f, x, RischMethod(; catch_errors))
            derivative = expand_derivatives(Differential(x)(result))
            @test Symbolics.value(substitute(derivative, at)) === expected
            @test Symbolics.value(substitute(result, at)) === expected * 2
        end
    end
end

@testset "Risch constant integrand keyword validation" begin
    @variables x
    f = Num(2)
    method = RischMethod()
    @test_throws MethodError integrate(f, x, method; catch_error = false)
    @test_throws TypeError integrate(f, x, method; useQQBar = "yes")
    @test_throws TypeError integrate(f, x, method; catchNotImplementedError = 1)
    @test_throws TypeError integrate(f, x, method; catchAlgorithmFailedError = 1)
end

@testset "Risch irrational constant integrands" begin
    @variables x a
    π₀, e₀, γ₀, φ₀, G₀ = Num.((pi, MathConstants.e, MathConstants.eulergamma, MathConstants.golden, MathConstants.catalan))
    unary_functions = (
        abs, sqrt, cbrt, exp, exp2, exp10, expm1, log, log2, log10, log1p,
        sin, cos, tan, csc, sec, cot, sinc, sinpi, cospi, atan, asec, acsc, acot,
        sinh, cosh, tanh, csch, sech, coth, asinh, acosh, acsch, acoth,
    )
    cases = (
        "pi" => π₀,
        "Euler's number" => e₀,
        "Euler–Mascheroni constant" => γ₀,
        "golden ratio" => φ₀,
        "Catalan's constant" => G₀,
        "numeric product" => 2 * π₀,
        "irrational product" => π₀ * e₀,
        "sum" => π₀ + e₀,
        "difference" => π₀ - e₀,
        "integer power" => π₀^2,
        "irrational exponent" => 2^π₀,
        "irrational power" => π₀^e₀,
        "quotient" => π₀ / e₀,
        "reciprocal" => inv(π₀),
        "rational power" => π₀^(1 // 3),
        "parameter sum" => a + π₀,
        "parameter product" => a * π₀,
        "parameter quotient" => a / π₀,
        "parameter exponent" => π₀^a,
        "nested parameter expression" => sin(a + π₀) + a / π₀,
        "two-argument logarithm" => log(π₀, e₀),
        "two-argument atan" => atan(π₀, e₀),
        (string(op) => op(π₀) for op in unary_functions)...,
        (string(op) => op(γ₀) for op in (asin, acos, atanh, asech))...,
    )
    modes = (
        "Risch" => RischMethod(),
        "Risch strict" => RischMethod(catch_errors = false),
    )
    for (name, f) in cases, (mode, method) in modes
        @testset "$name, $mode" begin
            result = integrate(f, x, method)
            @test isequal(result, f * x)
            @test isequal(expand_derivatives(Differential(x)(result)), f)
        end
    end
end

@testset "Risch dependent integrands" begin
    @variables x t i::Int A[1:3] B(x)[1:3] u(x)
    unsupported = SymbolicIntegration.NotImplementedError
    captured = Num(term(Base.Fix1(+, x), t; type = Real))
    cases = (
        ("variable upper bound", Integral(t in (Num(0), x))(t), x, unsupported),
        ("nested variable lower bound", sin(Integral(t in (x, Num(3)))(t)), x, unsupported),
        ("differential variable", Differential(x)(t), x, unsupported),
        ("callable with captured parameter", captured, x, unsupported),
        ("identity of variable", Num(term(identity, x; type = Real)), x, unsupported),
        ("identity of callable with captured parameter", Num(term(identity, captured; type = Real)), x, unsupported),
        ("variable array index", Num(A[i]), i, unsupported),
        ("indexed differential", Num(Differential(x)(A)[1]), x, unsupported),
        ("array-valued symbolic function", B[1], x, unsupported),
        ("array reduction", sum(x .* A), x, unsupported),
        ("symbolic function", u, x, TypeError),
    )
    for (name, f, var, error_type) in cases
        @testset "$name" begin
            if error_type === unsupported
                expected = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(var)))
                @test isequal(integrate(f, var, RischMethod()), expected)
            else
                @test_throws error_type integrate(f, var, RischMethod())
            end
            @test_throws error_type integrate(f, var, RischMethod(catch_errors = false))
        end
    end
end
