using Documenter
using ReportFun

# Use the README as the landing page (adjusting asset and example links for docs/src/)
readme = read(joinpath(@__DIR__, "..", "README.md"), String)
readme = replace(readme,
    "docs/src/assets/" => "assets/",
    "(examples/)" => "(https://github.com/igmmgi/ReportFun.jl/tree/main/examples)",
    "(examples/" => "(https://github.com/igmmgi/ReportFun.jl/blob/main/examples/",
)
write(joinpath(@__DIR__, "src", "index.md"), readme)

makedocs(;
    sitename = "ReportFun.jl",
    modules = [ReportFun],
    repo = Remotes.GitHub("igmmgi", "ReportFun.jl"),
    pages = ["Home" => "index.md", "Guide" => "guide.md", "API" => "api.md"],
    format = Documenter.HTML(;
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical = "https://igmmgi.github.io/ReportFun.jl/",
    ),
    checkdocs = :exports,
    warnonly = [:missing_docs, :cross_references],
)
