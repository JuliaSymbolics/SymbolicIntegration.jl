using Test
using SymbolicIntegrationMaxima

@testset "Maxima result extraction" begin
    start = SymbolicIntegrationMaxima.RESULT_START
    stop = SymbolicIntegrationMaxima.RESULT_END
    prefixes = ("", "(%i1) ", "(%i42)\t", "(%i1) (%i1) ", repeat("(%i1) ", 33), "(%i42)\t(%i42) ")
    for prefix in prefixes
        output = "$(prefix)$(start)\n2\n$(stop)\n"
        @test SymbolicIntegrationMaxima.extract_result(output, "1+1") == "2"
    end

    echoed_script = """
    printf(true, "$(start)~%~a~%$(stop)~%", string(1+1))
    some other failure
    """
    protocol_error = try
        SymbolicIntegrationMaxima.extract_result(echoed_script, "1+1")
    catch err
        err
    end
    @test protocol_error isa MaximaError
    @test protocol_error.kind === :protocol

    evaluation = "expt: undefined: 0 to a negative exponent."
    failed_output = "1/0\n$(evaluation)\n -- an error. To debug this try: debugmode(true);\n"
    syntax = "incorrect syntax: * is not a prefix operator"
    file_syntax = "stringproc.mac:1:5:$(syntax)"
    path_syntax = "/opt/maxima:dist/share/$(file_syntax)"
    syntax_warning = "Ignoring option with incorrect syntax"
    assumption_warning = "Documentation entry: Acceptable answers are ..."
    question = "Is n equal to - 1?"
    question_start = SymbolicIntegrationMaxima.QUESTION_START
    question_end = SymbolicIntegrationMaxima.QUESTION_END
    assumption_abort = SymbolicIntegrationMaxima.ASSUMPTION_ABORT
    traced_batch = "+ exec maxima --batch-string=:lisp (progn (format t \"$(question_start)~%\") (merror \"$(assumption_abort)\"))"
    question_frame = " \t(%i2)\t$(question_start) \t\r\n$(question)\r\n \t(%i2)\t$(question_end) \t\r\n"
    for (output, stderr, kind, detail) in (
            (failed_output, syntax_warning, :evaluation, evaluation),
            (failed_output, assumption_warning, :evaluation, evaluation),
            (failed_output, syntax, :evaluation, evaluation),
            ("", "$(syntax_warning)\n$(assumption_warning)", :protocol, syntax_warning),
            ("", traced_batch, :protocol, "Could not find the result marker"),
            ("", "$(assumption_abort) was echoed\n", :protocol, "Could not find the result marker"),
            ("", "(%i2) (%i2) $(syntax)\n", :syntax, syntax),
            (file_syntax, "", :syntax, file_syntax),
            ("", file_syntax, :syntax, file_syntax),
            ("(%i2) $(file_syntax)", "", :syntax, file_syntax),
            ("", "warning: $(file_syntax)", :protocol, file_syntax),
            (path_syntax, "", :syntax, path_syntax),
            ("", "(%i2) $(path_syntax)", :syntax, path_syntax),
            ("", "warning: $(path_syntax)", :protocol, path_syntax),
            ("", "(%i2)\t-- an error.\n", :evaluation, "-- an error."),
            ("", question_frame, :assumption, question),
            ("", "$(question_frame)\t$(assumption_abort) \t\r\n", :assumption, question),
            ("$(question)\n", " \t(%i2)\t$(assumption_abort) \t\r\n", :assumption, question),
            ("(%i2) $(question)\n", "(%i2) Acceptable answers are yes, y, Y, no, n, N.\n", :assumption, question),
            ("$(question)\nRETRIEVE: End of file encountered.\n", "", :assumption, question),
            ("debug: $(question_start)\nPrevious run timed out\n$(question_end)\nRETRIEVE: End of file encountered.\n", question_frame, :assumption, question),
            ("$(question_start)\nPrevious run timed out\n$(question_end) was echoed\n", question_frame, :assumption, question),
            ("$(question_start)\nPrevious run timed out\n", "$(question_end)\n$(question)\n", :assumption, question),
        )
        @testset "$kind with stderr $(repr(stderr))" begin
            err = try
                SymbolicIntegrationMaxima.extract_result(output, "1/0", stderr)
            catch caught
                caught
            end
            @test err isa MaximaError
            @test err.kind === kind
            @test occursin(detail, err.message)
            if kind !== :assumption
                @test occursin(strip(stderr), err.message)
            end
        end
    end

    if Sys.which("maxima") !== nothing
        @testset "Syntax errors from loaded files" begin
            mktempdir() do dir
                path = joinpath(dir, "invalid.mac")
                write(path, "1 + * 2\$\n")
                for command in ("load", "batchload")
                    err = try
                        maxima_call("$(command)($(repr(path)))")
                    catch caught
                        caught
                    end
                    @test err isa MaximaError
                    @test err.kind === :syntax
                    @test occursin(syntax, err.message)
                end
            end
        end
    end

    @testset "Stdout assumption question takes precedence" begin
        log = "Previous run timed out"
        stderr = "$(question_start)\n$(log)\n$(question_end)\n"
        question = "Is n equal to -1?"
        for diagnostic in ("Acceptable answers are yes, y, Y, no, n, N.", "RETRIEVE: End of file encountered.")
            err = try
                SymbolicIntegrationMaxima.extract_result("$(question)\n$(diagnostic)\n", "integrate(x^n,x)", stderr)
            catch caught
                caught
            end
            @test err isa MaximaError
            @test err.kind === :assumption
            @test occursin(question, err.message)
            @test !occursin(log, err.message)
        end
    end
end
