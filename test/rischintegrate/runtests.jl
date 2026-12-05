using Test
using Symbolics
using SymbolicIntegration
# not `using`: RischIntegrate also exports `integrate`
import RischIntegrate

@variables x a

# F′ = f at sample points inside the domain of both
function is_antiderivative(F, f; points = (1.3, 1.7, 2.9), parameters = Dict())
    residual = expand_derivatives(Differential(x)(F)) - f
    at(ex, p) = Symbolics.value(substitute(ex, merge(Dict(x => p), parameters); fold = Val(true)))
    return all(p -> abs(at(residual, p)) <= 1.0e-10 * max(1, abs(at(f, p))), points)
end

unevaluated(f) = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))

function rischintegrate_references!(names, expr)
    expr isa Expr || return
    if Meta.isexpr(expr, :., 2) && expr.args[1] === :RischIntegrate
        name = expr.args[2]
        push!(names, name isa QuoteNode ? name.value : name)
    elseif Meta.isexpr(expr, :(:)) && first(expr.args) == Expr(:., :RischIntegrate)
        for imported in expr.args[2:end]
            name = Meta.isexpr(imported, :as) ? first(imported.args) : imported
            binding = only(name.args)
            binding === :RischIntegrate || push!(names, binding)
        end
    end
    foreach(arg -> rischintegrate_references!(names, arg), expr.args)
    return
end

@testset "RischIntegrate extension" begin
    method = RischIntegrateMethod()
    strict = RischIntegrateMethod(catch_errors = false)

    @testset "Public backend bindings" begin
        path = pkgdir(SymbolicIntegration, "ext", "SymbolicIntegrationRischIntegrateExt.jl")
        source = read(path, String)
        references = Set{Symbol}()
        rischintegrate_references!(references, Meta.parse("begin\n$source\nend"))
        @test :integrate in references
        for name in sort!(collect(references))
            @testset "$name" begin
                @test Base.ispublic(RischIntegrate, name)
            end
        end
    end

    @testset "Antiderivatives" begin
        for f in (
                x / sqrt(x^2 + 1), 1 / sqrt(x^2 + 1), exp(x) / x, 1 / log(x),
                exp(-x^2), 1 / (x * sqrt(x^2 + 1)), Num(2),
            )
            F = integrate(f, x, method)
            @test F isa Num
            @test is_antiderivative(F, f)
        end
        @test is_antiderivative(integrate(x * exp(a * x), x, method), x * exp(a * x); parameters = Dict(a => 0.7))
        @test is_antiderivative(integrate(x * exp(x), method), x * exp(x))
    end

    @testset "Beyond RischMethod" begin
        f = 1 / sqrt(x^2 + 1)
        @test isequal(integrate(f, x, RischMethod()), unevaluated(f))
        @test is_antiderivative(integrate(f, x, method), f)
    end

    @testset "Keywords are forwarded" begin
        f = 1 / (x^2 + a)
        F = integrate(f, x, method; signs = [a => :negative])
        @test is_antiderivative(F, f; parameters = Dict(a => -0.7))
        @test isequal(integrate(x * exp(x), x, method; timeout = 0), unevaluated(x * exp(x)))
        @test_throws RischIntegrate.TimedOut integrate(x * exp(x), x, strict; timeout = 0)

        build = (op, args...) -> Expr(:call, nameof(op), args...)
        lift = n -> Expr(:call, :+, n, 0)
        for m in (method, strict), (f, kwargs) in ((x, (; build)), (Num(0), (; lift)))
            @test_throws ArgumentError integrate(f, x, m; kwargs...)
            @test_throws "result of type Expr" integrate(f, x, m; kwargs...)
        end

        for m in (method, strict)
            @test is_antiderivative(integrate(x, x, m; build = (op, args...) -> op(args...)), x)
            @test_throws ArgumentError integrate(x, x, m; timeout = -1)
            for err in (MethodError(identity, ()), BoundsError(), InterruptException())
                @test_throws typeof(err) integrate(x, x, m; build = (op, args...) -> throw(err))
            end
        end
    end

    @testset "No antiderivative" begin
        for (f, name) in ((exp(x^x), :NotElementary), (abs(x), :RischNotImplemented))
            refusal = try
                RischIntegrate.integrate(Symbolics.unwrap(f), Symbolics.unwrap(x))
            catch err
                err
            end
            @test refusal isa Exception && parentmodule(typeof(refusal)) === RischIntegrate
            @test nameof(typeof(refusal)) === name
            @test isequal(integrate(f, x, method), unevaluated(f))
            @test_throws typeof(refusal) integrate(f, x, strict)
        end
        f = exp(x^x)
        @test isequal(integrate(f, x, method), integrate(f, x, RischMethod()))
    end

    @testset "Root sums have no Num form" begin
        f = 1 / (x^5 - x - 1)
        for domain in (:real, :complex)
            @test isequal(integrate(f, x, method; domain), unevaluated(f))
            @test_throws ArgumentError integrate(f, x, strict; domain)
            @test_throws "root sums" integrate(f, x, strict; domain)
        end
    end
end
