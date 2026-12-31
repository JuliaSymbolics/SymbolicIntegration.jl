using Test
import Libdl
import SymbolicIntegration
using SpecialFunctions
using Symbolics
using SymbolicIntegration: eq
using SymbolicUtils: arguments, iscall, operation

module CustomBranchLogOps
    import Symbolics

    branch_log(t) = t + 7
    Symbolics.@register_symbolic branch_log(t)
end

module CountedOps
    import Symbolics

    counted(t) = t
    Symbolics.@register_symbolic counted(t)
end

module BranchTestOps
    import Symbolics

    symbolicintegration_c_real_atanh(t) = t + 7
    Symbolics.@register_symbolic symbolicintegration_c_real_atanh(t)

    real_only(t) = t
    Symbolics.@register_symbolic real_only(t)
end


@testset "General" begin
    @syms a

    r1 = :(sin(2 * ~x)) => :(2sin(~x) * cos(~x))

    @test SymbolicIntegration.rule2(r1, sin(2a)) !== nothing
end

@testset "Compiled rule right-hand sides" begin
    @syms x
    rhs = quote
        last(("ignored", Base.identity(~a + ~a)))
    end
    rule = :(sin(~a)) => rhs
    @test eq(SymbolicIntegration.rule2(rule, sin(x)), 2x)
    compiled = SymbolicIntegration.compiled_rule_rhs(rhs)
    @test eq(SymbolicIntegration.rule2(rule, sin(3x)), 6x)
    @test SymbolicIntegration.compiled_rule_rhs(rhs) === compiled
    @test SymbolicIntegration.compiled_rule_rhs(copy(rhs)) !== compiled

    unmatched = :(~missing)
    @test SymbolicIntegration.rule2(:(sin(~a)) => unmatched, x) === nothing
    @test !haskey(SymbolicIntegration.RULE_RHS_CACHE, unmatched)
    no_result = :(false ? ~a : nothing)
    @test SymbolicIntegration.rule2(:(sin(~a)) => no_result, sin(x)) === nothing
    @test_throws ErrorException("No match found for variable missing") SymbolicIntegration.rule2(
        :(sin(~a)) => :(true ? ~a : ~missing), sin(x)
    )
end

@testset "defslot" begin
    @syms x
    rp = :(~!a + ~x) => :(~a)
    @test eq(SymbolicIntegration.rule2(rp, x), 0)
    @test eq(SymbolicIntegration.rule2(rp, x + 3), 3)
    rt = :(~!a * ~x) => :(~a)
    @test eq(SymbolicIntegration.rule2(rt, x), 1)
    @test eq(SymbolicIntegration.rule2(rt, x * 3), 3)
    rpo = :((~x)^(~!a)) => :(~a)
    @test eq(SymbolicIntegration.rule2(rpo, x), 1)
    @test eq(SymbolicIntegration.rule2(rpo, x^3), 3)

    # multiple occurrences of the same defslot
    rmo = :((~(!a1) + ~(!b1) * (~x)^~n)^~(!p) * (~(!a2) + ~(!b2) * (~x)^~n)^~(!p)) => :(~p)
    @test SymbolicIntegration.rule2(rmo, (x^3) / sqrt(4 + x^3)) === nothing
    @test eq(SymbolicIntegration.rule2(rmo, (x^3) * (4 + x^3)), 1)
    # predicates with defslots
    rpd = :((~x)^(~!a::iseven) + 2) => :(~a)
    @test eq(SymbolicIntegration.rule2(rpd, x^2 + 2), 2)
    @test SymbolicIntegration.rule2(rpd, x^3 + 2) === nothing
end

