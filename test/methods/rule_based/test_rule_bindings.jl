using Test
using Symbolics
using SymbolicUtils: Rewriters, arguments, iscall, operation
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

@testset "[RuleBased] Rules with local values" begin
    @variables x
    xv = Symbolics.value(x)

    evaluate(expr, point) = Symbolics.value(substitute(Symbolics.wrap(expr), Dict(x => point); fold = Val(true)))

    function check_derivative(f, antiderivative, points)
        @test !SymbolicIntegration.contains_int(antiderivative)
        derivative = Symbolics.derivative(Symbolics.wrap(antiderivative), x)
        for point in points
            @test evaluate(derivative, point) ≈ evaluate(f, point) atol = 1.0e-12 rtol = 1.0e-12
        end
    end

    function check_default(f, points)
        result = integrate(f, x)
        if SymbolicIntegration.contains_int(result)
            @test isequal(result, SymbolicIntegration.∫(f, x))
        else
            check_derivative(f, result, points)
        end
    end

    function apply_by_id(id, f)
        index = findfirst(==(id), SymbolicIntegration.IDENTIFIERS)
        return SymbolicIntegration.rule3(SymbolicIntegration.RULES[index], Symbolics.value(f), xv)
    end

    replace_integrals = Rewriters.Postwalk() do expr
        iscall(expr) && operation(expr) === SymbolicIntegration.∫ ? first(arguments(expr)) : nothing
    end

    @testset "Logarithm of reciprocal quartic sum" begin
        check_default(log(x^4 + 1 / x^4), (-3.0, -1.0, -0.25, 0.25, 1.0, 3.0))
    end

    denominator = 1 + x^2 + x^4
    @testset "$id" for (id, f, points) in (
            ("1_2_2_1_7", 1 / denominator, (-3.0, -0.25, 0.25, 3.0)),
            ("1_2_2_2_22", x^3 / denominator, (-3.0, -0.25, 0.25, 3.0)),
            ("1_2_2_2_23", x^2 / denominator, (-3.0, -0.25, 0.25, 3.0)),
            ("1_2_2_3_27", (2 + 3x^2) / denominator, (-3.0, -0.25, 0.25, 3.0)),
            ("3_1_3_18", (2 + 3x)^2 * (2 + log(x)), (0.1, 0.5, 3.0, 10.0)),
        )
        rewritten = apply_by_id(id, f)
        @test rewritten !== nothing
        check_derivative(f, SymbolicIntegration.repeated_prewalk(rewritten), points)
        check_default(f, points)
    end

    # The split of a + b x^2 + c x^4 applies to numeric coefficients only when
    # (4ac - b^2) / (4ac) >= 1/10; otherwise the integral stays unevaluated.
    @testset "Quartic split of $((a, b, c))" for (a, b, c, accepted) in (
            (2, -1, 1, true),
            (1, 1, 1, true),
            (1 // 2, -1 // 3, 2, true),
            (1 // 2, 1 // 3, 2, true),
            (2.0, -1.0, 3.0, true),
            (2.0, 1.0, 3.0, true),
            (2.0e6, -1.0e6, 3.0e6, true),
            (1.6e-5, 4.0e-6, 1.0e-6, true),
            (10, -6, 1, true),
            (10, 6, 1, true),
            (1.0, -2sqrt(0.89), 1.0, true),
            (1.0, 2sqrt(0.89), 1.0, true),
            (17, -8, 1, false),
            (17, 8, 1, false),
            (1, -19 // 10, 1, false),
            (1, 19 // 10, 1, false),
            (1.0, -2sqrt(0.91), 1.0, false),
            (1.0, 2sqrt(0.91), 1.0, false),
            (3, -2sqrt(3), 1, false),
            (3, 2sqrt(3), 1, false),
            (10^6 + 1, -2000, 1, false),
            (10^16 + 1, 2 * 10^8, 1, false),
            (1.0e-6, -2.0e-6 * sqrt(1 - 1.0e-4), 1.0e-6, false),
        )
        quartic = a + b * x^2 + c * x^4
        scale = Float64(a / c)^(1 / 4)
        points = if b / c < 0
            xmin = sqrt(-b / 2c)
            (xmin, xmin * (1 + 1.0e-3), 0.3scale, 2scale)
        else
            (0.1scale, 0.5scale, scale, 2scale)
        end
        accurate(g, f) = all(p -> isapprox(evaluate(g, p), evaluate(f, big(p)); rtol = 1.0e-12), points)
        @testset "$id" for (id, numerator, closed_form) in (
                ("1_2_2_1_7", 1, true),
                ("1_2_2_2_22", x^3, true),
                ("1_2_2_2_22", x^(7 // 2), false),
                ("1_2_2_2_23", x^2, true),
                ("1_2_2_2_23", x^(3 // 2), false),
                ("1_2_2_3_27", 2 + 3x^2, true),
            )
            f = numerator / quartic
            rewritten = apply_by_id(id, f)
            if accepted
                @test accurate(replace_integrals(rewritten), f)
                if closed_form
                    antiderivative = SymbolicIntegration.repeated_prewalk(rewritten)
                    @test !SymbolicIntegration.contains_int(antiderivative)
                    @test accurate(Symbolics.derivative(Symbolics.wrap(antiderivative), x), f)
                end
            else
                @test rewritten === SymbolicIntegration.DECLINED
            end
        end
        @testset "integrate($numerator / quartic)" for numerator in (1, 2 + 3x^2)
            f = numerator / quartic
            if accepted
                for method in ((), (RuleBasedMethod(),))
                    result = integrate(f, x, method...)
                    @test !SymbolicIntegration.contains_int(result)
                    @test accurate(Symbolics.derivative(Symbolics.wrap(result), x), f)
                end
            else
                @test isequal(integrate(f, x, RuleBasedMethod()), SymbolicIntegration.∫(f, x))
            end
        end
    end

    @testset "4_7_7_12" begin
        # The rewrite is a constant times an integral. Its derivative uses
        # the integrand even when the exponential form itself cannot be solved.
        points = (-1.5, -0.1, 0.1, 1.6)
        for n in (2, 3, -2)
            f = 2^(1 + 2x) * cot(1 + 3x)^n
            rewritten = apply_by_id("4_7_7_12", f)
            @test SymbolicIntegration.contains_int(rewritten)
            derivative = replace_integrals(rewritten)
            for point in points
                @test evaluate(derivative, point) ≈ evaluate(f, point) atol = 1.0e-12 rtol = 1.0e-12
            end
            check_default(f, points)
        end
    end

    @testset "Trinomial powers with unbound Rubi factors" for trig in (sin, cos)
        f = (1 + 2trig(x)^2 + trig(x)^4)^(1 // 3)
        @test isequal(integrate(f, x), SymbolicIntegration.∫(f, x))
    end
end
