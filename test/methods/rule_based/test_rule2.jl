using Test
import SymbolicIntegration
using SpecialFunctions
using Symbolics
using SymbolicIntegration: eq


@testset "General" begin
    @syms a

    r1 = :(sin(2 * ~x)) => :(2sin(~x) * cos(~x))

    @test SymbolicIntegration.rule2(r1, sin(2a)) !== nothing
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

@testset "Quadratic reciprocal reintegration across real poles" begin
    @variables x
    h = 1.0e-6
    for args in ((), (SymbolicIntegration.RuleBasedMethod(),))
        first = SymbolicIntegration.integrate(1 / (1 - x^2), x, args...)
        second = SymbolicIntegration.integrate(first, x, args...)
        resolved = !SymbolicIntegration.contains_int(second)
        @test resolved
        if resolved
            f = Symbolics.build_function(second, x; expression = Val(false))
            for (point, expected) in ((0.5, atanh(0.5)), (1.25, atanh(inv(1.25))), (1.25 + 0.2im, atanh(1.25 + 0.2im)))
                @test (f(point + h) - f(point - h)) / (2h) ≈ expected rtol = 1.0e-8
            end
        end
    end
end
