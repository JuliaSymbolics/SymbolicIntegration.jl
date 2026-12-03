using Test
using SymbolicIntegration

@testset "[RuleBased] rule file invalidates the precompile cache" begin
    loader = pkgdir(SymbolicIntegration, "src", "methods", "rule_based", "rules_loader.jl")
    mktempdir() do dir
        fixture = joinpath(dir, "RuleCacheFixture")
        src = mkpath(joinpath(fixture, "src"))
        rules = mkpath(joinpath(src, "rules2"))
        rule = joinpath(rules, "fixture_rule.jl")
        cp(loader, joinpath(src, "rules_loader.jl"))
        write(
            joinpath(fixture, "Project.toml"), """
            name = "RuleCacheFixture"
            uuid = "227cda5d-3c28-457c-88a5-d57023f12662"
            """,
        )
        write(
            joinpath(src, "RuleCacheFixture.jl"), """
            module RuleCacheFixture
            const RULES = Int[]
            const IDENTIFIERS = String[]
            const all_rules_paths = ["fixture_rule.jl"]
            include("rules_loader.jl")
            end
            """,
        )

        code = "using RuleCacheFixture; println(only(RuleCacheFixture.RULES))"
        cmd = addenv(
            `$(Base.julia_cmd()) --startup-file=no --compiled-modules=yes -e $code`,
            "JULIA_LOAD_PATH" => dir, "JULIA_DEPOT_PATH" => joinpath(dir, "depot"),
        )
        write(rule, """file_rules = [("1", 101)]""")
        @test last(split(readchomp(cmd), '\n')) == "101"
        # Julia's timestamp-based cache validation needs distinguishable mtimes.
        sleep(1.1)
        write(rule, """file_rules = [("1", 202)]""")
        @test last(split(readchomp(cmd), '\n')) == "202"
    end
end
