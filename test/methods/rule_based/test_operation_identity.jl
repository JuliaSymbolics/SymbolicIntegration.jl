using Test
using SymbolicIntegration
using Symbolics
import SpecialFunctions

module ShadowRuleOperations
    import Symbolics

    sin(t) = t^2
    log(t) = t^2
    erf(t) = t^2
    ∫(t, _) = t^2
    Symbolics.@register_symbolic sin(t)
    Symbolics.@register_symbolic log(t)
    Symbolics.@register_symbolic erf(t)
    Symbolics.@register_symbolic ∫(t, x)
end

@testset "Rule operation identity" begin
    @variables x y
    for (pattern, genuine, shadow) in (
            (:(sin(~a)), sin(x), ShadowRuleOperations.sin(x)),
            (:(log(~~a)), log(x), ShadowRuleOperations.log(x)),
            (:(erf(~a)), SpecialFunctions.erf(x), ShadowRuleOperations.erf(x)),
            (:(∫(~a, ~b)), SymbolicIntegration.∫(x, y), ShadowRuleOperations.∫(x, y)),
        )
        rule = pattern => :(~a)
        @test SymbolicIntegration.rule2(rule, Symbolics.unwrap(genuine)) !== nothing
        @test SymbolicIntegration.rule2(rule, Symbolics.unwrap(shadow)) === nothing
    end

    @test SymbolicIntegration.contains_int(1 + SymbolicIntegration.∫(x, y))
    @test !SymbolicIntegration.contains_int(1 + ShadowRuleOperations.∫(x, y))

    @variables t
    function check_derivative(result, op)
        primitive = Symbolics.build_function(result, t; expression = Val(false))
        h = 1.0e-5
        for point in (0.4, 0.7, 1.1)
            slope = (primitive(point + h) - primitive(point - h)) / (2h)
            @test isapprox(slope, op(point); rtol = 1.0e-7)
        end
    end

    for (label, op, shadow) in (
                ("sine", sin, ShadowRuleOperations.sin),
                ("logarithm", log, ShadowRuleOperations.log),
                ("error function", SpecialFunctions.erf, ShadowRuleOperations.erf),
            ), catch_errors in (true, false)
        @testset "$label, catch_errors=$catch_errors" begin
            kwargs = (; catchNotImplementedError = catch_errors, catchAlgorithmFailedError = catch_errors)
            integrand = shadow(t)
            unevaluated = SymbolicIntegration.∫(integrand, t)
            rule_method = RuleBasedMethod()
            risch_method = RischMethod(; catch_errors)

            check_derivative(integrate(op(t), t, rule_method), op)
            check_derivative(integrate(op(t), t; kwargs...), op)
            result = integrate(integrand, t, rule_method)
            isequal(result, unevaluated) || check_derivative(result, shadow)

            if catch_errors
                result = integrate(integrand, t; kwargs...)
                isequal(result, unevaluated) || check_derivative(result, shadow)
                @test isequal(integrate(integrand, t, risch_method), unevaluated)
            else
                @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, t, risch_method)
                @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, t; kwargs...)
            end

            if op === SpecialFunctions.erf
                integrand = op(t)
                if catch_errors
                    @test isequal(integrate(integrand, t, risch_method), SymbolicIntegration.∫(integrand, t))
                else
                    @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, t, risch_method)
                end
            else
                check_derivative(integrate(op(t), t, risch_method), op)
            end
        end
    end
end
