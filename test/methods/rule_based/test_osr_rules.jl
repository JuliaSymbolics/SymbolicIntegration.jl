using Test
using SymbolicIntegration
using Symbolics

# `osr_fixture` holds one OpenSymbolicRules rule file, (a+b x)^m, and an
# errata file with one `replace` record; see its README.
const OSR_FIXTURE = joinpath(@__DIR__, "osr_fixture")

@testset "OpenSymbolicRules rules" begin
    rs = SymbolicIntegration.load_osr_rules(OSR_FIXTURE)
    nhost = length(SymbolicIntegration.OSR_HOST_RULES)
    @test rs.identifiers[(nhost + 1):end] == ["1.1.1.1#$i" for i in 1:5]
    @test length(rs.rules) == length(rs.identifiers)
    @test isempty(rs.skipped)
    @test rs.errata == ["1.1.1.1#3"]
    @test SymbolicIntegration.osr_rules(OSR_FIXTURE) === SymbolicIntegration.osr_rules(OSR_FIXTURE)
    @test_throws ArgumentError SymbolicIntegration.load_osr_rules(@__DIR__)

    @variables x a b
    method = OSRRuleMethod(rules_dir = OSR_FIXTURE)
    point = Dict(x => 0.7, a => 1.3, b => 0.4)
    for (f, F) in (
            (1 / x, log(x)),
            (x^3, x^4 / 4),
            (Num(5), 5x),
            (3x^2, x^3),
            (1 / (a + b * x), log(a + b * x) / b),
            ((a + b * x)^3, (a + b * x)^4 / (4b)),
        )
        result = integrate(f, x, method)
        @test !SymbolicIntegration.contains_int(result)
        difference = Symbolics.value(substitute(result - F, point; fold = Val(true)))
        @test isapprox(difference, 0; atol = 1.0e-12)
    end

    # A rule set without a rule for the integrand leaves it unevaluated.
    @test SymbolicIntegration.contains_int(integrate(sin(x), x, method))
    # `OSRRuleMethod` swaps the rule table only for its own call.
    @test SymbolicIntegration.RULE_TABLE[][1] === SymbolicIntegration.RULES
    @test_throws ArgumentError integrate(x, x, OSRRuleMethod(rules_dir = ""))
end
