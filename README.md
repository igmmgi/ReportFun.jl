# ReportFun.jl

[![Docs](https://img.shields.io/badge/docs-stable-blue.svg)](https://igmmgi.github.io/ReportFun.jl/)
[![Tests](https://github.com/igmmgi/ReportFun.jl/actions/workflows/test.yml/badge.svg)](https://github.com/igmmgi/ReportFun.jl/actions/workflows/test.yml)
[![Documentation](https://github.com/igmmgi/ReportFun.jl/actions/workflows/docs.yml/badge.svg)](https://github.com/igmmgi/ReportFun.jl/actions/workflows/docs.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

A Julia package for recording statistical results from analysis scripts and inserting them into LaTeX, Quarto, and Typst documents, inspired by `Sweave`/`knitr`, `papaja`, and `psychReport`.

**Note**: ReportFun.jl does not perform statistical inference. It records numbers computed by your own code or packages such as AnovaFun.jl, MixedModels.jl, GLM.jl, and HypothesisTests.jl, stores them at full precision in JSON, and formats them for manuscripts.

![Analysis script to compiled PDF workflow](docs/src/assets/readme/hero.png)

## Installation

ReportFun.jl is not yet registered in the General registry. To install from GitHub:

```julia
using Pkg
Pkg.add(url = "https://github.com/igmmgi/ReportFun.jl")
```

## Complete Example

The [examples/](examples/) folder contains a runnable 2 × 2 congruency sequence effect analysis using `AnovaFun.ExampleData` (30 participants; `PreviousCongruency × CurrentCongruency`).

Add a `ReportFun.toml` at your project root so every script writes to the same store automatically:

```toml
store = "manuscript/stats.json"
style = "APA7"
latex = "manuscript/stats.tex"
typst = "manuscript/rep.typ"
quarto = "manuscript"
```

Record results inline in [examples/analysis.jl](examples/analysis.jl) with `report!` (which returns its input) or `@report`:

```julia
using ReportFun, AnovaFun, CSV, DataFrames, Statistics

data = CSV.read(AnovaFun.ExampleData, DataFrame)

@report n_subj = length(unique(data.Subject))

# 2 × 2 repeated-measures ANOVA (records aov.previouscongruency, aov.currentcongruency,
# and aov.previouscongruency_x_currentcongruency)
aov = anova(data, :RT, :Subject; within = [:PreviousCongruency, :CurrentCongruency]) |> report!("aov")

# Simple effects of current congruency (records ce.congruent and ce.incongruent)
pw = pairwise(emmeans(aov); simple = :CurrentCongruency) |> report!("ce"; unit = "ms", digits = 1)

# Table 1 from a DataFrame, and Table 2 directly from the AnovaResult
cells = combine(groupby(data, [:PreviousCongruency, :CurrentCongruency]), :RT => mean => :M, :RT => std => :SD)
cells |> report!("cell_means"; headers = ["Previous trial", "Current trial", :M, :SD],
                 align = [:l, :l, :r, :r], digits = 1, caption = "Mean Reaction Times (ms) by Condition", label = "tbl-means")

ReportTable(aov;
    effect_map = Dict("PreviousCongruency" => "Previous trial", "CurrentCongruency" => "Current trial",
                      "PreviousCongruency × CurrentCongruency" => "Previous × Current"),
    caption = "Repeated-Measures ANOVA on Reaction Times", label = "tbl-anova",
) |> report!("anova")
```

In [examples/manuscript/manuscript.tex](examples/manuscript/manuscript.tex), add `\input{stats}` in the preamble and insert results with `\rep{...}`:

```latex
Mean reaction times are shown in Table~\ref{tbl-means}. A 2 (previous trial: congruent,
incongruent) $\times$ 2 (current trial: congruent, incongruent) repeated-measures ANOVA across
\rep{n_subj} participants (Table~\ref{tbl-anova}) showed a congruency effect,
\rep{aov.currentcongruency}, no main effect of the previous trial,
\rep{aov.previouscongruency}, and an interaction between the two factors,
\rep{aov.previouscongruency_x_currentcongruency}. The congruency effect (congruent $-$ incongruent)
was larger after congruent trials (\rep{ce.congruent.diff}; \rep{ce.congruent}) than after
incongruent trials (\rep{ce.incongruent.diff}; \rep{ce.incongruent}), the typical congruency
sequence effect.

\rep{table:cell_means}
\rep{table:anova}
```

### Compiled LaTeX Output

![Compiled LaTeX PDF output](docs/src/assets/readme/latex_pdf.png)

Re-running `analysis.jl` updates every referenced number and table on the next compile, rounded once from full-precision `Float64`.

## Typst and Quarto (Word / HTML / PDF)

The same `stats.json` works directly in Typst (`#rep("aov.currentcongruency")`, `#rep-table("anova")`) and Quarto (`{{< rep aov.currentcongruency >}}`, `{{< rep table:anova >}}`).

<details>
<summary>Show Typst PDF output (examples/manuscript/manuscript.typ)</summary>

![Compiled Typst PDF output](docs/src/assets/readme/typst_pdf.png)

</details>

<details>
<summary>Show Quarto Word (.docx) output (examples/manuscript/manuscript.qmd)</summary>

![Compiled Quarto Word output](docs/src/assets/readme/quarto_docx.png)

</details>

## Styles, Extensions, and Submission

- **Styles**: defaults to `APA7()`, with keyword overrides (e.g. `APA7(micro_symbol = :upgreek)`) and `CustomStyle(...)` for custom formatting rules (see the [Guide](https://igmmgi.github.io/ReportFun.jl/guide/) for all options and additional presets).
- **Package extensions** (loaded automatically): `AnovaFun.jl` (`anova`, `emmeans`, `pairwise`, `paired_ttest`, `independent_ttest`, `sphericity_check`), `MixedModels.jl` (fixed effects, `likelihoodratiotest`, `VarCorr`, fit indices & singular-fit warnings), `GLM.jl` / `StatsModels.jl` (OLS/GLM, `ftest`, `lrtest`, fit indices), `HypothesisTests.jl` (t-/z-tests, correlations, nonparametrics, Fisher's exact, variance/normality/goodness-of-fit tests), and `StatsBase.jl` (`summarystats`), plus zero-dependency `Effects.jl` `DataFrame` support.
- **One-liner publication tables**: build `ReportTable`s directly from `AnovaResult` (single or stacked multi-ANOVA), `EmmeansResult` (single or side-by-side multi-DV), `PairwiseResult`, `GLM`/`MixedModels` (single, multi-model comparison, `likelihoodratiotest`, `VarCorr`, `ftest`, `lrtest`), or any `DataFrame`, with spanners, significance stars, and LaTeX layout options (`longtable`, `floating = false`, `only_contents`, `table*`, `sidewaystable`, `siunitx` `:S`).
- **Summaries and custom values**: descriptives (`mean`, `sd`, `min`, `max`, `quartiles`, `M ± SD`), t-test group means (`means`, `sds`), counts/proportions, correlations (`r`, `rho`, `tau`), Bayes factors (`bf01`, `bf10`), Bayesian posteriors (`median`/`mean`, `hdi`/`cri`, `pd`, `rope`, `rhat`, `ess`), sphericity / Mauchly's $W$ / jackknife $F_c$, ranges, and labelled p-values (`p_min`, `p_adj`, `p_fwer`).
- **Multi-script projects**: several scripts can write to one `stats.json`; each entry is tagged by script name (with cross-script overwrite warnings) so re-running one script updates and prunes only its own entries.
- **Auditing, restyling, and diffing**: verify manuscripts against `stats.json` with `check_manuscript` (catching missing keys with typo suggestions and unused entries), switch journal styles without re-running analyses via `render_project`, and inspect changes between runs with `diff_store`.
- **Self-contained submission**: inline every macro/shortcode and table into standalone `.tex`, `.typ`, or `.qmd` files with `flatten_latex`, `flatten_typst`, and `flatten_quarto`:
  ```julia
  flatten_latex("manuscript/main.tex", "manuscript/stats.json"; output_tex = "submission/main.tex", inline_inputs = true)
  ```

## Documentation

The [Guide](https://igmmgi.github.io/ReportFun.jl/guide/) covers configuration, sub-keys, labelled p-values, tables, styles, Quarto and Typst output, and extending the package. The [API reference](https://igmmgi.github.io/ReportFun.jl/api/) lists every function.

## Acknowledgements

This package was developed with assistance from Google Gemini.

## License

MIT License
