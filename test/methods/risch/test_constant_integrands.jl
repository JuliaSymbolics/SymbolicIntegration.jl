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

@testset "Risch typed parameter signed substitution" begin
    @variables x a::Int
    cases = (
        (UInt(2) * a, 16),
        (a + UInt(2), 10),
        (Num(term(*, UInt(2) // UInt(3), a + UInt(2); type = Real)), 20 // 3),
    )
    for (f, coefficient) in cases, catch_errors in (true, false)
        @testset "$f, catch_errors=$catch_errors" begin
            result = integrate(f, x, RischMethod(; catch_errors))
            for at in (-2, 2)
                values = Dict{Num, Real}(a => 8, x => at)
                @test Symbolics.value(substitute(result, values)) == coefficient * at
            end
        end
    end
end

@testset "Risch constant shortcut selection" begin
    @variables x a n::Int u::UInt s::Int8 q::Rational{UInt} z::Integer
    held(op, args...) = Num(term(op, args...; type = Real))
    function check_deferred(f)
        expected = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
        @test isequal(integrate(f, x, RischMethod()), expected)
        @test_throws SymbolicIntegration.NotImplementedError integrate(
            f, x, RischMethod(catch_errors = false)
        )
    end

    @testset "unsigned arithmetic with an untyped parameter: $f" for f in (
            UInt(2) * a,
            a + UInt(2),
            held(*, UInt(2) // UInt(3), held(+, a, UInt(2))),
        )
        check_deferred(f)
    end

    unsigned_types = (UInt8, UInt16, UInt32, UInt64, UInt128)
    narrow_types = (Int8, Int16, Int32)
    literals = (
        (T(2) for T in (unsigned_types..., narrow_types...))...,
        (T(2) // T(3) for T in (unsigned_types..., narrow_types...))...,
    )
    held_positions = (
        "product" => c -> held(*, c, a),
        "sum" => c -> held(+, a, c),
        "factor of a sum" => c -> held(*, c, held(+, a, c)),
        "literal sum" => c -> held(sin, held(+, c, c)),
        "literal product" => c -> held(sin, held(*, c, c)),
        "function argument" => c -> held(sin, held(*, c, a)),
        "typed parameter" => c -> held(sin, held(*, c, n)),
    )
    @testset "$(typeof(c)) in $position" for c in literals, (position, build) in held_positions
        check_deferred(build(c))
    end

    @testset "canonical unsigned $(T) in $position" for T in (UInt64, UInt128), (position, build) in (
                "product" => c -> c * a,
                "sum" => c -> a + c,
                "function argument" => c -> sin(c * a),
                "irrational product" => c -> c * Num(pi),
            )
        check_deferred(build(T(2)))
    end

    # SymbolicUtils stores narrower literals of canonical expressions as `Int`.
    @testset "canonical $T literal" for T in (UInt8, UInt16, UInt32, narrow_types...)
        result = integrate(T(100) * a, x, RischMethod(catch_errors = false))
        @test Symbolics.value(substitute(result, Dict(a => Int8(8), x => -2))) == -1600
    end

    deferred = (
        "unsigned parameter" => Num(u),
        "unsigned parameter product" => 2 * u,
        "narrow parameter product" => s * s,
        "unsigned rational parameter" => Num(q),
        "abstract integer parameter" => Num(z),
        "large literal times parameter" => held(*, typemax(Int), a),
        "large literal in a function" => held(sin, typemax(Int128)),
        "large rational plus parameter" => held(+, a, typemax(Int) // 1),
        "literal sum with a float after" => held(+, typemax(Int), 1, 0.5),
        "literal product in a function" => held(sin, held(*, 10^9, 10^9)),
        "literal negation in a function" => held(sin, held(-, typemin(Int))),
        "literal absolute value in a function" => held(sin, held(abs, typemin(Int))),
        "negative power of a literal" => held(^, 2, -1),
        "negative power of an irrational" => held(^, pi, -1),
    )
    @testset "$name" for (name, f) in deferred
        # The backend integrates some of these itself.
        @test !SymbolicIntegration._risch_exact_arithmetic(Symbolics.unwrap(f))
        @test !SymbolicIntegration._risch_native_safe(Symbolics.unwrap(f))
    end

    # Literal coefficients without parameters are exact for every integer type.
    types = (Bool, Int8, Int16, Int32, Int64, Int128, BigInt, unsigned_types...)
    @testset "exact $T literals" for T in types
        top = T === Bool ? true : T === BigInt ? big(2)^200 : typemax(T)
        two = T === Bool ? true : T(2)
        cases = (
            Num(top) => big(top),
            Num(T === Bool ? 1 // 1 : top // one(T)) => big(top) // 1,
            held(+, top, top) => 2 * big(top),
            held(*, top, top) => big(top)^2,
            held(identity, held(*, top, two)) => big(top) * big(two),
            held(^, two, 3) => big(two)^3,
            held(^, T === Bool ? 1 // 1 : two // one(T), -1) => 1 // big(two),
        )
        for (f, coefficient) in cases
            result = integrate(f, x, RischMethod(catch_errors = false))
            for at in (-3, typemax(Int))
                @test Symbolics.value(substitute(result, Dict(x => at); fold = Val(true))) ==
                    coefficient * at
            end
        end
    end

    accepted = (
        "floating literal and unsigned literal" => held(*, 0.5, UInt(6)),
        "floating literal and narrow literal" => held(+, Int8(100), 0.5f0),
        "signed literal and parameter" => held(*, 100, a),
        "typed signed parameter" => sin(n) + 2 * a,
        "integer quotient" => held(/, 1, 3),
        "irrational power" => 2^Num(pi),
    )
    @testset "$name" for (name, f) in accepted
        result = integrate(f, x, RischMethod(catch_errors = false))
        values = Dict{Num, Real}(a => Int8(8), n => 8, x => -2)
        evaluate(expr) = Symbolics.value(substitute(expr, values; fold = Val(true)))
        @test evaluate(result) ≈ evaluate(f) * -2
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
