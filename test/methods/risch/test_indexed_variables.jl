using Test
using ForwardDiff: ForwardDiff
using SymbolicIntegration
using Symbolics
using SymbolicUtils: SymbolicUtils

struct IndexedCallback
    y::Float64
end
(c::IndexedCallback)(::Float64) = [c.y, 2.0]
(::IndexedCallback)(::Rational) = [1.3, 2.0]

struct FloatOnlyCallback
    y::Float64
end
(c::FloatOnlyCallback)(::Float64) = [c.y, 2.0]

struct NumericCast <: SymbolicUtils.Operator end
(op::NumericCast)(v::Num, ::Type{T}) where {T <: Real} =
    Num(SymbolicUtils.term(op, Symbolics.unwrap(v); type = T))

function SymbolicUtils.Code.function_to_expr(::NumericCast, node, state)
    arg = SymbolicUtils.Code.toexpr(only(SymbolicUtils.arguments(node)), state)
    return Expr(:call, SymbolicUtils.symtype(node), arg)
end

struct TypedRead end
(::TypedRead)(::Float64) = [0.25, 0.0]
(::TypedRead)(::Int) = [1.5, 0.0]

struct CalibratedRead <: SymbolicUtils.Operator end
struct Calibration end
struct ChannelLabel end

function SymbolicUtils.Code.function_to_expr(::CalibratedRead, node, state)
    return :(Float64($(SymbolicUtils.getmetadata(node, Calibration))))
end

tagged_read(x) = x
Symbolics.@register_symbolic tagged_read(x::Real)::Real

function SymbolicUtils.Code.function_to_expr(::typeof(tagged_read), node, state)
    calibration = SymbolicUtils.getmetadata(first(SymbolicUtils.arguments(node)), Calibration, 0)
    return :(Float64($(SymbolicUtils.Code.toexpr(calibration, state))))
end

default_read(x) = x
Symbolics.@register_symbolic default_read(x::Real)::Real

function SymbolicUtils.Code.function_to_expr(::typeof(default_read), node, state)
    return :(Float64($(SymbolicUtils.getmetadata(first(SymbolicUtils.arguments(node)), Symbolics.VariableDefaultValue, 0))))
end

function test_declared_callback_lowering()
    @variables x t cb(..) calibrated(..)
    tag(node, value) = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(node), Calibration, Symbolics.unwrap(value)))
    tagged_argument = calibrated(tag(t, x))
    tagged_call = tag(calibrated(t), 2x)
    for (term, reference) in (
            (cb(t) * tagged_argument, (p, q) -> p * q),
            (cb(tagged_argument), (p, q) -> p),
            (cb(tagged_call), (p, q) -> 2p),
            (calibrated(t), (p, q) -> p),
        )
        integrand = inv(1 + x^2) + term
        evaluate = Symbolics.build_function(integrand, x, t, cb, calibrated; expression = Val(false))
        for point in (0.3, 0.75)
            @test evaluate(point, 2.0, identity, identity) ≈ inv(1 + point^2) + reference(point, 2.0)
        end
        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, RischMethod(catch_errors = false))
        raw = Symbolics.unwrap(integrand)
        uneval = Symbolics.unwrap(integrate(integrand, x, RischMethod()))
        @test isequal(uneval, SymbolicIntegration.∫(raw, Symbolics.unwrap(x)))
        @test first(SymbolicUtils.arguments(uneval)) === raw
    end
    return
end

@testset "[Risch] Declared callbacks with custom lowering" begin
    @eval function SymbolicUtils.Code.function_to_expr(
            op::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, node, state::SymbolicUtils.Code.LazyState
        )
        if SymbolicUtils.issym(op) && nameof(op) === :calibrated
            argument = only(SymbolicUtils.arguments(node))
            calibration = SymbolicUtils.getmetadata(
                node, Calibration, SymbolicUtils.getmetadata(argument, Calibration, nothing)
            )
            return calibration === nothing ? :x : SymbolicUtils.Code.toexpr(calibration, state)
        end
        return invoke(SymbolicUtils.Code.function_to_expr, Tuple{Any, Any, Any}, op, node, state)
    end
    lowering = Base.invokelatest(
        which, SymbolicUtils.Code.function_to_expr,
        Tuple{SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, Any, SymbolicUtils.Code.LazyState}
    )
    try
        Base.invokelatest(test_declared_callback_lowering)
    finally
        Base.delete_method(lowering)
    end
end

