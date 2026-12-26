using Test
using Symbolics
using SymbolicUtils: Rewriters, arguments, iscall, operation, unwrap_const
import Nemo
using SymbolicIntegration

function rule_slots!(slots, expr; pattern = false)
    expr isa Expr || return slots
    if Meta.isexpr(expr, :call, 2) && expr.args[1] === :~
        slot = expr.args[2]
        if pattern
            if Meta.isexpr(slot, :call, 2) && slot.args[1] in (:!, :~)
                slot = slot.args[2]
            end
            if Meta.isexpr(slot, :(::), 2)
                slot = slot.args[1]
            end
        end
        push!(slots, slot)
    else
        for arg in expr.args
            rule_slots!(slots, arg; pattern)
        end
    end
    return slots
end

@testset "[RuleBased] Rule slot bindings" begin
    rules_dir = pkgdir(SymbolicIntegration, "src", "methods", "rule_based", "rules2")
    unbound = Dict{String, Set{Symbol}}()
    for (dir, _, files) in walkdir(rules_dir), file in files
        endswith(file, ".jl") || continue
        syntax = Meta.parseall(read(joinpath(dir, file), String))
        definition = only(
            filter(syntax.args) do expr
                Meta.isexpr(expr, :(=), 2) && expr.args[1] === :file_rules
            end
        )
        for entry in definition.args[2].args
            id, rule = entry.args
            _, pattern, result = rule.args
            bound = rule_slots!(Set([:x]), only(pattern.args); pattern = true)
            missing = setdiff(rule_slots!(Set{Symbol}(), only(result.args)), bound)
            isempty(missing) || (unbound[id] = missing)
        end
    end
    @test isempty(unbound)
end

