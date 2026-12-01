using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

# Issue #176: a rule cycle recreated the original integral inside a sum or
# product. `repeated_prewalk` dropped `visited` when recursing into the
# arguments of a non-integral term, so the recreated integral was processed
# again and `integrate(log(a + b*x)/(1 + x), x)` never returned.

@testset "[RuleBased] repeated_prewalk cycle guard" begin
    @variables x
    @syms pair176(u, v)
    xv = Symbolics.value(x)
    int_exp = SymbolicIntegration.∫(Symbolics.value(exp(x)), xv)

    @testset "an ancestor integral reappearing in a descendant is left alone" begin
        # Seeding `visited` with `int_exp` stands in for having already
        # rewritten that integral on the path down to this term. The guard
        # must survive the descent through `pair176`'s arguments: on the
        # unfixed code the descendant is evaluated to `exp(x)` instead.
        expr = Symbolics.value(pair176(int_exp, xv))
        result = SymbolicIntegration.repeated_prewalk(expr; visited = Set([int_exp]))
        @test SymbolicIntegration.contains_int(result)
        @test isequal(result, expr)
    end

    @testset "identical integrals in sibling positions are both evaluated" begin
        # Siblings are not a cycle: each gets its own copy of the ancestor
        # set, so neither blocks the other.
        expr = Symbolics.value(pair176(int_exp, int_exp))
        result = SymbolicIntegration.repeated_prewalk(expr)
        @test !SymbolicIntegration.contains_int(result)
        args = SymbolicUtils.arguments(result)
        @test length(args) == 2
        @test all(arg -> SymbolicIntegration.eq(arg, Symbolics.value(exp(x))), args)
    end

    @testset "integrate(log(a + b*x)/(1 + x), x) returns" begin
        # Run in a subprocess under a hard timeout so a regression fails
        # this testset instead of hanging CI.
        active_project = Base.active_project()
        project_root = active_project === nothing ?
            dirname(dirname(dirname(@__DIR__))) : dirname(active_project)
        child_code = """
        using SymbolicIntegration, Symbolics
        @variables x a b
        integrate(log(a + b*x) / (1 + x), x, RuleBasedMethod())
        println("RULEBASED_RETURNED")
        flush(stdout)
        integrate(log(a + b*x) / (1 + x), x)
        println("DEFAULT_RETURNED")
        flush(stdout)
        """
        mktempdir() do dir
            script = joinpath(dir, "child.jl")
            write(script, child_code)
            out_path = joinpath(dir, "stdout.txt")
            err_path = joinpath(dir, "stderr.txt")
            cmd = `$(Base.julia_cmd()) --project=$(project_root) $(script)`
            out_io = open(out_path, "w")
            err_io = open(err_path, "w")
            proc = run(pipeline(cmd; stdout = out_io, stderr = err_io); wait = false)
            close(out_io)
            close(err_io)
            timedwait(() -> process_exited(proc), 180.0; pollint = 0.5)
            timed_out = !process_exited(proc)
            if timed_out
                kill(proc)
                wait(proc)
            end
            output = read(out_path, String)
            @test !timed_out
            @test success(proc)
            @test occursin("RULEBASED_RETURNED", output)
            @test occursin("DEFAULT_RETURNED", output)
        end
    end
end
