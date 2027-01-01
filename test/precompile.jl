using Test
import SymbolicIntegration

@testset "Cold precompile with strict deprecations" begin
    mktempdir() do project
        # A distinct source path invalidates cached package images while allowing reuse of dependency caches.
        package = pkgdir(SymbolicIntegration)
        cp(joinpath(package, "src"), joinpath(project, "src"))
        cp(joinpath(package, "Project.toml"), joinpath(project, "Project.toml"))
        for file in readdir(dirname(Base.active_project()); join = true)
            name = basename(file)
            if occursin(r"^(Julia)?Manifest(-v\d+\.\d+)?\.toml$", name)
                cp(file, joinpath(project, name))
            end
        end

        script = """
        using SymbolicIntegration, Symbolics
        @variables x
        method = RischMethod(; catch_errors = false)
        for f in (1 / (1 + 2cos(x)), 1 / (2 + sin(x))^2, 1 / (x^2 + 2)^2)
            integrate(f, x, method)
        end
        for f in (
                exp(x) * sin(x), 1 / (1 + 2cos(x)), exp(exp(x) + x),
                acot(cosh(x)) * cosh(x) / sinh(x)^4,
            )
            result = integrate(f, x, method)
            residual = Symbolics.derivative(result, x) - f
            evaluate = Symbolics.build_function(residual, x; expression = Val(false))
            @assert all(point -> abs(evaluate(point)) < 1.0e-8, (0.7 + 0im, 1.2 + 0im, 1.8 + 0im))
        end
        println("Strict cold-cache load and Risch integrations passed")
        """
        depot = join([joinpath(project, "depot"); DEPOT_PATH], Sys.iswindows() ? ';' : ':')
        cmd = `$(Base.julia_cmd()) --startup-file=no --compiled-modules=yes --code-coverage=none --pkgimages=yes --check-bounds=auto --threads=1 --depwarn=error --project=$project`
        mktemp(project) do _, errors
            loaded = success(pipeline(addenv(`$cmd -e $script`, "JULIA_DEPOT_PATH" => depot); stdout, stderr = errors))
            diagnostics = read(seekstart(errors), String)
            print(stderr, diagnostics)
            @test loaded
            @test !occursin("Internal error: encountered unexpected error during compilation", diagnostics)
        end

        cache_flags = VERSION >= v"1.11" ? ["--compiled-modules=strict", "--pkgimages=existing"] : String[]
        for (integrand, specialization) in (
                ("exp(x) * sin(x)", "CoupledDECancelExp"),
                ("log(x) + log(1 + x) + log(2 + x)", "ParamPolyRischDE"),
            )
            @testset "$specialization cache reuse" begin
                warm_script = """
                using SymbolicIntegration, Symbolics
                @variables x
                f = $integrand
                result = integrate(f, x, RischMethod(; catch_errors = false))
                residual = Symbolics.derivative(result, x) - f
                evaluate = Symbolics.build_function(residual, x; expression = Val(false))
                @assert all(point -> abs(evaluate(point)) < 1.0e-8, (0.7 + 0im, 1.2 + 0im, 1.8 + 0im))
                """
                trace = joinpath(project, "$specialization.jl")
                warm_cmd = `$cmd $cache_flags --trace-compile=$trace -e $warm_script`
                mktemp(project) do _, output
                    loaded = success(pipeline(addenv(warm_cmd, "JULIA_DEPOT_PATH" => depot); stdout = output, stderr = output))
                    diagnostics = read(seekstart(output), String)
                    loaded || print(stderr, diagnostics)
                    @test loaded
                    @test !occursin(r"Loaded \d+ rules from \d+ files", diagnostics)
                    @test !occursin("Internal error: encountered unexpected error during compilation", diagnostics)
                    unexpected = filter(line -> occursin(specialization, line), readlines(trace))
                    @test isempty(unexpected)
                end
            end
        end
    end
end