@testset "[Risch] Indexed and non-scalar symbolic variables" begin
    strict = RischMethod(catch_errors = false)
    relaxed = RischMethod(catch_errors = true)
    @variables x a t k::Int xs[1:2] A[1:2, 1:2] u(t) us(t)[1:2]

    @testset "Issue #262 reproducer" begin
        result = integrate(1 / (1 + xs[1]^2), xs[1], strict)
        @test result isa Num
        @test isequal(result, atan(xs[1]))
        f_eval = Symbolics.build_function(result, xs[1]; expression = Val(false))
        dresult = Symbolics.derivative(result, xs[1])
        df_eval = Symbolics.build_function(dresult, xs[1]; expression = Val(false))
        for point in (0.25, 0.75, 1.5)
            @test isapprox(f_eval(point), atan(point); rtol = 1.0e-12)
            @test isapprox(df_eval(point), 1 / (1 + point^2); rtol = 1.0e-12)
        end
    end

    @testset "Supported variable forms" begin
        for v in (xs[1], xs[2], A[1, 2], u, us[1], Num(getindex(Symbolics.unwrap(xs), Symbolics.unwrap(k))))
            @testset "$(v)" begin
                result = integrate(1 / (1 + v^2), v, strict)
                @test result isa Num
                @test isequal(result, atan(v))
            end
        end
    end

    @testset "Held indexed coefficient" begin
        v = xs[1]
        held = Num(SymbolicUtils.term(*, Int8(32), Int8(8); type = Real))
        f = held + v
        evaluate = Symbolics.build_function(f, v; expression = Val(false))
        @test evaluate(0.75) == 0.75
        for method in (strict, relaxed)
            primitive = integrate(f, v, method)
            derivative = Symbolics.derivative(primitive, v)
            evaluate_slope = Symbolics.build_function(derivative, v; expression = Val(false))
            @test evaluate_slope(0.75) == evaluate(0.75)
        end
    end

    @testset "Held mixed coefficients" begin
        for v in (x, xs[1])
            product = Num(SymbolicUtils.term(*, 0.1, Symbolics.unwrap(v), 10.0; type = Real))
            f = (Int64(1) << 54) * (product - v)
            evaluate = Symbolics.build_function(f, v; expression = Val(false))
            points = (BigFloat("0.75"), BigFloat("-0.75"))
            reference(point) = (BigFloat(0.1) * 10 - 1) * big(2)^54 * point
            for point in points
                @test evaluate(point) == reference(point)
            end
            for method in (strict, relaxed)
                primitive = integrate(f, v, method)
                derivative = Symbolics.derivative(primitive, v)
                evaluate_slope = Symbolics.build_function(derivative, v; expression = Val(false))
                for point in points
                    @test evaluate_slope(point) == reference(point)
                end
            end
        end
    end

    @testset "Risch backend parity with scalar variable" begin
        v = xs[1]
        integrand_cases = (
            ("rational", y -> (3y - 4y^2 + 3y^3) / (1 + y^2), (0.5, 1.25)),
            ("algebraic closure retry", y -> 1 / (y^2 + 2), (0.5, 1.25)),
            ("exponential", y -> y * exp(y), (0.5, 1.25)),
            ("logarithm", y -> log(y)^2, (0.5, 1.5)),
            ("trigonometric rational", y -> 1 / (1 + 2cos(y)), (0.7 + 0im, 1.2 + 0im)),
            ("tangent", y -> tan(y), (0.3, 0.8)),
            ("inverse tangent", y -> y * atan(y)^2, (0.5, 1.25)),
            ("inverse cotangent", y -> acot(y), (0.5, 1.5)),
            ("hyperbolic sine", y -> sinh(y), (0.5, 1.25)),
            ("float linear", y -> 0.1y, (0.5, 1.5)),
            ("float rational", y -> 1 / (1 + 2.5y), (0.5, 1.5)),
            ("linear radical sqrt", y -> y * sqrt(1 + 3y), (0.25, 1.25)),
            ("linear radical cbrt", y -> cbrt(y), (0.25, 1.25)),
            ("transcendental affine radical", y -> exp(sqrt(y)), (0.25, 0.75)),
            ("factor substitution algebraic", y -> y^5 / sqrt(1 - y^6), (0.25, 0.75)),
            ("factor substitution trig", y -> cos(2y) * sqrt(4 - sin(2y)), (0.25, 1.0)),
        )

        for (name, make_f, points) in integrand_cases
            @testset "$name" begin
                fv = make_f(v)
                fx = make_f(x)
                rv = integrate(fv, v, strict)
                rx = integrate(fx, x, strict)
                @test rv isa Num
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(rv))
                @test isequal(collect(Symbolics.get_variables(rv)), [Symbolics.unwrap(v)])

                dv = Symbolics.expand_derivatives(Differential(v)(rv))
                dx = Symbolics.expand_derivatives(Differential(x)(rx))
                for point in points
                    val_v = Symbolics.value(Symbolics.substitute(rv, Dict(v => point); fold = Val(true)))
                    val_x = Symbolics.value(Symbolics.substitute(rx, Dict(x => point); fold = Val(true)))
                    slope_v = Symbolics.value(Symbolics.substitute(dv, Dict(v => point); fold = Val(true)))
                    slope_x = Symbolics.value(Symbolics.substitute(dx, Dict(x => point); fold = Val(true)))
                    T = point isa Complex ? ComplexF64 : Float64
                    @test isapprox(T(val_v), T(val_x); rtol = 1.0e-12, atol = 1.0e-12)
                    @test isapprox(T(slope_v), T(slope_x); rtol = 1.0e-12, atol = 1.0e-12)
                end
            end
        end

        @testset "factor substitution trig derivative" begin
            rv = integrate(cos(2v) * sqrt(4 - sin(2v)), v, strict)
            dv = Symbolics.expand_derivatives(Differential(v)(rv))
            for q in (0.25, 1.0)
                slope = Symbolics.value(Symbolics.substitute(dv, Dict(v => q); fold = Val(true)))
                @test isapprox(Float64(slope), cos(2q) * sqrt(4 - sin(2q)); rtol = 1.0e-12, atol = 1.0e-12)
            end
        end

        @testset "High-degree algebraic residues" begin
            fv = 1 / (v^5 + v + 3)
            rv = integrate(fv, v, strict)
            @test rv isa Num
            @test occursin("algebraic_real", string(rv))
            f_eval = Symbolics.build_function(rv, v; expression = Val(false))
            df_eval = Symbolics.build_function(Symbolics.derivative(rv, v), v; expression = Val(false))
            for point in (-0.5, 0.0, 0.75)
                @test isfinite(Float64(f_eval(point)))
                @test isapprox(Float64(df_eval(point)), 1 / (point^5 + point + 3); rtol = 1.0e-12)
            end
        end

        @testset "Explicit algebraic closure option" begin
            rv = integrate(1 / (v^2 - 2), v, RischMethod(use_algebraic_closure = true, catch_errors = false))
            rx = integrate(1 / (x^2 - 2), x, RischMethod(use_algebraic_closure = true, catch_errors = false))
            @test rv isa Num
            f_eval = Symbolics.build_function(rv, v; expression = Val(false))
            fx_eval = Symbolics.build_function(rx, x; expression = Val(false))
            for point in (0.3, 1.1)
                @test isapprox(f_eval(point), fx_eval(point); rtol = 1.0e-12)
            end
        end

        @testset "Non-elementary partial integral" begin
            rv = integrate(exp(v)^2 + exp(v) / v, v, strict)
            rx = integrate(exp(x)^2 + exp(x) / x, x, strict)
            @test rv isa Num
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(rv))
            @test Symbolics.unwrap(v) in Symbolics.get_variables(rv)
            @test isequal(rv, Symbolics.substitute(rx, Dict(x => v); fold = Val(false)))
        end

        # The split between elementary and unevaluated parts follows the hash
        # order of the two exponentials, so it differs between variable names.
        @testset "Partial integral with independent exponentials" begin
            result = integrate(exp(v) + exp(v^2), v, strict)
            @test result isa Num
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            @test Symbolics.unwrap(v) in Symbolics.get_variables(result)

            u_result = Symbolics.unwrap(result)
            summands = SymbolicUtils.isadd(u_result) ? SymbolicUtils.arguments(u_result) : [u_result]
            slope = sum(summands) do term
                if SymbolicUtils.iscall(term) && SymbolicUtils.operation(term) === SymbolicIntegration.∫
                    integrand, var = SymbolicUtils.arguments(term)
                    @test isequal(var, Symbolics.unwrap(v))
                    return Num(integrand)
                end
                return Symbolics.derivative(Num(term), v)
            end
            slope_eval = Symbolics.build_function(slope, v; expression = Val(false))
            for point in (0.25, 0.75)
                @test isapprox(slope_eval(point), exp(point) + exp(point^2); rtol = 1.0e-12)
            end
        end

        @testset "Dispatch convenience overloads" begin
            one_arg = integrate(1 / (1 + v^2), strict)
            @test one_arg isa Num
            @test isequal(one_arg, atan(v))

            two_arg = integrate(v * atan(v)^2, v)
            @test two_arg isa Num
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(two_arg))
            d_two = Symbolics.build_function(Symbolics.derivative(two_arg, v), v; expression = Val(false))
            for point in (0.5, 1.2)
                @test isapprox(d_two(point), point * atan(point)^2; rtol = 1.0e-12)
            end
        end
    end

    @testset "Unsupported extra symbols and invalid integration variables" begin
        @variables cb(..)
        D = Differential(t)
        base = 1 + u^2
        scaled = exp(2.0 * log(base))
        unsupported_cases = (
            ("opaque callback depending on x", 1 / (1 + x^2) + cb(x), x),
            ("Differential with indexed coordinate", 1 / (1 + xs[1]^2) + D(scaled) - D(base^2), xs[1]),
            ("extra indexed variable", 1 / (1 + xs[1]^2) + xs[2], xs[1]),
            ("extra scalar symbol", 1 / (1 + xs[1]^2) + a, xs[1]),
            ("composite sum variable", 1 / (1 + (xs[1] + 1)^2), xs[1] + 1),
            ("exponential variable", 1 / (1 + exp(xs[1])^2), exp(xs[1])),
            ("trig variable", 1 / (1 + sin(xs[1])^2), sin(xs[1])),
            ("constant variable", 1 / (1 + xs[1]^2), Num(1)),
        )
        for (name, integrand, var) in unsupported_cases
            @testset "$name" begin
                @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, var, strict)
                uneval = integrate(integrand, var, relaxed)
                @test uneval isa Num
                @test isequal(
                    Symbolics.unwrap(uneval),
                    SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(var)),
                )
            end
        end
    end

    @testset "Callback argument types stay intact" begin
        @variables arr(..)[1:2]
        v = arr(0.1)[1]
        f = v * exp(v) + log(v)^2 + atan(v)
        result = integrate(f, v, strict)
        @test result isa Num
        R = Symbolics.build_function(result, arr; expression = Val(false))
        F(y) = (y - 1) * exp(y) + y * (log(y)^2 - 2log(y) + 2 + atan(y)) - log1p(y^2) / 2
        @test isapprox(
            R(IndexedCallback(0.8)) - R(IndexedCallback(0.2)), F(0.8) - F(0.2);
            rtol = 1.0e-12
        )
        @test_nowarn R(FloatOnlyCallback(0.8))
    end

    @testset "Callback argument identity" begin
        @variables cb(..)[1:2]
        float_atom = cb(0.5)[1]
        rational_atom = cb(1 // 2)[1]
        for (var, other) in ((float_atom, rational_atom), (rational_atom, float_atom))
            integrand = 1 / (1 + other^2)
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, var, strict)
            uneval = integrate(integrand, var, relaxed)
            @test uneval isa Num
            @test isequal(
                Symbolics.unwrap(uneval),
                SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(var)),
            )
        end
        result = integrate(1 / (1 + float_atom^2), float_atom, strict)
        @test result isa Num
        @test isequal(result, atan(float_atom))
        dresult = Symbolics.derivative(result, float_atom)
        R = Symbolics.build_function(result, cb; expression = Val(false))
        dR = Symbolics.build_function(dresult, cb; expression = Val(false))
        for y in (0.25, 0.75)
            callback = IndexedCallback(y)
            @test isapprox(R(callback), atan(y); rtol = 1.0e-12)
            @test isapprox(dR(callback), 1 / (1 + y^2); rtol = 1.0e-12)
        end
        slope = Symbolics.value(Symbolics.substitute(dresult, Dict(float_atom => 0.2); fold = Val(true)))
        @test isapprox(Float64(slope), 1 / (1 + 0.2^2); rtol = 1.0e-12)
    end

    @testset "Callback arguments with different symbolic result types" begin
        @variables sensor(..)[1:2] sample_id
        cast = NumericCast()
        v = sensor(cast(sample_id, Float64))[1]
        other = sensor(cast(sample_id, Int))[1]
        f = 1 / (1 + other^2)
        evaluate(g) = Symbolics.build_function(g, sample_id, sensor; expression = Val(false))(1, TypedRead())
        @test evaluate(v) == 0.25
        @test evaluate(other) == 1.5
        @test evaluate(f) ≈ 1 / (1 + 1.5^2)
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, v, strict)
        @test isequal(
            Symbolics.unwrap(integrate(f, v, relaxed)),
            SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(v)),
        )
        for method in (strict, relaxed)
            @test isequal(integrate(1 / (1 + v^2), v, method), atan(v))
        end

        shaped(n) = SymbolicUtils.term(
            cast, Symbolics.unwrap(sample_id); type = Vector{Real}, shape = SymbolicUtils.ShapeVecT((1:n,))
        )
        @test !SymbolicIntegration.same_risch_atom(shaped(2), shaped(3))
    end

    @testset "Callback arguments with code generation metadata" begin
        @variables reading::Float64 sensor(..)[1:2]
        calibrated(n) = Num(
            SymbolicUtils.setmetadata(
                SymbolicUtils.term(CalibratedRead(), Symbolics.unwrap(reading); type = Float64), Calibration, n
            )
        )
        v, other = sensor(calibrated(1))[1], sensor(calibrated(2))[1]
        f = inv(1 + v^2)
        evaluate(g) = Symbolics.build_function(g, reading, sensor; expression = Val(false))(0.0, z -> [z, 0.0])
        @test evaluate(v) == 1.0
        @test evaluate(other) == 2.0
        @test evaluate(f) == 0.5
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, other, strict)
        uneval = Symbolics.unwrap(integrate(f, other, relaxed))
        @test isequal(uneval, SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(other)))
        @test SymbolicUtils.arguments(uneval)[1] === Symbolics.unwrap(f)
        @test SymbolicUtils.arguments(uneval)[2] === Symbolics.unwrap(other)
        for method in (strict, relaxed)
            result = integrate(f, v, method)
            @test isequal(result, atan(v))
            @test evaluate(result) ≈ atan(1.0)
            @test evaluate(Symbolics.derivative(result, v)) == 0.5
        end
    end

    @testset "Annotated built-in array coordinates" begin
        @variables arr[1:2] other_arr[1:2] reading::Float64 sensor(..)[1:2]
        p = arr[1]
        labelled = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(p), ChannelLabel, "pressure [bar]"))
        relabelled = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(p), ChannelLabel, "outlet [bar]"))
        eval_arr(g) = Symbolics.build_function(g, arr; expression = Val(false))([0.25, 1.0])
        @test eval_arr(p) == 0.25
        @test eval_arr(labelled) == 0.25
        for (integrand, coord) in (
                (inv(1 + p^2), labelled),
                (inv(1 + labelled^2), p),
                (inv(1 + p^2), p),
                (inv(1 + labelled^2), relabelled),
            )
            for method in (strict, relaxed)
                result = integrate(integrand, coord, method)
                @test isequal(result, atan(coord))
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                slope = Symbolics.build_function(Symbolics.derivative(result, coord), arr; expression = Val(false))
                @test slope([0.25, 1.0]) == inv(1 + 0.25^2)
            end
        end
        closed = integrate(
            inv(1 + p^2), labelled, RischMethod(use_algebraic_closure = true, catch_errors = false)
        )
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(closed))
        closed_slope = Symbolics.build_function(Symbolics.derivative(closed, labelled), arr; expression = Val(false))
        @test closed_slope([0.25, 1.0]) ≈ inv(1 + 0.25^2)

        other_idx = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(arr[2]), ChannelLabel, "pressure [bar]"))
        other_sym = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(other_arr[1]), ChannelLabel, "pressure [bar]"))
        for (integrand, coord) in (
                (inv(1 + p^2), other_idx),
                (inv(1 + p^2), other_sym),
            )
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, coord, strict)
            uneval = Symbolics.unwrap(integrate(integrand, coord, relaxed))
            @test isequal(uneval, SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(coord)))
        end

        @variables arr_wide[1:3]
        same_name_wide = SymbolicUtils.Sym{SymbolicUtils.SymReal}(
            :arr; type = SymbolicUtils.symtype(Symbolics.unwrap(arr)), shape = SymbolicUtils.shape(Symbolics.unwrap(arr_wide))
        )
        @test !SymbolicIntegration.same_risch_atom(
            Symbolics.unwrap(labelled),
            SymbolicUtils.term(getindex, same_name_wide, 1; type = SymbolicUtils.symtype(Symbolics.unwrap(p))),
        )
        @test !SymbolicIntegration.same_risch_atom(
            Symbolics.unwrap(labelled),
            SymbolicUtils.term(getindex, Symbolics.unwrap(arr), 1; type = Float64),
        )
        labelled_array = Num(
            SymbolicUtils.term(
                getindex,
                SymbolicUtils.setmetadata(Symbolics.unwrap(arr), ChannelLabel, "pressure [bar]"),
                1; type = SymbolicUtils.symtype(Symbolics.unwrap(p)),
            )
        )
        @test eval_arr(labelled_array) == 0.25
        for (integrand, coord) in (
                (inv(1 + p^2), labelled_array),
                (inv(1 + labelled_array^2), p),
                (inv(1 + labelled^2), labelled_array),
            )
            for method in (strict, relaxed)
                result = integrate(integrand, coord, method)
                @test isequal(result, atan(coord))
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                slope = Symbolics.build_function(Symbolics.derivative(result, coord), arr; expression = Val(false))
                @test slope([0.25, 1.0]) == 0.9411764705882353
            end
        end
        @test SymbolicIntegration.same_risch_atom(Symbolics.unwrap(p), Symbolics.unwrap(labelled_array))

        calibrated_idx(n) = SymbolicUtils.setmetadata(
            SymbolicUtils.term(CalibratedRead(), Symbolics.unwrap(reading); type = Float64), Calibration, n
        )
        @test !SymbolicIntegration.same_risch_atom(
            SymbolicUtils.term(getindex, Symbolics.unwrap(arr), calibrated_idx(1); type = Real),
            SymbolicUtils.term(getindex, Symbolics.unwrap(arr), calibrated_idx(2); type = Real),
        )
    end

    @testset "Annotated callback projections" begin
        @variables reading::Float64 sensor(..)[1:2]
        label(x, value = :pressure) = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(x), ChannelLabel, value))
        closed = RischMethod(use_algebraic_closure = true, catch_errors = false)
        callback(z) = [z + 0.25, 0.0]
        slope_of(result, v) = Symbolics.build_function(
            Symbolics.derivative(result, v), reading, sensor; expression = Val(false)
        )(0.25, callback)
        value_of(g) = Symbolics.build_function(g, reading, sensor; expression = Val(false))(0.25, callback)
        function check_projection(integrand, coord)
            for method in (strict, relaxed, closed)
                result = integrate(integrand, coord, method)
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                @test slope_of(result, coord) ≈ value_of(integrand)
            end
        end

        @testset "Annotation on the read" begin
            for arg in (0.25, reading, reading + 0.0)
                v = sensor(arg)[1]
                vtag = label(v)
                @test value_of(inv(1 + v^2)) ≈ 0.8
                @test value_of(inv(1 + vtag^2)) ≈ 0.8
                check_projection(inv(1 + v^2), vtag)
                check_projection(inv(1 + vtag^2), v)
                check_projection(inv(1 + vtag^2), label(v, :outlet))
            end
        end

        @testset "Annotation on a callback argument" begin
            for (plain, tagged) in (
                    (sensor(reading)[1], sensor(label(reading))[1]),
                    (sensor(reading + 0.0)[1], sensor(label(reading) + 0.0)[1]),
                    (sensor(sin(reading))[1], sensor(sin(label(reading)))[1]),
                    (sensor(reading)[1], label(sensor(label(reading))[1])),
                )
                check_projection(inv(1 + plain^2), tagged)
                check_projection(inv(1 + tagged^2), plain)
                @test !SymbolicIntegration.same_risch_atom(
                    Symbolics.unwrap(plain), Symbolics.unwrap(sensor(reading + 1.0)[1])
                )
            end
        end

        @testset "Different reads stay distinct" begin
            v = sensor(reading)[1]
            for other in (label(sensor(reading)[2]), label(sensor(reading + 1.0)[1]), label(sensor(label(reading) + 1.0)[1]))
                integrand = inv(1 + v^2)
                @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, other, strict)
                uneval = Symbolics.unwrap(integrate(integrand, other, relaxed))
                @test isequal(uneval, SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(other)))
            end
        end
    end

    @testset "Custom code generation reading array annotations" begin
        @variables arr[1:2] sensor(..)[1:2]
        p = arr[1]
        tagged(n) = Num(
            SymbolicUtils.setmetadata(
                SymbolicUtils.term(getindex, Symbolics.unwrap(arr), 1; type = SymbolicUtils.symtype(Symbolics.unwrap(p))),
                Calibration, n
            )
        )
        eval_tagged(g) = Symbolics.build_function(g, arr, sensor; expression = Val(false))([0.25, 1.0], z -> [z, 0.0])
        t1, t2 = sensor(tagged_read(tagged(1)))[1], sensor(tagged_read(tagged(2)))[1]
        g = inv(1 + t1^2)
        @test eval_tagged(t1) == 1.0
        @test eval_tagged(t2) == 2.0
        @test eval_tagged(g) == 0.5
        @test !SymbolicIntegration.same_risch_atom(Symbolics.unwrap(t1), Symbolics.unwrap(t2))
        @test_throws SymbolicIntegration.NotImplementedError integrate(g, t2, strict)
        uneval = Symbolics.unwrap(integrate(g, t2, relaxed))
        @test isequal(uneval, SymbolicIntegration.∫(Symbolics.unwrap(g), Symbolics.unwrap(t2)))
        for method in (strict, relaxed)
            @test isequal(integrate(g, t1, method), atan(t1))
        end
    end

    @testset "Callback summands with metadata-dependent lowering" begin
        @variables cb(..)
        tagged = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(t), Calibration, Symbolics.unwrap(x)))
        calibrated = tagged_read(tagged)
        rational = inv(1 + x^2)
        for (term, expected) in ((cb(calibrated), (p, q) -> p), (cb(t) * calibrated, (p, q) -> p * q))
            integrand = rational + term
            evaluate = Symbolics.build_function(integrand, x, t, cb; expression = Val(false))
            for point in (0.3, 0.75)
                @test evaluate(point, 2.0, identity) ≈ inv(1 + point^2) + expected(point, 2.0)
            end
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, strict)
            uneval = Symbolics.unwrap(integrate(integrand, x, relaxed))
            @test isequal(uneval, SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(x)))
        end

        integrand = rational + cb(t)
        evaluate_integrand = Symbolics.build_function(integrand, x, t, cb; expression = Val(false))
        for method in (strict, relaxed)
            primitive = integrate(integrand, x, method)
            evaluate = Symbolics.build_function(primitive, x, t, cb; expression = Val(false))
            @test ForwardDiff.derivative(p -> evaluate(p, 2.0, identity), 0.75) ≈
                evaluate_integrand(0.75, 2.0, identity)
        end
    end

    @testset "Custom code generation reading default values" begin
        @variables s::Float64 sensor(..)[1:2]
        with_default(n) = Num(SymbolicUtils.setmetadata(Symbolics.unwrap(s), Symbolics.VariableDefaultValue, n))
        evaluate(g) = Symbolics.build_function(g, sensor; expression = Val(false))(z -> [z, 0.0])
        t1, t2 = sensor(default_read(with_default(1.25)))[1], sensor(default_read(with_default(2.25)))[1]
        g = inv(1 + t1^2)
        @test evaluate(t1) == 1.25
        @test evaluate(t2) == 2.25
        @test evaluate(g) == inv(1 + 1.25^2)
        @test !SymbolicIntegration.same_risch_atom(Symbolics.unwrap(t1), Symbolics.unwrap(t2))
        @test_throws SymbolicIntegration.NotImplementedError integrate(g, t2, strict)
        uneval = Symbolics.unwrap(integrate(g, t2, relaxed))
        @test isequal(uneval, SymbolicIntegration.∫(Symbolics.unwrap(g), Symbolics.unwrap(t2)))
        for method in (strict, relaxed)
            result = integrate(g, t1, method)
            @test isequal(result, atan(t1))
            slope = Symbolics.build_function(Symbolics.derivative(result, t1), sensor; expression = Val(false))
            @test slope(z -> [z, 0.0]) == inv(1 + 1.25^2)
        end

        plain1, plain2 = sensor(with_default(1.25))[1], sensor(with_default(2.25))[1]
        @test SymbolicIntegration.same_risch_atom(Symbolics.unwrap(plain1), Symbolics.unwrap(plain2))
    end

    @testset "Callback log-exp rewrite identity" begin
        @variables n::Int cb(..)[1:2]
        v = cb(n)[1]
        foreign = cb(log(exp(n)))[1]
        integrand = 1 / (1 + foreign^2)
        @test !isequal(Symbolics.unwrap(v), Symbolics.unwrap(foreign))
        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, v, strict)
        uneval = integrate(integrand, v, relaxed)
        @test uneval isa Num
        @test isequal(
            Symbolics.unwrap(uneval),
            SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(v)),
        )
        result = integrate(1 / (1 + foreign^2), foreign, strict)
        @test result isa Num
        @test isequal(result, atan(foreign))
        dresult = Symbolics.derivative(result, foreign)
        for point in (0.25, 0.75)
            slope = Symbolics.value(Symbolics.substitute(dresult, Dict(foreign => point); fold = Val(true)))
            @test isapprox(Float64(slope), 1 / (1 + point^2); rtol = 1.0e-12)
        end
        exterior = integrate(log(exp(v)) * exp(2v), v, strict)
        @test exterior isa Num
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(exterior))
        dexterior = Symbolics.derivative(exterior, v)
        for point in (0.3, 0.8)
            slope = Symbolics.value(Symbolics.substitute(dexterior, Dict(v => point); fold = Val(true)))
            @test isapprox(Float64(slope), point * exp(2point); rtol = 1.0e-10, atol = 1.0e-12)
        end
    end

    @testset "Callback signed-zero rewrite identity" begin
        @variables cb(..)[1:2]
        v = cb(big(0) // big(1))[1]
        foreign = cb(-0.0)[1]
        integrand = 1 / (1 + foreign^2)
        @test !isequal(Symbolics.unwrap(v), Symbolics.unwrap(foreign))
        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, v, strict)
        uneval = integrate(integrand, v, relaxed)
        @test uneval isa Num
        @test isequal(
            Symbolics.unwrap(uneval),
            SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(v)),
        )
        result = integrate(1 / (1 + v^2), v, strict)
        @test result isa Num
        @test isequal(result, atan(v))
        dresult = Symbolics.derivative(result, v)
        for point in (0.25, 0.75)
            slope = Symbolics.value(Symbolics.substitute(dresult, Dict(v => point); fold = Val(true)))
            @test isapprox(Float64(slope), 1 / (1 + point^2); rtol = 1.0e-12)
        end
        same_float = integrate(1 / (1 + foreign^2), foreign, strict)
        @test same_float isa Num
        @test isequal(same_float, atan(foreign))
        dsame = Symbolics.derivative(same_float, foreign)
        for point in (0.25, 0.75)
            slope = Symbolics.value(Symbolics.substitute(dsame, Dict(foreign => point); fold = Val(true)))
            @test isapprox(Float64(slope), 1 / (1 + point^2); rtol = 1.0e-12)
        end
    end

    @testset "Indexed callback derivative-factor substitution" begin
        @variables cb(..)[1:2] s
        v = cb(sqrt(s)^3)[1]
        f = cos(2v) * sqrt(4 - sin(2v))
        result = integrate(f, v, strict)
        @test result isa Num
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
        @test isequal(collect(Symbolics.get_variables(result)), [Symbolics.unwrap(v)])
        dv = Symbolics.expand_derivatives(Differential(v)(result))
        for q in (0.25, 1.0)
            slope = Symbolics.value(Symbolics.substitute(dv, Dict(v => q); fold = Val(true)))
            @test isapprox(Float64(slope), cos(2q) * sqrt(4 - sin(2q)); rtol = 1.0e-12, atol = 1.0e-12)
        end
    end

    @testset "Indexed variables with frontend rewrites" begin
        v = xs[1]
        cases = (
            (log(exp(v)) * exp(2v), y -> y * exp(2y)),
            (exp(v) / (1 + exp(2v)), y -> exp(y) / (1 + exp(2y))),
            (2v * sqrt(1 + log(exp(v^2))), y -> 2y * sqrt(1 + y^2)),
        )
        for (f, expected) in cases
            result = integrate(f, v, strict)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            slope = Symbolics.build_function(Symbolics.derivative(result, v), v; expression = Val(false))
            for point in (0.3, 0.8)
                @test isapprox(slope(point), expected(point); rtol = 1.0e-10, atol = 1.0e-12)
            end
        end
    end

    @testset "Scalar integration with cancelling and uncancelled foreign atoms" begin
        @variables a[1:2]
        for foreign in (u, a[1])
            cancelling = 1 / (1 + x^2) + log(exp(foreign)) - foreign
            for mode in (strict, relaxed)
                result = integrate(cancelling, x, mode)
                @test result isa Num
                @test isequal(result, atan(x))
            end

            uncancelled = 1 / (1 + x^2) + foreign
            @test_throws SymbolicIntegration.NotImplementedError integrate(uncancelled, x, strict)
            uneval = integrate(uncancelled, x, relaxed)
            @test uneval isa Num
            @test isequal(
                Symbolics.unwrap(uneval),
                SymbolicIntegration.∫(Symbolics.unwrap(uncancelled), Symbolics.unwrap(x)),
            )
        end
    end

    @testset "Atom classification and linear-time scaling" begin
        @variables cb(..)[1:2] n::Int
        for var in (x, xs[1], A[1, 2], u, us[1], cb(n)[1], Differential(t)(x), Differential(t)(u))
            @test SymbolicIntegration.is_risch_variable(Symbolics.unwrap(var))
        end
        for nonvar in (sin(x), x + 1, exp(x), (xs + xs)[1], Num(1))
            unw = Symbolics.unwrap(nonvar)
            unw isa SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal} &&
                @test !SymbolicIntegration.is_risch_variable(unw)
        end

        function classification_allocations(node)
            SymbolicIntegration.is_risch_variable(node)
            return minimum(@allocated(SymbolicIntegration.is_risch_variable(node)) for _ in 1:5)
        end
        @test iszero(classification_allocations(Symbolics.unwrap(sin(x))))
        @test iszero(classification_allocations(Symbolics.unwrap(xs[1])))

        nested_pair(v, depth) = foldl((acc, _) -> log(exp(acc)), 1:depth; init = v)
        horner_poly(v, deg) = foldl((acc, _) -> 1 + v * acc, 1:deg; init = Num(1))

        for v in (x, xs[1])
            n128 = nested_pair(v, 128)
            n256 = nested_pair(v, 256)
            integrate(n128, v, strict)
            integrate(n256, v, strict)
            alloc128 = minimum(@allocated(integrate(n128, v, strict)) for _ in 1:5)
            alloc256 = minimum(@allocated(integrate(n256, v, strict)) for _ in 1:5)
            @test alloc256 <= 2.5 * alloc128

            res256 = integrate(n256, v, strict)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(res256))
            dres256 = Symbolics.derivative(res256, v)
            for point in (0.25, 0.75)
                slope = Symbolics.value(Symbolics.substitute(dres256, Dict(v => point); fold = Val(true)))
                @test isapprox(Float64(slope), point; rtol = 1.0e-12)
            end
        end

        h128 = horner_poly(x, 128)
        h256 = horner_poly(x, 256)
        function scan_allocations(f, v, expected_nodes = nothing)
            node, coord = Symbolics.unwrap(f), Symbolics.unwrap(v)
            seen = IdDict{Any, Nothing}()
            @test !SymbolicIntegration.has_distinct_risch_atom(node, coord, seen)
            expected_nodes === nothing || @test length(seen) == expected_nodes
            return minimum(1:5) do _
                # Keep identity-table resizing outside the measured traversal.
                cache = sizehint!(IdDict{Any, Nothing}(), 4 * length(seen))
                @allocated SymbolicIntegration.has_distinct_risch_atom(node, coord, cache)
            end
        end
        @test scan_allocations(h256, xs[1], 512) <= 2.5 * scan_allocations(h128, xs[1], 256)

        shared_fraction(v, n) = foldl((g, _) -> (g + 1) / (g + 2), 1:n; init = v)
        @testset "Shared linear-fractional recurrence" begin
            v = xs[1]
            g10, g14 = shared_fraction(v, 10), shared_fraction(v, 14)
            @test scan_allocations(g14, v) <= 2.5 * scan_allocations(g10, v)
            result = integrate(g10, v, strict)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            slope = Symbolics.build_function(Symbolics.derivative(result, v), v; expression = Val(false))
            for point in (0.25, 0.75)
                p, q = point, 1
                for _ in 1:10
                    p, q = p + q, p + 2q
                end
                @test isapprox(slope(point), p / q; rtol = 1.0e-10)
            end
        end

        @testset "Shared callback arguments with different defaults" begin
            @variables s = 0.0
            s0 = s
            @variables s = 1.0
            leaf, equivalent = cb(s0)[1], cb(s)[1]
            @test scan_allocations(shared_fraction(leaf, 14), equivalent, 43) <=
                2.5 * scan_allocations(shared_fraction(leaf, 10), equivalent, 31)
            function callback_pair(n)
                a = cb(shared_fraction(s0, n))[1]
                b = cb(shared_fraction(s, n))[1]
                @test Symbolics.unwrap(a) !== Symbolics.unwrap(b)
                return 1 / (1 + a^2), b
            end
            f, v = callback_pair(10)
            @test scan_allocations(callback_pair(14)...) <= 2.5 * scan_allocations(f, v)
            @test isequal(integrate(f, v, strict), atan(v))

            repeated = Symbolics.unwrap(cb(sin(s0), sin(s0))[1])
            distinct = Symbolics.unwrap(cb(sin(s), sin(x))[1])
            @test !SymbolicIntegration.same_risch_atom(repeated, distinct)
            @test !SymbolicIntegration.same_risch_atom(distinct, repeated)
        end

        hres256 = integrate(h256, x, strict)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(hres256))
        dhres256 = Symbolics.derivative(hres256, x)
        for point in (0.25, 0.5)
            expected_val = sum(point^k for k in 0:256)
            slope = Symbolics.value(Symbolics.substitute(dhres256, Dict(x => point); fold = Val(true)))
            @test isapprox(Float64(slope), expected_val; rtol = 1.0e-10)
        end
    end

    @testset "Coordinate replacement copy-on-change" begin
        v = Symbolics.unwrap(xs[1])
        T = typeof(v)
        coord1 = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:coordinate); type = Real)
        coord2 = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:coordinate); type = Real)
        matched = IdDict{Tuple{Any, Any, Bool}, Nothing}()

        unchanged = foldl((acc, _) -> SymbolicUtils.term(sin, acc; type = Real), 1:512; init = Symbolics.unwrap(x))
        held = SymbolicUtils.term(*, Int8(32), Int8(8); type = Real)
        shared = SymbolicUtils.term(+, v, held; type = Real)
        # Put the unchanged branch before the first changed child so copy-on-change preserves it.
        expr = SymbolicUtils.term(
            +, unchanged, SymbolicUtils.term(sin, shared; type = Real), SymbolicUtils.term(cos, shared; type = Real);
            type = Real,
        )

        # Standalone unchanged branch is reused by identity.
        unchanged_result = SymbolicIntegration.replace_risch_coordinate(
            unchanged, v, coord1, sizehint!(IdDict{T, T}(), 4 * 512), matched,
        )
        @test unchanged_result === unchanged

        result1 = SymbolicIntegration.replace_risch_coordinate(expr, v, coord1, IdDict{T, T}(), matched)
        result2 = SymbolicIntegration.replace_risch_coordinate(expr, v, coord2, IdDict{T, T}(), matched)

        expr_args = SymbolicUtils.arguments(expr)
        args1 = SymbolicUtils.arguments(result1)
        args2 = SymbolicUtils.arguments(result2)

        @test args1[1] === unchanged
        @test args2[1] === unchanged

        shared1_a = only(SymbolicUtils.arguments(args1[2]))
        shared1_b = only(SymbolicUtils.arguments(args1[3]))
        shared2_a = only(SymbolicUtils.arguments(args2[2]))
        shared2_b = only(SymbolicUtils.arguments(args2[3]))
        @test shared1_a === shared1_b
        @test shared2_a === shared2_b
        @test shared1_a !== shared2_a

        # Original input and first result retain their own coordinates and held terms.
        @test SymbolicUtils.arguments(shared)[1] === v
        @test SymbolicUtils.arguments(shared)[2] === held
        @test SymbolicUtils.arguments(only(SymbolicUtils.arguments(expr_args[2])))[1] === v
        @test SymbolicUtils.arguments(shared1_a)[1] === coord1
        @test SymbolicUtils.arguments(shared1_a)[2] === held
        @test SymbolicUtils.arguments(shared2_a)[1] === coord2
        @test SymbolicUtils.arguments(shared2_a)[2] === held

        allocs = minimum(1:5) do _
            # Keep identity-table resizing outside the measured traversal.
            cache = sizehint!(IdDict{T, T}(), 4 * 512)
            @allocated SymbolicIntegration.replace_risch_coordinate(unchanged, v, coord1, cache, matched)
        end
        @test iszero(allocs)
    end

end
