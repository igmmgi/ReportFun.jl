# Rebuild the example outputs and the README images in docs/src/assets/readme/.
#
#     julia --project=. make_images.jl
#
# Requires pdflatex, quarto (with its bundled Typst), libreoffice (Word -> PDF for the
# screenshot), pdftoppm, and ImageMagick (`magick`).

const HERE = @__DIR__
const MS = joinpath(HERE, "manuscript")
const BUILD = joinpath(HERE, "build")
const ASSETS = joinpath(HERE, "..", "docs", "src", "assets", "readme")
mkpath(BUILD)
mkpath(ASSETS)

quiet(cmd) = run(pipeline(cmd; stdout = devnull, stderr = devnull))

function pdflatex(tex::AbstractString; dir::AbstractString)
    for _ in 1:2
        quiet(Cmd(`pdflatex -interaction=nonstopmode -halt-on-error -output-directory=$BUILD $tex`; dir = dir))
    end
    return joinpath(BUILD, splitext(basename(tex))[1] * ".pdf")
end

# PDF page -> trimmed PNG with a white border
function png(pdf::AbstractString, name::AbstractString; page::Int = 1, dpi::Int = 200, crop = nothing)
    stem = joinpath(BUILD, name)
    quiet(`pdftoppm -png -r $dpi -f $page -l $page -singlefile $pdf $stem`)
    out = joinpath(ASSETS, name * ".png")
    args = isnothing(crop) ? String[] : ["-crop", crop, "+repage"]
    quiet(`magick $(stem).png $args -trim +repage -bordercolor white -border 24 $out`)
    println("  wrote ", relpath(out, HERE))
    return out
end

println("1. Running analysis.jl")
run(Cmd(`$(Base.julia_cmd()) --project=$HERE analysis.jl`; dir = HERE))

println("2. LaTeX manuscript")
png(pdflatex("manuscript.tex"; dir = MS), "latex_pdf")

println("3. Hero image")
cp(joinpath(MS, "stats.tex"), joinpath(BUILD, "stats.tex"); force = true)
cp(joinpath(HERE, "images", "hero.tex"), joinpath(BUILD, "hero.tex"); force = true)
png(pdflatex("hero.tex"; dir = BUILD), "hero"; dpi = 220)

println("4. Typst")
quiet(Cmd(`quarto typst compile manuscript.typ $(joinpath(BUILD, "typst.pdf"))`; dir = MS))
png(joinpath(BUILD, "typst.pdf"), "typst_pdf")

println("5. Quarto -> Word")
quiet(Cmd(`quarto render manuscript.qmd --to docx`; dir = MS))
mv(joinpath(MS, "manuscript.docx"), joinpath(BUILD, "quarto.docx"); force = true)
quiet(`soffice --headless --convert-to pdf --outdir $BUILD $(joinpath(BUILD, "quarto.docx"))`)
png(joinpath(BUILD, "quarto.pdf"), "quarto_docx")

println("Done.")
