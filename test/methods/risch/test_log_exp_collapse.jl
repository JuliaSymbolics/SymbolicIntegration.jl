using Test
using SymbolicIntegration
using Symbolics
import SymbolicUtils

@testset "[Risch] log(exp(u)) and exp(c*log(u))" begin
    @variables x
    collapse(e) = SymbolicIntegration.collapse_log_exp(Symbolics.unwrap(e))
    @test isequal(collapse(log(exp(cos(x)))), Symbolics.unwrap(cos(x)))
    @test isequal(collapse(exp(log(x + 1))), Symbolics.unwrap(x + 1))
    @test isequal(collapse(exp(-log(x))), Symbolics.unwrap(x^-1))
    @test collapse(exp(x)) === nothing
    @test collapse(exp(x * log(x))) === nothing
    @test collapse(log(x)) === nothing
    @test collapse(sin(x)) === nothing
    @test SymbolicIntegration.has_complex_constant(SymbolicUtils.Const{SymbolicUtils.SymReal}(1 + 2im))
    @test !SymbolicIntegration.has_complex_constant(Symbolics.unwrap(2x + 1))

    points = (0.31, 0.67, 1.13, 1.71, 2.29)
    cases = (
        log(exp(cos(x))),
        exp(2x) * log(exp(x)),
        x * log(exp(x)),
        log(exp(x^2 + 1)) / x,
        exp(3 * log(x) / 2) / x,
        exp(log(x)) * exp(x),
        exp(-2 * log(x)) * log(x),
    )
    @testset "$f" for f in cases
        F = integrate(f, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        integrand = build_function(f, x; expression = Val(false))
        slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
        for p in points
            @test isapprox(slope(p), integrand(p); rtol = 1.0e-10, atol = 1.0e-12)
        end
    end
end

@testset "[Risch] Timofeev 569 exp(log(cos(x))) rewrite" begin
    @variables x
    # `log(cos(x))` is real only where `cos(x) > 0`.
    f = (exp(log(cos(x))) + exp(-log(cos(x)))) * tan(x)
    F = integrate(f, x, RischMethod(catch_errors = false))
    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
    integrand = build_function(f, x; expression = Val(false))
    slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
    for p in (-1.13, -0.67, -0.31, 0.31, 0.67, 1.13)
        @test isapprox(slope(p), integrand(p); rtol = 1.0e-10, atol = 1.0e-12)
    end
end

@testset "[Risch] branch-preserving log/exp collapse" begin
    @variables x
    for coefficient in (4, 4.0, 2)
        radicand = coefficient * x^2
        radical = exp((1 // 2) * log(radicand))
        collapsed = SymbolicIntegration.collapse_log_exp(Symbolics.unwrap(radical))
        @test isequal(
            collapsed, SymbolicUtils.term(^, Symbolics.unwrap(radicand), 1 // 2)
        )

        integrand = radical * atan(x, 1)
        for methods in ((RischMethod(),), ())
            F = integrate(integrand, x, methods...)
            if !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
                slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
                for p in (big"-0.5", big"0.5")
                    expected = sqrt(BigFloat(coefficient)) * abs(p) * atan(p, one(p))
                    @test isapprox(slope(p), expected; rtol = big"1e-40")
                end
            end
        end
    end

    for (integrand, slope) in (
            (exp((1 // 2) * log(4 * (1 + x))), p -> sqrt(4 * (1 + p))),
            (exp((2 // 1) * log(x)), p -> p^2),
        )
        F = integrate(integrand, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        derivative = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
        @test derivative(0.5) ≈ slope(0.5)
    end
end

@testset "[Risch] log/exp collapse to constants" begin
    @variables x
    for catch_errors in (true, false)
        method = RischMethod(; catch_errors)
        @test isequal(integrate(exp(log(x)) / x, x, method), x)
        @test isequal(integrate(log(exp(x)) - x, x, method), Symbolics.Num(0))
    end
end

struct PureOperator <: SymbolicUtils.Operator end
(op::PureOperator)(z::Num) = Num(SymbolicUtils.term(op, Symbolics.unwrap(z); type = Real))
(::PureOperator)(z::Real) = z

struct VectorOperator <: SymbolicUtils.Operator end
SymbolicUtils.promote_symtype(::VectorOperator, ::Type, ::Type) = Vector{Real}
SymbolicUtils.promote_shape(::VectorOperator, ::SymbolicUtils.ShapeT, ::SymbolicUtils.ShapeT) =
    SymbolicUtils.ShapeVecT((1:2,))
(op::VectorOperator)(z::Num) = Symbolics.wrap(
    SymbolicUtils.term(op, Symbolics.unwrap(z), SymbolicUtils.Const{SymbolicUtils.SymReal}(1))
)
(::VectorOperator)(z::Real, ::Real) = [z, 2z]

@static if isdefined(Symbolics, Symbol("@symstruct")) && isdefined(Symbolics, :SymbolicGetproperty)
    struct RecordEntry
        value::Float64
    end
    Symbolics.@symstruct RecordEntry
    struct OperatorRecord
        value::Float64
        entries::Vector{RecordEntry}
    end
    Symbolics.@symstruct OperatorRecord begin
        shape(:entries) = (1:2,)
    end
    struct RecordOperator <: SymbolicUtils.Operator end
    SymbolicUtils.promote_symtype(::RecordOperator, ::Type) = OperatorRecord
    (op::RecordOperator)(z::Num) = Symbolics.wrap(SymbolicUtils.term(op, Symbolics.unwrap(z)))
    (::RecordOperator)(z::Real) = OperatorRecord(z, [RecordEntry(z), RecordEntry(2z)])
end

@testset "[Risch] log/exp collapse inside symbolic operators" begin
    @variables x t u(t) cb(..) vec_cb(..)[1:2] xs[1:2]
    projected(z) = VectorOperator()(z)[1]
    operators = (Differential(t), PureOperator(), projected)
    callbacks = (cb, z -> vec_cb(z)[1])
    if isdefined(Symbolics, Symbol("@symstruct")) && isdefined(Symbolics, :SymbolicGetproperty)
        @variables record_cb(..)::OperatorRecord
        op = RecordOperator()
        field(z) = op(z).value
        nested(z) = op(z).entries[1].value
        derivative_field(z) = Symbolics.wrap(Differential(t)(Symbolics.unwrap(op(z)))).value
        operators = (operators..., field, nested, derivative_field)
        callbacks = (callbacks..., z -> record_cb(z).value, z -> record_cb(z).entries[1].value)
    end
    if isdefined(Symbolics, :NormalDerivative)
        operators = (operators..., Symbolics.NormalDerivative(Symbolics.DomainSets.UnitInterval()))
    end
    a = 1 + u^2
    @testset "$D" for D in operators
        integrand = 1 / (1 + x^2) + D(log(exp(u))) - D(u)
        for catch_errors in (true, false)
            method = RischMethod(; catch_errors)
            @test isequal(integrate(integrand, x, method), atan(x))
            for (exponent, power) in ((2 // 1, a^2), (1 // 2, a^(1 // 2))), c in (Float64(exponent), exponent)
                f = 1 / (1 + x^2) + D(exp(c * log(a))) - D(power)
                @test isequal(integrate(f, x, method), atan(x))
            end
        end
        cases = [(1 / (1 + x^2) + D(c(log(exp(t)))) - D(c(t)), x) for c in callbacks]
        push!(cases, (1 / (1 + xs[1]^2) + D(log(exp(u))) - D(u), xs[1]))
        for (opaque, v) in cases
            @test_throws SymbolicIntegration.NotImplementedError integrate(opaque, v, RischMethod(catch_errors = false))
            @test isequal(
                Symbolics.unwrap(integrate(opaque, v, RischMethod())),
                SymbolicIntegration.∫(Symbolics.unwrap(opaque), Symbolics.unwrap(v)),
            )
        end
    end
end

@testset "[Risch] log/exp collapse inside scalar dependent calls" begin
    @variables x t::Float64 n::Int q::Rational{Int} cb(..) cb2(..) vec_cb(..)[1:2]
    rational = 1 / (1 + x^2)
    pure_callback(z::Float64) = z * z + 1
    cases = (
        (cb(log(exp(t))), cb(t)),
        (cb(exp(log(t))), cb(t)),
        (cb(1 + log(exp(t))), cb(1 + t)),
        (cb(sin(log(exp(t)))), cb(sin(t))),
        (cb(log(exp(t)) + t), cb(2t)),
        (cb(log(exp(log(exp(t))))), cb(t)),
        (cb(1 + exp(log(t))), cb(1 + t)),
        (cb2(cb(log(exp(t)))), cb2(cb(t))),
        (cb2(cb(1 + log(exp(t)))), cb2(cb(1 + t))),
    )
    @testset "$lhs - $rhs" for (lhs, rhs) in cases
        f = rational + lhs - rhs
        integrand = build_function(f, x, t, cb, cb2; expression = Val(false))
        for catch_errors in (true, false)
            result = integrate(f, x, RischMethod(; catch_errors))
            @test isequal(result, atan(x))
            slope = build_function(Symbolics.derivative(result, x), x; expression = Val(false))
            for (point, sample) in ((0.75, 0.3), (0.75, 1.3), (0.75, 2.0), (-0.25, 1.0))
                @test integrand(point, sample, pure_callback, pure_callback) ≈ inv(1 + point^2)
                @test slope(point) ≈ integrand(point, sample, pure_callback, pure_callback)
            end
        end
    end

    typed_callback(::Float64) = 0.25
    typed_callback(::Int) = 1.5
    typed_callback(::Rational) = 1.5
    typed_callback(::BigFloat) = 1.5
    typed_cases = (
        (rational + cb(log(exp(n))) - cb(n), n, 0),
        (rational + cb2(cb(1 + log(exp(n)))) - cb2(cb(1 + n)), n, 0),
        (rational + cb(1 + log(exp(t)) - t) - cb(1), t, 2.0),
        (rational + cb(exp(2 * log(q))) - cb(q^2), q, 3 // 2),
        (rational + cb(t^2) - cb(exp(big(2) * log(t))), t, 1.3),
    )
    for (f, arg, sample) in typed_cases
        integrand = build_function(f, x, arg, cb, cb2; expression = Val(false))
        outer(z::Float64) = z
        @test integrand(0.75, sample, typed_callback, outer) ≈ 0.64 + 0.25 - 1.5
    end
    projected = rational + cb(vec_cb(1 + log(exp(t)))[1]) - cb(vec_cb(1 + t)[1])
    for f in (first.(typed_cases)..., projected)
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        @test isequal(
            Symbolics.unwrap(integrate(f, x, RischMethod())),
            SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)),
        )
    end

    @testset "Discontinuous and numerically distinct scalar callback arguments" begin
        function assert_preserved(expr)
            @test_throws SymbolicIntegration.NotImplementedError integrate(
                expr, x, RischMethod(catch_errors = false)
            )
            uneval = Symbolics.unwrap(integrate(expr, x, RischMethod(catch_errors = true)))
            @test isequal(uneval, SymbolicIntegration.∫(Symbolics.unwrap(expr), Symbolics.unwrap(x)))
            @test SymbolicUtils.arguments(uneval)[1] === Symbolics.unwrap(expr)
            @test SymbolicUtils.arguments(uneval)[2] === Symbolics.unwrap(x)
        end

        floor_diff = rational + cb(floor(log(exp(t)))) - cb(floor(t))
        eval_floor = build_function(floor_diff, x, t, cb; expression = Val(false))
        @test eval_floor(0.75, prevfloat(1.0), identity) == inv(1 + 0.75^2) + 1.0
        @test eval_floor(0.75, 0.3, identity) == inv(1 + 0.75^2)
        assert_preserved(floor_diff)

        scaled_diff = rational + cb(exp(2 * log(t))) - cb(t^2)
        eval_scaled = build_function(scaled_diff, x, t, cb; expression = Val(false))
        threshold(z) = Float64(z > 9.0)
        @test eval_scaled(0.75, 3.0, threshold) == inv(1 + 0.75^2) + 1.0
        assert_preserved(scaled_diff)

        @variables a::Float64 b::Float64
        product_diff = rational + cb(exp(160 * log(a * b))) - cb(a^160 * b^160)
        eval_product = build_function(product_diff, x, a, b, cb; expression = Val(false))
        is_fin(z) = Float64(isfinite(z))
        @test eval_product(0.75, 100.0, 0.01, is_fin) == inv(1 + 0.75^2) + 1.0
        assert_preserved(product_diff)

        extreme_exp = rational + cb(exp(typemin(Int) * log(t)))
        eval_extreme = build_function(extreme_exp, x, t, cb; expression = Val(false))
        @test eval_extreme(0.75, 1.0, identity) == inv(1 + 0.75^2) + 1.0
        assert_preserved(extreme_exp)
    end
end

@testset "[Risch] exact coefficients during log/exp collapse" begin
    @variables x
    # 10 times the exact binary value of 0.1 is 1 + 2^-54.
    integrand = (Int64(1) << 54) * (10.0 * log(exp(0.1 * x)) - x)
    F = integrate(integrand, x, RischMethod(catch_errors = false))
    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
    slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
    @test slope(big"-0.5") == big"-0.5"
    @test slope(big"0.5") == big"0.5"
end

@testset "[Risch] integer powers of collapsed radicals" begin
    @variables x
    radical = exp((1 // 2) * log(4x^2))
    points = (big"-0.5", big"0.5")
    for (integrand, expected) in (
            (exp(3 * log(radical)) - 8x^3, p -> 8abs(p)^3 - 8p^3),
            (x * radical, p -> 2p * abs(p)),
        )
        F = integrate(integrand, x, RischMethod())
        if SymbolicIntegration.contains_int(Symbolics.unwrap(F))
            @test isequal(SymbolicUtils.arguments(Symbolics.unwrap(F))[1], Symbolics.unwrap(integrand))
        else
            slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
            for p in points
                @test slope(p) ≈ expected(p)
            end
        end
    end

    F = integrate(exp(2 * log(radical)), x, RischMethod(catch_errors = false))
    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
    slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
    for p in points
        @test slope(p) == 4p^2
    end
end
