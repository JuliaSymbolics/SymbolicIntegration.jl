using Test
using SymbolicIntegration
using Symbolics

const SI = SymbolicIntegration
rule_1_1_1_3(n) = SI.RULES[findfirst(==("1_1_1_3_$n"), SI.IDENTIFIERS)]

@testset "[RuleBased] 1.1.1.3 rules with predicate slots" begin
    @syms x

    @testset "predicates restrict the exponent" begin
        @test SI.rule2(rule_1_1_1_3(12), sqrt(1 + x) / ((2 + x) * (3 + x))) !== nothing
        @test SI.rule2(rule_1_1_1_3(12), (1 + x)^(3 // 2) / ((2 + x) * (3 + x))) === nothing
        @test SI.rule2(rule_1_1_1_3(13), (1 + x)^(3 // 2) / ((2 + x) * (3 + x))) !== nothing
        @test SI.rule2(rule_1_1_1_3(13), sqrt(1 + x) / ((2 + x) * (3 + x))) === nothing
        @test SI.rule2(rule_1_1_1_3(4), (1 + 2x) * x^2 * (3 + 4x)^2) !== nothing
    end

    @testset "slots without defaults are not optional" begin
        # e in (e + f*x)^p has no default, so x^3 is not a match for it
        @test SI.rule2(rule_1_1_1_3(4), (2 + 3x) * sqrt(2x) * x^3) === nothing
        @test SI.rule2(rule_1_1_1_3(23), (1 + x) * (2 + x) / (3 + x)^4) !== nothing
        @test SI.rule2(rule_1_1_1_3(23), x * (2 + x) / (3 + x)^4) !== nothing
    end
end
