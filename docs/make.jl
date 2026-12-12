using Documenter, SymbolicIntegration, SymbolicIntegrationMaxima, Symbolics
import SymbolicIntegrationRischIntegrate

makedocs(
    sitename = "SymbolicIntegration.jl",
    modules = [SymbolicIntegration, SymbolicIntegrationMaxima, SymbolicIntegrationRischIntegrate],
    clean = true,
    doctest = true,
    linkcheck = false,
    checkdocs = :exports,
    checkdocs_ignored_modules = [SymbolicIntegrationRischIntegrate.RischIntegrate],
    format = Documenter.HTML(
        assets = String[],
        canonical = "https://symbolicintegration.juliasymbolics.org/stable/",
        analytics = "G-6NLF2W4VR1",
    ),
    pages = [
        "Home" => "index.md",
        "Manual" => [
            "manual/contributing.md",
        ],
        "Integration Methods" => [
            "methods/overview.md",
            "methods/rulebased.md",
            "methods/risch.md",
            "methods/maxima.md",
            "methods/rischintegrate.md",
        ],
        "API Reference" => "api.md",
    ],
)

deploydocs(
    repo = "github.com/JuliaSymbolics/SymbolicIntegration.jl.git",
    target = "build",
    devbranch = "main",
    push_preview = true,
)
