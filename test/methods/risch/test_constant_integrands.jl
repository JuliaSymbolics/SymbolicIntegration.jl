using Symbolics: Integral
using SymbolicUtils: term

function native_outcome(evaluate)
    try
        value = evaluate()
        return (value, typeof(value))
    catch err
        return typeof(err)
    end
end

risch_outcome(expr, point) =
    native_outcome(() -> Symbolics.value(substitute(expr, point; fold = Val(true))))

# The antiderivative evaluates as `value(f) * value(x)` in native arithmetic and differentiates to `f`.
function test_native_product(f, x, point, catch_errors)
    result = integrate(f, x, RischMethod(; catch_errors))
    coefficient = risch_outcome(f, point)
    expected = coefficient isa Tuple ? native_outcome(() -> coefficient[1] * point[x]) : coefficient
    @test isequal(risch_outcome(result, point), expected)
    return @test isequal(risch_outcome(expand_derivatives(Differential(x)(result)), point), coefficient)
end

function test_backend_result(f, x, catch_errors)
    outcome(integrator) = try
        Num(integrator())
    catch err
        typeof(err)
    end
    f_symbolic, x_symbolic = Symbolics.unwrap(f), Symbolics.unwrap(x)
    backend = outcome() do
        SymbolicIntegration.integrate_risch(
            f_symbolic, x_symbolic;
            catchNotImplementedError = catch_errors, catchAlgorithmFailedError = catch_errors
        )
    end
    return @test isequal(outcome(() -> integrate(f, x, RischMethod(; catch_errors))), backend)
end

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

@testset "Risch parameter coefficients are evaluated before multiplication by x" begin
    @variables x a b
    operations = (
        "parameter" => a,
        "product" => a * b,
        "quotient" => a / b,
        "sum" => a + b,
        "power" => a^3,
        "function call" => sin(a),
        "nested" => sqrt(a / b) * (a - b) / b,
    )
    points = (
        (Float16(8192), Float16(1024), Float16(10)),
        (Float16(4096), Float16(0.25), Float16(32)),
        (2.0, 3.0, 5.0),
        (10^9, 10^9, 10^10),
        (big(2), big(3), big(5)),
        (2 // 3, 5 // 7, 11 // 13),
    )
    @testset "$name at $values, catch_errors=$catch_errors" for (name, f) in operations,
            values in points, catch_errors in (true, false)
        test_native_product(f, x, Dict(a => values[1], b => values[2], x => values[3]), catch_errors)
    end
end

@testset "Risch literal coefficients are evaluated before multiplication by x" begin
    @variables x
    held(op, args...) = Num(term(op, args...; type = Real))
    literals = (
        Num(0), Num(1), Num(-1), Num(3), Num(Int8(3)), Num(true), Num(1 // 3), Num(-0.0),
        Num(Float16(0.1)), Num(big(2)^70), Num(big"0.1"),
        held(+, Int16(30000), Int16(30000)), held(*, typemax(Int), 2), held(/, 1, 3),
        held(+, typemax(Int), 1, 0.5), held(sin, held(*, 10^9, 10^9)), held(sin, held(-, typemin(Int))),
        held(^, 2, -1), held(^, pi, -1), held(-, held(+, Float16(2048), 1), Float16(2048)),
    )
    @testset "$f at x = $(repr(at)), catch_errors=$catch_errors" for f in literals,
            at in (Int8(4), -3, typemax(Int), Float16(4), 2.0, big(3), 2 // 5),
            catch_errors in (true, false)
        test_native_product(f, x, Dict(x => at), catch_errors)
    end

    @testset "$T literal arithmetic" for T in (Bool, Int8, Int16, Int32, Int64, Int128, BigInt)
        top = T === Bool ? true : T === BigInt ? big(2)^200 : typemax(T)
        two = T === Bool ? true : T(2)
        cases = (
            Num(top),
            Num(T === Bool ? 1 // 1 : top // one(T)),
            held(+, top, top),
            held(*, top, top),
            held(identity, held(*, top, two)),
            held(^, two, 3),
            held(^, T === Bool ? 1 // 1 : two // one(T), -1),
            held(sin, held(+, two, two)),
        )
        for f in cases, at in (-3, typemax(Int)), catch_errors in (true, false)
            test_native_product(f, x, Dict(x => at), catch_errors)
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
            ("$T product", held(*, fraction, Int8(3)), fraction * Int8(3)),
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

@testset "Risch parameter coefficients use native arithmetic" begin
    @variables x n::Int m::Int
    for catch_errors in (true, false)
        method = RischMethod(; catch_errors)
        products = (integrate(n * m, x, method), integrate(n^2, x, method))
        evaluate(value) = map(products) do F
            Symbolics.value(substitute(F, Dict(x => 10, n => value, m => value); fold = Val(true)))
        end
        @test allequal(evaluate(10^9))
        @test evaluate(big(10)^9) == (big(10)^19, big(10)^19)
    end
end

@testset "Risch constant shortcut selection" begin
    @variables x a n::Int u::UInt s::Int8
    held(op, args...) = Num(term(op, args...; type = Real))
    unsigned_types = (UInt8, UInt16, UInt32, UInt64, UInt128)
    unsigned_literals = (
        (T(2) for T in unsigned_types)...,
        (T(2) // T(3) for T in unsigned_types)...,
    )
    unsigned_coefficients = (
        (Num(c) for c in unsigned_literals)...,
        (held(*, c, a) for c in unsigned_literals)...,
        (held(+, a, c) for c in unsigned_literals)...,
        (held(sin, held(*, c, a)) for c in unsigned_literals)...,
        (held(sin, held(+, c, c)) for c in unsigned_literals)...,
        (T(2) * a for T in (UInt64, UInt128))...,
        (a + T(2) for T in (UInt64, UInt128))...,
        (T(2) * Num(pi) for T in (UInt64, UInt128))...,
        held(*, 0.5, UInt(6)),
    )
    @testset "unsigned literal in $f, catch_errors=$catch_errors" for f in unsigned_coefficients,
            catch_errors in (true, false)
        test_backend_result(f, x, catch_errors)
    end

    accepted = (
        ("canonical $T literal" => T(100) * a for T in (UInt8, UInt16, UInt32, Int8, Int16, Int32))...,
        "floating literal and narrow literal" => held(+, Int8(100), 0.5f0),
        "signed literal and parameter" => held(*, 100, a),
        "narrow literal and parameter" => held(*, Int8(100), a),
        "typed signed parameter" => sin(n) + 2 * a,
        "typed parameter product" => sin(2n) + s * s,
        "typed unsigned parameter" => sin(u),
        "irrational power" => 2^Num(pi),
    )
    point = Dict{Num, Real}(a => Int8(8), n => 8, s => Int8(3), u => UInt(5), x => -2)
    @testset "$name, catch_errors=$catch_errors" for (name, f) in accepted, catch_errors in (true, false)
        test_native_product(f, x, point, catch_errors)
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
    for (name, f) in cases, catch_errors in (true, false)
        @testset "$name, catch_errors=$catch_errors" begin
            result = integrate(f, x, RischMethod(; catch_errors))
            @test isequal(expand_derivatives(Differential(x)(result)), f)
            test_native_product(f, x, Dict(a => 0.5, x => 2), catch_errors)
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
