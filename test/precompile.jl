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
        println("Strict cold-cache load and Risch integrations passed")
        """
        depot = join([joinpath(project, "depot"); DEPOT_PATH], Sys.iswindows() ? ';' : ':')
        cmd = `$(Base.julia_cmd()) --startup-file=no --compiled-modules=yes --code-coverage=none --check-bounds=auto --threads=1 --depwarn=error --project=$project -e $script`
        mktemp(project) do _, errors
            loaded = success(pipeline(addenv(cmd, "JULIA_DEPOT_PATH" => depot); stdout, stderr = errors))
            diagnostics = read(seekstart(errors), String)
            print(stderr, diagnostics)
            @test loaded
            @test !occursin("Internal error: encountered unexpected error during compilation", diagnostics)
        end
    end
end