@testset "neg exponent" begin
    @syms x
    r = :((~x::(in -> !iscall(in)))^~m) => :(~m)
    @test eq(SymbolicIntegration.rule2(r, 1 / (x^3)), -3)
    @test eq(SymbolicIntegration.rule2(r, (1 / x)^3), -3)
    @test eq(SymbolicIntegration.rule2(r, 1 / x), -1)
    @test eq(SymbolicIntegration.rule2(r, exp(x)), x)
    @test eq(SymbolicIntegration.rule2(r, sqrt(x)), 1 // 2)
    @test eq(SymbolicIntegration.rule2(r, 1 / sqrt(x)), -1 // 2)
    @test eq(SymbolicIntegration.rule2(r, 1 / exp(x)), -x)
end

# This testset is for functions that are shorthand notation for powers, like exp and sqrt
@testset "power shorthand functions in rules" begin
    @syms x
    rs = :(sqrt(~x)) => :(~x)
    @test eq(SymbolicIntegration.rule2(rs, sqrt(x)), x)
    @test eq(SymbolicIntegration.rule2(rs, x^(1 // 2)), x)
    rs = :(exp(~x)) => :(~x)
    @test eq(SymbolicIntegration.rule2(rs, exp(x + 1)), x + 1)
    @test eq(SymbolicIntegration.rule2(rs, ℯ^x), x)
end

@testset "Segment" begin
    @syms x y z
    r = :(sin(+(~~a))) => :(~a)
    @test eq(SymbolicIntegration.rule2(r, sin(1 + x + y + z)), 1 + x + y + z)
end

function test_random_exprs(n_to_check::Int, depth_level::Int)
    max_args = 3
    @syms a b c d f g h i j k l m n o p q r s t u v w x y z
    sym_args = [a, b, c, d, f, g, h, i, j, k, l, m, n, o, p, q, r, s, t, u, v, w, x, y, z]
    exp_args = [:(~a), :(~b), :(~c), :(~d), :(~f), :(~g), :(~h), :(~i), :(~j), :(~k), :(~l), :(~m), :(~n), :(~o), :(~p), :(~q), :(~r), :(~s), :(~t), :(~u), :(~v), :(~w), :(~x), :(~y), :(~z)]
    associative_sym_ops = [(+, 2, max_args), (*, 2, max_args)]
    sym_ops = [associative_sym_ops..., (^, 2, 2), (sqrt, 1, 1), (exp, 1, 1), (log, 1, 1)]
    associative_exp_ops = [(:+, 2, max_args), (:*, 2, max_args)]
    exp_ops = [associative_exp_ops..., (:^, 2, 2), (:sqrt, 1, 1), (:exp, 1, 1), (:log, 1, 1)]
    # build random Expr, that dont get simplified. so no x*x and no x+(z+y) and x*(y*z)
    # depth is the max depth of the recursive expression
    # type = 1: build a Expr, type = 2: build a symbolic expression
    function build_r(depth::Int, type::Int, prev_op = nothing)
        if type == 1
            if prev_op in associative_exp_ops
                op = rand(filter(x -> x != prev_op, exp_ops))
            else
                op = rand(exp_ops)
            end
        else
            if prev_op in associative_sym_ops
                op = rand(filter(x -> x != prev_op, sym_ops))
            else
                op = rand(sym_ops)
            end
        end
        args = []
        if depth == 1
            # bc we dont want to have in the rule x*x or x+x
            tmp_args = []
            if type == 1
                tmp_args = copy(exp_args)
            else
                tmp_args = copy(sym_args)
            end
            for i in 1:rand(op[2]:op[3])
                choiche_idx = rand(1:length(tmp_args))
                choiche = tmp_args[choiche_idx]
                deleteat!(tmp_args, choiche_idx)
                push!(args, choiche)
            end
        else
            for i in 1:rand(op[2]:op[3])
                push!(args, build_r(rand(1:(depth - 1)), type, op))
            end
        end
        if type == 1
            return Expr(:call, op[1], args...)
        else
            return op[1](args...)
        end
    end

    rng = RandomDevice()
    for i in 1:n_to_check
        seed = rand(rng, 1:9999999999)
        Random.seed!(seed)
        tmp = build_r(depth_level, 1)
        Random.seed!(seed)
        smbe = build_r(depth_level, 2)
        println("Testing $tmp against $smbe")

        result = SymbolicIntegration.rule2(tmp => Expr(:string, "yes"), smbe)
        if SymbolicUtils.unwrap_const(result) != "yes"
            println("Failed testing this expression")
            return false
        end
    end
    return true

end

# this sometimes fails bc of ooom problem. usually when there are two parallele trees with the same variable, and a product/sum in at least one branch
# @testset "Random expressions and rules" begin
#     @test test_random_exprs(20,2)
# end

@testset "Neim Problem" begin
    @syms x y z
    r = :((~a)^2 / (~b)^~n) => :(~n) # normal rule, neim trick not applied
    r2 = :((~a)^2 * (~b)^~n) => :(~n) # prod of powers
    r3 = :((~c)^2 * (~a)^3 / (~b)^~n) => :(~n) # normal rule, neim trick not applied
    r4 = :((~c)^2 * (~a)^3 * (~b)^~n) => :(~n) # prod of 3 powers
    r5 = :((~c)^~m * (~a)^3 / (~b)) => :(~b)
    r6 = :((~d + ~x) * (~(!a) + ~(!b) * ~x)^~(!p)) => :(~p) # prod of not all powers
    r7 = :((~c) * (~a) * (~b)^~n) => :(~n) # prod of not all powers
    r8 = :((~c) * (~a)^~m * (~b)^~n::(x -> (x == -1))) => :(~n, ~m) # prod of not all powers
    # the predicate is needed bc otherwise both (n=-1,m=-3) and (n=-3,m=-1) would be valid
    @test eq(SymbolicIntegration.rule2(r, x^2 / y^3), 3)
    @test eq(SymbolicIntegration.rule2(r2, x^2 * y^3), 3)
    @test eq(SymbolicIntegration.rule2(r2, x^2 / y^3), -3)
    @test eq(SymbolicIntegration.rule2(r3, x^2 * y^3 / z^8), 8)
    @test eq(SymbolicIntegration.rule2(r4, x^2 * y^3 * z^8), 8)
    @test eq(SymbolicIntegration.rule2(r4, x^2 * y^3 / z^8), -8)
    # @test eq(SymbolicIntegration.rule2(r5, (y)^3/(x*z^2)), x) this still doesnt work
    @test eq(SymbolicIntegration.rule2(r6, (1 + x) / ((2 + 2x)^3)), -3) # numerator is not a product
    @test eq(SymbolicIntegration.rule2(r7, (x * y) / ((2 + 2x)^3)), -3) # numerator is a product
    @test eq(SymbolicIntegration.rule2(r8, (x) / (y * (2 + 2x)^3))[1], -1)
    @test eq(SymbolicIntegration.rule2(r8, (x) / (y * (2 + 2x)^3))[2], -3)
    # denominator is a product
end

const SingleBindingCounter = Ref(0)
function single_binding_rejected()
    SingleBindingCounter[] += 1
    return nothing
end

@testset "[RuleBased] Single-binding rejected rule evaluates RHS once" begin
    @syms x
    rule = :(sin(~a)) => :(Main.single_binding_rejected())
    SingleBindingCounter[] = 0
    @test SymbolicIntegration.rule3(rule, sin(x), x) === nothing
    @test SingleBindingCounter[] == 1
end

const RepeatedSlotCounter = Ref(0)
function repeated_slot_rejected()
    RepeatedSlotCounter[] += 1
    return nothing
end

@testset "[RuleBased] Repeated predicate slot requires equal bindings" begin
    @syms x
    # the lhs of rule 1_1_1_2_5, which uses ~m::P_igt_x_plus_half twice
    rule = :(
        ((~a) + (~!b) * (~x))^(~m::P_igt_x_plus_half) *
            ((~c) + (~!d) * (~x))^(~m::P_igt_x_plus_half)
    ) =>
        :(Main.repeated_slot_rejected())

    # equal exponents still match, so the RHS runs
    RepeatedSlotCounter[] = 0
    @test SymbolicIntegration.rule3(rule, (2 + 3x)^(3 // 2) * (4 - 6x)^(3 // 2), x) === nothing
    @test RepeatedSlotCounter[] > 0

    # unequal exponents fail the match instead of shadowing the first ~m
    # binding, so the rejected binding is not re-evaluated
    RepeatedSlotCounter[] = 0
    @test SymbolicIntegration.rule3(rule, (2 + 3x)^(3 // 2) * (4 - 6x)^(5 // 2), x) === nothing
    @test RepeatedSlotCounter[] == 0
end

@testset "Quadratic reciprocal antiderivative across real poles" begin
    @variables x
    @test isequal(
        Symbolics.expand_derivatives(Differential(x)(SymbolicIntegration.real_atanh(x))),
        1 / (1 - x^2)
    )
    methods = (nothing, SymbolicIntegration.RuleBasedMethod())
    antiderivative(g, method) = Symbolics.build_function(
        isnothing(method) ? SymbolicIntegration.integrate(g, x) :
            SymbolicIntegration.integrate(g, x, method),
        x; expression = Val(false)
    )
    integrand(t) = 1 / ((t + 1)^2 * (t - 1)^2)
    h = 1.0e-6
    for method in methods
        f = antiderivative(integrand(x), method)
        for t in (-1.3, 0.6, 1.25, 0.2 + 0.3im, 1.0im)
            @test isfinite(f(t))
            t isa Real && @test f(t) isa Real
            @test (f(t + h) - f(t - h)) / (2h) ≈ integrand(t) rtol = 1.0e-8
            t isa Complex &&
                @test (f(t + h * im) - f(t - h * im)) / (2h * im) ≈ integrand(t) rtol = 1.0e-8
        end

        g = antiderivative(1 / (1 - x^2), method)
        for t in (1.0f-6, 1.0f-8)
            @test g(t) - g(-t) ≈ 2t rtol = 4 * eps(Float32)
        end
    end
end

@testset "atanh rules apply to real_atanh" begin
    @variables x u1(x) u2(x) u3(x) u4(x)
    D = Differential(x)
    methods = (nothing, SymbolicIntegration.RuleBasedMethod())
    integral(f, method) = isnothing(method) ? SymbolicIntegration.integrate(f, x) :
        SymbolicIntegration.integrate(f, x, method)
    compiled(f) = Symbolics.build_function(f, x; expression = Val(false))
    chord(f, t, dt) = (f(t + dt) - f(t - dt)) / (2dt)
    keeps_branches(r) = !occursin(r"\batanh\(", string(r))

    quadratic = 1 / (1 - x^2)
    both_sides = (-1.7, -0.4, 0.3, 1.25)
    positive = (0.3, 0.6, 1.25, 1.7)
    complex_points = (0.2 + 0.25im, 1.5 + 0.75im)
    first_primitive(g, method) = integral(g, method)
    F(u) = SymbolicIntegration.real_atanh(u)

    # (first integrand, second integrand built from the first primitive, real points)
    elementary = [
        (quadratic, g -> g, both_sides),
        (1 / (x^2 - 1), g -> g, both_sides),
        (1 / (4 - 9x^2), g -> g, both_sides),
        (1 / (2 - 3x^2), g -> g, both_sides),
        (1 / ((x + 1)^2 * (x - 1)^2), g -> g, both_sides),
        (1 / (1 - x^2)^3, g -> g, both_sides),
        (quadratic, g -> x * g, both_sides),
        (1 / (4 - 9x^2), g -> x^2 * g, both_sides),
        (quadratic, g -> (1 + x) * g, both_sides),
        (quadratic, g -> (2 + 3x)^2 * g, both_sides),
        (quadratic, g -> g / x^2, both_sides),
        (quadratic, g -> g / x^3, both_sides),
        (quadratic, g -> sqrt(x) * g, positive),
        (quadratic, g -> g / sqrt(x), positive),
        (quadratic, g -> 1 + 2g, both_sides),
        (quadratic, _ -> F(-x / 2), (-2.5, -0.4, 0.3, 3.0)),
        (quadratic, _ -> F(x^2), both_sides),
        (quadratic, _ -> x^3 * F(x^2), both_sides),
        (quadratic, _ -> F(1 / x), both_sides),
        (quadratic, _ -> F(sqrt(x)), positive),
    ]
    @testset "second integral $i" for (i, (g, outer, points)) in enumerate(elementary)
        for method in methods
            integrand = outer(first_primitive(g, method))
            second = integral(integrand, method)
            @test keeps_branches(second)
            # A second primitive that would gain a plain logarithm from a
            # recursive integral stays held instead of losing part of the
            # real domain of its integrand.
            if isequal(second, SymbolicIntegration.∫(integrand, x))
                @test SymbolicIntegration.contains_int(second)
                continue
            end
            @test !SymbolicIntegration.contains_int(second)
            f = compiled(integrand)
            df = compiled(Symbolics.expand_derivatives(D(second)))
            for t in points
                @test df(t) ≈ f(t) rtol = 1.0e-8
            end
            P = compiled(second)
            for t in points
                @test isfinite(P(t))
                @test chord(P, t, 1.0e-6) ≈ f(t) rtol = 1.0e-7
            end
            for z in complex_points
                @test chord(P, z, 1.0e-6) ≈ f(z) rtol = 1.0e-7
                @test chord(P, z, 1.0e-6im) ≈ f(z) rtol = 1.0e-7
            end
        end
    end

    # polylogarithm results have no registered derivative or complex method
    polylog = [
        (g -> g / x, both_sides),
        (g -> g / (1 + x), (-0.4, 0.3, 1.25, 1.7)),
        (g -> g / (1 - x), (-1.7, -1.25, -0.4, 0.3)),
        (_ -> F(x^2) / x, both_sides),
    ]
    @testset "polylogarithm integral $i" for (i, (outer, points)) in enumerate(polylog)
        for method in methods
            integrand = outer(first_primitive(quadratic, method))
            second = integral(integrand, method)
            @test keeps_branches(second)
            if isequal(second, SymbolicIntegration.∫(integrand, x))
                @test SymbolicIntegration.contains_int(second)
                continue
            end
            @test !SymbolicIntegration.contains_int(second)
            f, P = compiled(integrand), compiled(second)
            for t in points
                @test isfinite(P(t))
                @test chord(P, t, 1.0e-6) ≈ f(t) rtol = 1.0e-7
            end
        end
    end

    # integration by parts of these powers leaves an integral for the caller
    function derivative_through_integrals(r)
        found = []
        collect_integrals(e) = iscall(e) && (
            operation(e) === SymbolicIntegration.∫ ? push!(found, e) :
                foreach(collect_integrals, arguments(e))
        )
        collect_integrals(Symbolics.unwrap(r))
        @test 0 < length(found) <= 4
        names = [u1, u2, u3, u4][eachindex(found)]
        d = Symbolics.expand_derivatives(
            D(Symbolics.substitute(r, Dict(Num.(found) .=> names)))
        )
        return Symbolics.substitute(
            d, Dict(D.(names) .=> [Num(arguments(e)[1]) for e in found])
        )
    end
    powers = [
        (g -> g^2, both_sides),
        (g -> x * g^2, both_sides),
        (g -> g^2 / x^2, both_sides),
        (g -> g^3 / x^2, both_sides),
        (g -> g^2 / (1 + x)^2, both_sides),
        (g -> g^2 / (1 + x), (-0.4, 0.3, 1.25)),
    ]
    @testset "power $i" for (i, (outer, points)) in enumerate(powers)
        method = SymbolicIntegration.RuleBasedMethod()
        integrand = outer(first_primitive(quadratic, method))
        partial = integral(integrand, method)
        @test keeps_branches(partial)
        @test !occursin("acoth", string(partial))
        if isequal(partial, SymbolicIntegration.∫(integrand, x))
            @test SymbolicIntegration.contains_int(partial)
            continue
        end
        f = compiled(integrand)
        df = compiled(derivative_through_integrals(partial))
        for t in (points..., complex_points...)
            @test df(t) ≈ f(t) rtol = 1.0e-8
        end
    end
end

@testset "Second primitive of a quadratic reciprocal on the real line" begin
    @variables x u1(x) u2(x) u3(x) u4(x)
    D = Differential(x)
    @test isequal(
        Symbolics.expand_derivatives(D(SymbolicIntegration.branch_log(x))),
        1 / x
    )
    methods = (nothing, SymbolicIntegration.RuleBasedMethod())
    integral(f, method) = isnothing(method) ? SymbolicIntegration.integrate(f, x) :
        SymbolicIntegration.integrate(f, x, method)
    compiled(f) = Symbolics.build_function(f, x; expression = Val(false))
    chord(f, t) = (f(t + 1.0e-6) - f(t - 1.0e-6)) / 2.0e-6
    for method in methods, g in (1 / (1 - x^2), 1 / (4 - 9x^2))
        first = integral(g, method)
        second = integral(first, method)
        @test !SymbolicIntegration.contains_int(second)
        F, P = compiled(first), compiled(second)
        for t in (-1.7, -0.4, 0.3, 0.5, 1.25)
            @test isfinite(P(t)) && P(t) isa Real
            @test chord(P, t) ≈ F(t) rtol = 1.0e-7
        end
    end
    for method in methods
        first = SymbolicIntegration.real_atanh(1 / x)
        second = integral(first, method)
        @test !SymbolicIntegration.contains_int(second)
        F, P = compiled(first), compiled(second)
        for t in (-1.7, -0.4, 0.3, 1.25)
            @test isfinite(P(t)) && P(t) isa Real
            @test chord(P, t) ≈ F(t) rtol = 1.0e-7
        end
    end

    function derivative_through_integrals(r)
        found = []
        collect_integrals(e) = iscall(e) && (
            operation(e) === SymbolicIntegration.∫ ? push!(found, e) :
                foreach(collect_integrals, arguments(e))
        )
        collect_integrals(Symbolics.unwrap(r))
        names = [u1, u2, u3, u4][eachindex(found)]
        d = Symbolics.expand_derivatives(
            D(Symbolics.substitute(r, Dict(Num.(found) .=> names)))
        )
        return Symbolics.substitute(
            d, Dict(D.(names) .=> [Num(arguments(e)[1]) for e in found])
        )
    end
    method = SymbolicIntegration.RuleBasedMethod()
    for (integrand, t) in [
            (SymbolicIntegration.real_atanh(1 / x)^2, 0.5),
            (SymbolicIntegration.real_atanh(x^2)^2, 1.5),
        ]
        result = SymbolicIntegration.integrate(integrand, x, method)
        @test !occursin("acoth", string(result))
        if isequal(result, SymbolicIntegration.∫(integrand, x))
            @test SymbolicIntegration.contains_int(result)
        else
            f = compiled(integrand)
            df = compiled(derivative_through_integrals(result))
            @test isfinite(df(t))
            @test df(t) ≈ f(t) rtol = 1.0e-8
        end
    end
end

@testset "Real-branch primitives with recursive logarithms stay held" begin
    @variables x
    methods = (nothing, SymbolicIntegration.RuleBasedMethod())
    integral(f, method) = isnothing(method) ? SymbolicIntegration.integrate(f, x) :
        SymbolicIntegration.integrate(f, x, method)
    compiled(f) = Symbolics.build_function(f, x; expression = Val(false))
    chord(f, t) = (f(t + 1.0e-6) - f(t - 1.0e-6)) / 2.0e-6
    for method in methods
        cubic_first = integral(3x^2 / (1 - x^6), method)
        @test !SymbolicIntegration.contains_int(cubic_first)
        for (integrand, t) in [
                (cubic_first, 1.25),
                (integral(1 / (1 - x^2), method) / (1 + x), -1.25),
            ]
            result = integral(integrand, method)
            if isequal(result, SymbolicIntegration.∫(integrand, x))
                @test SymbolicIntegration.contains_int(result)
            else
                f, P = compiled(integrand), compiled(result)
                @test isfinite(P(t))
                @test chord(P, t) ≈ f(t) rtol = 1.0e-7
            end
        end
    end
end

@testset "C code for the quadratic primitive compiles" begin
    @variables x
    method = SymbolicIntegration.RuleBasedMethod()
    first = SymbolicIntegration.integrate(1 / (1 - x^2), x, method)
    second = SymbolicIntegration.integrate(first, x, method)
    if isdefined(Symbolics, :c_safe_function_renames)
        renames = getglobal(Symbolics, :c_safe_function_renames)
        @test !haskey(renames, :real_atanh)
        @test !haskey(renames, :branch_log)
    end
    function compile_and_call(csrc, points; nout = 1, fname = :diffeqf, callback_source = "")
        cc = Sys.which("gcc")
        (Sys.islinux() && cc !== nothing) || return nothing
        values = Float64[]
        mktempdir() do dir
            cfile = joinpath(dir, "generated.c")
            callback_file = joinpath(dir, "callback.c")
            lib = joinpath(dir, "generated.so")
            write(cfile, csrc)
            write(callback_file, callback_source)
            cmd = `$cc -shared -fPIC -Werror=implicit-function-declaration -Wl,--no-undefined $cfile $callback_file -lm -o $lib`
            @test success(cmd)
            isfile(lib) || return
            handle = Libdl.dlopen(lib)
            for t in points
                du, rhs = zeros(nout), [t]
                ccall(
                    Libdl.dlsym(handle, fname), Cvoid,
                    (Ptr{Cdouble}, Ptr{Cdouble}), du, rhs
                )
                append!(values, du)
            end
            Libdl.dlclose(handle)
        end
        return values
    end
    points = (-1.25, 0.5, 1.25)
    for expr in (first, second)
        csrc = Symbolics.build_function(
            [expr], [x]; target = Symbolics.CTarget(), expression = Val{true}
        )
        @test !occursin(" real_atanh(", csrc)
        @test !occursin(" branch_log(", csrc)
        @test occursin("symbolicintegration_c_real_atanh(double z)", csrc)
        if expr === first
            @test !occursin("symbolicintegration_c_branch_log(", csrc)
        else
            @test occursin("symbolicintegration_c_branch_log(double z)", csrc)
        end
        values = compile_and_call(csrc, points)
        if values !== nothing
            expected = [
                expr === first ? SymbolicIntegration.real_atanh(t) :
                    t * SymbolicIntegration.real_atanh(t) + log(abs(1 - t^2)) / 2
                    for t in points
            ]
            @test values ≈ expected rtol = 1.0e-12
        end
    end

    # An unrelated operation named `branch_log` keeps its own identity in C.
    custom = CustomBranchLogOps.branch_log(x)
    csrc = Symbolics.build_function(
        [custom], [x]; target = Symbolics.CTarget(), expression = Val{true}
    )
    @test occursin("branch_log(RHS1[0])", csrc)
    @test !occursin("= log(", csrc)
    with_helper = replace(
        csrc, "#include <math.h>" =>
            "#include <math.h>\nstatic double branch_log(double v) { return v + 7; }"
    )
    values = compile_and_call(with_helper, (0.5,))
    values === nothing || @test values ≈ [7.5] rtol = 1.0e-12

    @testset "Helper names are scoped to the translation unit" begin
        callback = BranchTestOps.symbolicintegration_c_real_atanh(x)
        csrc = Symbolics.build_function([first, callback], [x]; target = Symbolics.CTarget())
        linked = replace(
            csrc, "void diffeqf(" =>
                "extern double symbolicintegration_c_real_atanh(double);\nvoid diffeqf("
        )
        values = compile_and_call(
            linked, (0.5,); nout = 2,
            callback_source = "double symbolicintegration_c_real_atanh(double z) { return z + 7; }"
        )
        values === nothing || @test values ≈ [atanh(0.5), 7.5]

        name = :symbolicintegration_c_real_atanh
        csrc = Symbolics.build_function([first], [x]; target = Symbolics.CTarget(), fname = name)
        values = compile_and_call(csrc, (0.5,); fname = name)
        values === nothing || @test values ≈ [atanh(0.5)]

        csrc = Symbolics.build_function([first], [x]; target = Symbolics.CTarget(), rhsnames = [name])
        values = compile_and_call(csrc, (0.5,))
        values === nothing || @test values ≈ [atanh(0.5)]
    end

    # The C argument to `real_atanh` is evaluated exactly once.
    counted_expr = SymbolicIntegration.real_atanh(CountedOps.counted(x))
    csrc = Symbolics.build_function(
        [counted_expr], [x]; target = Symbolics.CTarget(), expression = Val{true}
    )
    counted_src = replace(
        csrc, "#include <math.h>" =>
            "#include <math.h>\nint n_calls = 0;\nstatic double counted(double v) { n_calls++; return v; }"
    )
    cc = Sys.which("gcc")
    if Sys.islinux() && cc !== nothing
        mktempdir() do dir
            cfile = joinpath(dir, "counted.c")
            lib = joinpath(dir, "counted.so")
            write(cfile, counted_src)
            cmd = `$cc -shared -fPIC -Werror=implicit-function-declaration -Wl,--no-undefined $cfile -lm -o $lib`
            @test success(cmd)
            if isfile(lib)
                handle = Libdl.dlopen(lib)
                du, rhs = zeros(1), [0.5]
                ccall(
                    Libdl.dlsym(handle, :diffeqf), Cvoid,
                    (Ptr{Cdouble}, Ptr{Cdouble}), du, rhs
                )
                @test du[1] ≈ atanh(0.5) rtol = 1.0e-12
                @test unsafe_load(Ptr{Cint}(Libdl.dlsym(handle, :n_calls))) == 1
                Libdl.dlclose(handle)
            end
        end
    end

    # Nested calls grow linearly: one short call per level.
    nested8 = foldl((a, _) -> SymbolicIntegration.real_atanh(a), 1:8, init = x)
    len1 = length(
        Symbolics.build_function(
            [SymbolicIntegration.real_atanh(x)], [x];
            target = Symbolics.CTarget(), expression = Val{true}
        )
    )
    len8 = length(
        Symbolics.build_function(
            [nested8], [x]; target = Symbolics.CTarget(), expression = Val{true}
        )
    )
    @test len8 < len1 + 8 * 60

    # Mixed and unwrapped arrays lower through the same helpers.
    for (arr, expected) in (
            (Any[first, 1], [atanh(0.5), 1.0, SymbolicIntegration.real_atanh(1.25), 1.0]),
            ([first, Num(1)], [atanh(0.5), 1.0, SymbolicIntegration.real_atanh(1.25), 1.0]),
            (Symbolics.value.([first]), [atanh(0.5), SymbolicIntegration.real_atanh(1.25)]),
            (Real[first, 1], [atanh(0.5), 1.0, atanh(0.8), 1.0]),
            (Union{Num, Int}[first, 1], [atanh(0.5), 1.0, atanh(0.8), 1.0]),
            (Union{SymbolicUtils.BasicSymbolic, Int}[Symbolics.value(first), 1], [atanh(0.5), 1.0, atanh(0.8), 1.0]),
            ([x ~ first], [atanh(0.5), atanh(0.8)]),
        )
        csrc = Symbolics.build_function(
            arr, [x]; target = Symbolics.CTarget(), expression = Val{true}
        )
        @test !occursin(" real_atanh(", csrc)
        @test occursin("symbolicintegration_c_real_atanh(double z)", csrc)
        values = compile_and_call(csrc, (0.5, 1.25); nout = length(expected) ÷ 2)
        if values !== nothing
            @test values ≈ expected rtol = 1.0e-12
        end
    end
    outputs = Union{Num, Int}[first 2; 1 3]
    for (columnmajor, expected) in (
            (true, [atanh(0.5), 1.0, 2.0, 3.0]),
            (false, [atanh(0.5), 2.0, 1.0, 3.0]),
        )
        csrc = Symbolics.build_function(outputs, [x]; target = Symbolics.CTarget(), columnmajor)
        values = compile_and_call(csrc, (0.5,); nout = 4)
        values === nothing || @test values ≈ expected
    end

    # The callable `expression = Val(false)` form compiles through the helpers.
    if Sys.islinux() && Sys.which("gcc") !== nothing
        f = Symbolics.build_function(
            [first], [x]; target = Symbolics.CTarget(), expression = Val(false)
        )
        du = zeros(1)
        f(du, [0.5])
        @test du[1] ≈ atanh(0.5) rtol = 1.0e-12
        f(du, [1.25])
        @test du[1] ≈ SymbolicIntegration.real_atanh(1.25) rtol = 1.0e-12
    end
end

@testset "Number-typed variable in quadratic reciprocals" begin
    rawn = Symbolics.variable(:rawn_number; T = Number)
    xn = Num(rawn)
    for expr in (1 / (xn + xn^2), 1 / (1 - xn^2))
        g = Symbolics.build_function(expr, xn; expression = Val(false))
        h = 1.0e-6
        for F in (
                integrate(expr, xn),
                integrate(expr, xn, SymbolicIntegration.RuleBasedMethod()),
            )
            @test !SymbolicIntegration.contains_int(F)
            f = Symbolics.build_function(F, xn; expression = Val(false))
            @test (f(0.5 + h) - f(0.5 - h)) / (2h) ≈ g(0.5) rtol = 1.0e-6
            z = 0.5im
            @test (f(z + h) - f(z - h)) / (2h) ≈ g(z) rtol = 1.0e-6
        end
    end
end

@testset "Real quadratic primitives compose with real operations" begin
    @variables x
    for (g, expected) in ((1 / (1 - x^2), atanh(0.5)), (1 / (x + x^2), log(3.0)))
        for F in (integrate(g, x), integrate(g, x, SymbolicIntegration.RuleBasedMethod()))
            @test SymbolicUtils.symtype(Symbolics.value(F)) <: Real
            piecewise = ifelse(F < 0, -F, F)
            @test Symbolics.build_function(piecewise, x; expression = Val(false))(0.5) ≈ expected
            consumed = BranchTestOps.real_only(Symbolics.value(F))
            @test Symbolics.build_function(Num(consumed), x; expression = Val(false))(0.5) ≈
                Symbolics.build_function(F, x; expression = Val(false))(0.5)
            @test ismissing(Symbolics.build_function(F, x; expression = Val(false))(missing))
        end
    end
end

@testset "Real branch guard on shared expressions" begin
    @syms x y
    guard = SymbolicIntegration._real_branch_pair_unsafe
    product = foldl(1:24; init = x) do expr, _
        SymbolicUtils.term(*, expr, expr)
    end
    dag = SymbolicIntegration.real_atanh(x) + log(product)
    @test !guard(dag)
    bytes = @allocated guard(dag)
    @test bytes < 1_000_000
    @test !guard(SymbolicIntegration.real_atanh(x) + log(2x^2))
    @test guard(SymbolicIntegration.real_atanh(x) + log(1 + x))
    @test !guard(SymbolicIntegration.real_atanh(y) + log(1 + product))
end

@testset "real_atanh primitive with independent summands" begin
    @variables x y
    @variables a[1:2]
    route(g, method) = isnothing(method) ? SymbolicIntegration.integrate(g, x) :
        SymbolicIntegration.integrate(g, x, method)
    for method in (nothing, SymbolicIntegration.RuleBasedMethod())
        F = route(1 / (1 - x^2), method)
        G = route(F + 2 / x, method)
        @test !SymbolicIntegration.contains_int(G)
        gfun = Symbolics.build_function(G, x; expression = Val(false))
        h = 1.0e-6
        @test (gfun(0.5 + h) - gfun(0.5 - h)) / (2h) ≈ atanh(0.5) + 4 rtol = 1.0e-6
        Fy = Symbolics.substitute(F, x => y)
        H = route(2 * Fy / x, method)
        @test !SymbolicIntegration.contains_int(H)
        hfun = Symbolics.build_function(H, x, y; expression = Val(false))
        @test (hfun(0.5 + h, 0.3) - hfun(0.5 - h, 0.3)) / (2h) ≈
            2 * SymbolicIntegration.real_atanh(0.3) / 0.5 rtol = 1.0e-6
        for summand in (2 / (1 + x), 2x / (1 + x^2), x / (1 - x^2))
            mixed = route(F + summand, method)
            @test !SymbolicIntegration.contains_int(mixed)
            f = Symbolics.build_function(mixed, x; expression = Val(false))
            summand_at = Symbolics.build_function(summand, x; expression = Val(false))
            for (t, atanh_arg) in ((0.5, 0.5), (1.25, 0.8))
                @test isfinite(f(t))
                @test (f(t + h) - f(t - h)) / (2h) ≈ atanh(atanh_arg) + summand_at(t) rtol = 1.0e-6
            end
        end
        indexed = Symbolics.substitute(F, x => a[2]) / (1 + a[1])
        primitive = isnothing(method) ? integrate(indexed, a[1]) : integrate(indexed, a[1], method)
        @test !SymbolicIntegration.contains_int(primitive)
        f = Symbolics.build_function(primitive, a; expression = Val(false))
        @test (f([0.5 + h, 0.3]) - f([0.5 - h, 0.3])) / (2h) ≈ atanh(0.3) / 1.5 rtol = 1.0e-6
    end
end

@testset "Quadratic reciprocals across discriminant cases" begin
    @variables x
    cases = (
        ((1, 0, -1), (-2.0, -0.5, 0.5, 2.0)),
        ((1, 0, 1), (-2.0, -0.5, 0.5, 2.0)),
        ((0, 0, 1), (-2.0, -0.5, 0.5, 2.0)),
        ((-3, 2, 1), (-4.0, -1.0, 0.0, 2.0)),
        ((2, 2, 1), (-3.0, -1.0, 0.0, 2.0)),
        ((1, 2, 1), (-3.0, -1.5, -0.5, 2.0)),
        ((0, 1, 1), (-2.0, -0.5, 0.5, 2.0)),
    )
    for ((a, b, c), points) in cases, method in (nothing, SymbolicIntegration.RuleBasedMethod())
        g(t) = 1 / (a + b * t + c * t^2)
        integral = isnothing(method) ? integrate(g(x), x) : integrate(g(x), x, method)
        f = Symbolics.build_function(integral, x; expression = Val(false))
        h = 1.0e-6
        for t in points
            @test isfinite(f(t))
            @test (f(t + h) - f(t - h)) / (2h) ≈ g(t) rtol = 1.0e-7 atol = 1.0e-9
        end
        z = 0.2 + 0.3im
        for direction in (1, im)
            @test (f(z + h * direction) - f(z - h * direction)) / (2h * direction) ≈
                g(z) rtol = 1.0e-7 atol = 1.0e-9
        end
    end
end

@testset "[RuleBased] Quotient as product with coefficient slot" begin
    @syms x a b k
    @test eq(SymbolicIntegration.rule3(:((~!b) * (~F)^((~!k) * (~x))) => :(~b), (b * exp(k * x)) / a, x), b / a)
    @test eq(SymbolicIntegration.rule3(:((~!e) * (~x)^(~!n)) => :(~e), (b * x) / a, x), b / a)

    rational_coeff = SymbolicIntegration.rule3(:((~!e) * (~x)^(~!n)) => :(SymbolicUtils.Const{SymbolicUtils.SymReal}(~e)), (2 * x^2) / 3, x)
    @test eq(rational_coeff, 2 // 3)
    @test SymbolicIntegration.unwrap_const(rational_coeff) isa Rational

    @test eq(SymbolicIntegration.rule3(:((~!b) * (~x)^(~!n)) => :(~b), b / (a * x^2), x), b / a)
    @test eq(SymbolicIntegration.rule3(:((~!b) * (~x)^(~!n)) => :(SymbolicUtils.Const{SymbolicUtils.SymReal}(~n)), b / (a * x^2), x), -2)
    @test SymbolicIntegration.rule3(:((~u) * ((~a) + (~!b) * (~x)^(~!n))^(~p)) => :(~u), (atan(x) * x^2) / (1 + x^2), x) === nothing

    @variables vx_n vb_n vk_n
    @variables nvar::Number
    num_rem_expr = Symbolics.unwrap((vb_n * exp(vk_n * vx_n)) / Symbolics.Num(nvar))
    @test SymbolicIntegration.rule3(:((~!b) * (~F)^((~!k) * (~x))) => :(~b), num_rem_expr, Symbolics.unwrap(vx_n)) === nothing
    num_den_expr = Symbolics.unwrap(vb_n / (Symbolics.Num(nvar) * vx_n^2))
    @test SymbolicIntegration.rule3(:((~!b) * (~x)^(~!n)) => :(~b), num_den_expr, Symbolics.unwrap(vx_n)) === nothing

    @variables sx sa sb sk
    h = 1.0e-6
    cases = (
        ("log(1 + b*exp(k*x)/a)", log(1 + (sb * exp(sk * sx)) / sa), (sx, sa, sb, sk), (0.8, 3, -2, 2), log(abs(1 + (-2 * exp(2 * 0.8)) / 3))),
        ("log(1 + b*x/a) / x", log(1 + (sb * sx) / sa) / sx, (sx, sa, sb), (0.8, 3, 2), log(1 + (2 * 0.8) / 3) / 0.8),
        ("log(x) / (a + b*x)", log(sx) / (sa + sb * sx), (sx, sa, sb), (0.8, 3, 2), log(0.8) / (3 + 2 * 0.8)),
    )
    for (name, integrand, vars, vals, expected) in cases
        @testset "$name" begin
            F = SymbolicIntegration.integrate(integrand, sx, SymbolicIntegration.RuleBasedMethod())
            @test !SymbolicIntegration.contains_int(F)
            f = Symbolics.build_function(F, vars...; expression = Val(false))
            @test isfinite(f(vals...))
            derivative = (f(vals[1] + h, vals[2:end]...) - f(vals[1] - h, vals[2:end]...)) / (2h)
            @test derivative ≈ expected atol = 1.0e-8
        end
    end
end