@testset "[RuleBased] Rules whose Rubi forms are unavailable decline" begin
    @variables x
    ∫ = SymbolicIntegration.∫

    # d/dx ∫(g, x) = g, so a partial result can be checked like a closed form.
    integrate_derivatives = Rewriters.Postwalk() do expr
        iscall(expr) && operation(expr) isa Differential || return nothing
        integral = only(arguments(expr))
        iscall(integral) && isequal(operation(integral), ∫) ? first(arguments(integral)) : nothing
    end

    numeric_roots(T) = Rewriters.Postwalk() do expr
        iscall(expr) && isequal(operation(expr), SymbolicIntegration.Root) || return nothing
        root = unwrap_const(only(arguments(expr))).value
        return T === Float64 ? Float64(root) : BigFloat(Nemo.ArbField(precision(BigFloat))(root))
    end

    evaluate(expr, point) = Symbolics.value(substitute(Symbolics.wrap(expr), Dict(x => point); fold = Val(true)))

    function check(f, result, expected, points; types = (Float64, BigFloat))
        if expected === :unevaluated
            # An unmatched integral is returned as given or in its expanded form.
            @test any(g -> isequal(result, ∫(g, x)), (f, simplify(f; expand = true)))
            return
        end
        @test SymbolicIntegration.contains_int(result) == (expected === :partial)
        derivative = integrate_derivatives(Symbolics.value(Symbolics.derivative(Symbolics.wrap(result), x)))
        for T in types, point in points
            @test evaluate(numeric_roots(T)(derivative), T(point)) ≈ evaluate(f, big(point)) rtol = 1.0e-12
        end
    end

    function apply_by_id(id, f)
        index = findfirst(==(id), SymbolicIntegration.IDENTIFIERS)
        return SymbolicIntegration.rule3(SymbolicIntegration.RULES[index], Symbolics.value(f), Symbolics.value(x))
    end

    @testset "$id on $f" for (id, f) in (
            ("1_2_2_1_7", 1 / (1 + x^2 + x^4)),
            ("1_2_2_1_7", 1 / (17.0 + 8.0x^2 + x^4)),
            ("1_2_2_2_22", x^(7 // 2) / (1 + x^2 + x^4)),
            ("1_2_2_2_23", x^1.5 / (1 + x^2 + x^4)),
            ("1_2_2_3_27", (2 + 3x^2) / (1 + x^2 + x^4)),
            ("3_1_3_18", log(x) / (1 + x^4)),
            ("4_7_7_12", 2^(1 + 2x) * cot(1 + 3x)^2),
        )
        @test apply_by_id(id, f) === SymbolicIntegration.DECLINED
    end

    # The matcher may bind either trinomial term to `b sin^n`, so these cover both orders.
    @testset "$id on $f" for (id, trig) in (("4_1_9_3", sin), ("4_1_9_4", cos)), (f, expected) in (
                ((1 + 2trig(x)^2 + trig(x)^4)^(1 // 3), SymbolicIntegration.DECLINED),
                ((1 + 2trig(1 + 2x)^2 + trig(1 + 2x)^4)^(1 // 3), SymbolicIntegration.DECLINED),
                ((4 + 4trig(x)^2 + trig(x)^4)^(1 // 3), SymbolicIntegration.DECLINED),
                ((1 + 4trig(x)^2 + 4trig(x)^4)^(1 // 3), SymbolicIntegration.DECLINED),
                ((1.0 + 2.0trig(3x)^2 + trig(3x)^4)^(1 // 3), SymbolicIntegration.DECLINED),
                ((1 + 3trig(x)^2 + trig(x)^4)^(1 // 3), nothing),
                ((1 + trig(x)^2 + 3trig(x)^4)^(1 // 3), nothing),
            )
        @test apply_by_id(id, f) === expected
    end

    @testset "3_1_3_18 with a resolved inner integral" begin
        f = (2 + 3x)^2 * (2 + log(x))
        rewritten = apply_by_id("3_1_3_18", f)
        @test rewritten !== nothing && rewritten !== SymbolicIntegration.DECLINED
        check(f, SymbolicIntegration.repeated_prewalk(rewritten), :closed, (0.1, 0.5, 3.0, 10.0))
        check(f, Symbolics.value(integrate(f, x)), :closed, (0.1, 0.5, 3.0, 10.0))
    end

    # The `Root` closed form of this quartic is exact but ill-conditioned in Float64.
    @testset "Near-square quartic with b/c > 0" begin
        f = 1 / (3 + 2sqrt(3) * x^2 + x^4)
        points = (0.5, 1.0, sqrt(sqrt(3.0)), 2.0)
        check(f, Symbolics.value(integrate(f, x)), :closed, points; types = (BigFloat,))
    end

    quartic_points = (-3.0, -0.25, 0.25, 0.7, 3.0)
    log_points = (0.1, 0.5, 3.0, 10.0)
    trig_points = (0.1, 0.5, 1.6)
    # The partial rule-based form holds a deferred substitution, which has no numeric derivative.
    @testset "Radical over a quartic" begin
        f = x^(7 // 2) / (1 + x^2 + x^4)
        check(f, Symbolics.value(integrate(f, x)), :closed, log_points)
        check(f, Symbolics.value(integrate(f, x, RuleBasedMethod())), :partial, ())
    end
    @testset "$f" for (f, points, default, rule_based) in (
            (log(x^4 + 1 / x^4), (-3.0, -0.25, 0.25, 3.0), :closed, :partial),
            (1 / (1 + x^2 + x^4), quartic_points, :closed, :unevaluated),
            (1 / (2 - x^2 + x^4), quartic_points, :closed, :unevaluated),
            ((2 + 3x^2) / (1 + x^2 + x^4), quartic_points, :closed, :unevaluated),
            (1 / (17.0 + 8.0x^2 + x^4), quartic_points, :closed, :unevaluated),
            (1 / (3 - 2sqrt(3) * x^2 + x^4), (0.5, 1.0, sqrt(sqrt(3.0)), 2.0), :closed, :unevaluated),
            (1 / (1 // 10^12 + x^2 / 10^6 + x^4), (-2.0e-3, -1.0e-4, 1.0e-4, 5.0e-4, 1.0e-3, 2.0e-3), :closed, :unevaluated),
            (x^1.5 / (1 + x^2 + x^4), log_points, :unevaluated, :unevaluated),
            (x^2 / (1 + x^2 + x^4), quartic_points, :closed, :closed),
            (x^3 / (1 + x^2 + x^4), quartic_points, :closed, :closed),
            (log(x) / (1 + x^4), log_points, :unevaluated, :unevaluated),
            (log(x) / (1.0 + x^4), log_points, :unevaluated, :unevaluated),
            (sqrt(1 + x) * log(x), log_points, :closed, :closed),
            ((1 + 2sin(x)^2 + sin(x)^4)^(1 // 3), trig_points, :unevaluated, :unevaluated),
            ((1.0 + 2.0sin(x)^2 + sin(x)^4)^(1 // 3), trig_points, :unevaluated, :unevaluated),
            ((1 + 2cos(x)^2 + cos(x)^4)^(1 // 3), trig_points, :unevaluated, :unevaluated),
            (2^(1 + 2x) * cot(1 + 3x)^2, trig_points, :unevaluated, :unevaluated),
            (exp(0.5x) * cot(x)^2, trig_points, :unevaluated, :unevaluated),
        )
        check(f, Symbolics.value(integrate(f, x)), default, points)
        check(f, Symbolics.value(integrate(f, x, RuleBasedMethod())), rule_based, points)
    end
end
