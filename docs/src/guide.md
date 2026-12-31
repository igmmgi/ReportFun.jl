# Guide

This page covers the details that are left out of the README: configuration, keys and sub-keys,
tables, styles, multi-script projects, the Quarto and Typst outputs, and extending the package.

## Configuration

### `ReportFun.toml`

Scripts look for a `ReportFun.toml` in their own directory and then in each parent directory, so
one file at the project root covers every script. Relative paths are resolved from the directory
containing the file.

```toml
store = "manuscript/stats.json"     # raw results (required)
style = "APA7"                      # APA7, Nature, AMA, Lancet, IEEE
latex = "manuscript/stats.tex"      # \rep{...} macro file
tables_dir = "manuscript/tables"    # one standalone .tex file per table
typst = "manuscript/rep.typ"        # Typst helper module
quarto = "manuscript"               # directory that receives _extensions/rep/
prefix = ""                         # prepended to every key
autosave = true                     # save after every report! call
replace_source = true               # prune keys a script no longer records

[style_options]                     # keyword overrides for the style
micro_symbol = "upgreek"
thousands_sep = false
```

Only `store` is needed. If `replace_source` is not given, it is `true` for scripts run with
`julia script.jl` and `false` in interactive sessions.

### Without a configuration file

```julia
report_to("manuscript/stats.json"; latex = "manuscript/stats.tex", style = APA7())
```

`report_to` takes the same output options as `ReportFun.toml` (`latex`, `tables_dir`, `typst`,
`quarto`, `prefix`, `autosave`, `replace_source`) and overrides it. Call `report_to()` with no
arguments to go back to auto-discovery. If there is neither a `ReportFun.toml` nor a `report_to`
call, results are kept in an in-memory store, which is useful for trying things out in the REPL.

## Keys and sub-keys

Keys are dot-separated strings such as `"exp1.rt.aov"`. `report_prefix("exp1")` prepends a prefix to
all following keys; `report_prefix("exp1") do ... end` limits it to a block.

Every entry stores the full inline string under its key and adds sub-keys for partial references
and table cells. For an ANOVA effect `aov.cond`:

| Key | LaTeX output |
|---|---|
| `aov.cond` | `$F(1, 46) = 54.72$, $p < .001$, $\eta_{p}^{2} = .543$` |
| `aov.cond.stat_str` | `$F(1, 46) = 54.72$` |
| `aov.cond.F` | `54.72` |
| `aov.cond.df` / `.df1` / `.df2` | `1, 46` / `1` / `46` |
| `aov.cond.p` | `$< .001$` (table cell) |
| `aov.cond.p_val` | `.001` |
| `aov.cond.p_rel` | `$< .001$` (always includes the relation, e.g. `$= .048$`) |
| `aov.cond.p_str` | `$p < .001$` |
| `aov.cond.stars` | `***` (significance stars; empty when not significant) |
| `aov.cond.es` / `.es_str` | `.543` / `$\eta_{p}^{2} = .543$` |
| `aov.cond.mse` / `.mse_str` / `.ssn` / `.ssd` / `.n` | MSE, sums of squares, and participant count (when present) |
| `aov.cond.eps` / `.eps_str` | Sphericity correction (`$\varepsilon$`, `$\varepsilon_{\text{GG}}$`, or `$\varepsilon_{\text{HF}}$`) |
| `aov.cond.mauchly_w` / `.mauchly_p` / `.mauchly_str` | Mauchly's test (`$W = .64$, $p = .012$`, when `sphericity = ...` is provided) |

Other entry types add their own sub-keys, for example:

- t-tests: `.t`, `.dz` / `.d` / `.g`, `.diff`, `.ci`, `.ci_str`, `.m1` / `.m2`, `.sd1` / `.sd2`, `.means_str` (`500 vs. 549 ms`), `.bf01`, `.bf10`, `.stars`
- regression terms: `.b`, `.b_str`, `.se`, `.z` / `.t`, `.stat_p_str`, `.ci`, `.or`, `.or_eq`, `.or_ci`, `.or_str`, `.stars`
- descriptives: `.m`, `.m_str`, `.sd`, `.sd_str`, `.m_sd_cell`, `.m_ci_cell`, `.min`, `.max`, `.range`
- proportions: `.count`, `.total`, `.pct`, `.ratio`
- ranges: `.low`, `.high`, `.span`
- Mauchly's sphericity test: `.W`, `.stat_str`, `.p`, `.p_str`, `.stars`
- Bayesian posteriors: `.mdn` / `.m` / `.est`, `.hdi` / `.hdi_str`, `.cri` / `.cri_str`, `.pd` / `.pd_str`, `.rope` / `.rope_str`, `.rhat` / `.rhat_str`, `.ess` / `.ess_str`
- z-tests: `.z`, `.stat_str`, `.diff`, `.se`, `.ci`, `.ci_str`, `.p`, `.p_str`, `.stars`

Call `report()` in the REPL, or open `stats.rendered.json`, to see every key with its rendered text.
`report("aov.cond.p_str"; target = :latex)` previews a single key.

## Recording values

`report!(key; ...)` infers the entry type from its keyword arguments:

| Keywords | Entry type |
|---|---|
| `F` or `Fc`, `df`, `p`, optional `etap2` / `etag2` / `eta2` / `omega2`, `es_ci`, `eps_gg` / `eps_hf`, `mse`, `mauchly_w`/`mauchly_p` | ANOVA effect (`Fc` / `jackknife = true` for jackknife $F_c$) |
| `mauchly_w`, `p` | Mauchly's test of sphericity (bounded $W$) |
| `t`, `df`, `p`, optional `dz` / `d` / `g`, `es_ci`, `diff`, `ci`, `show_ci`, `means = (m1, m2)`, `sds = (sd1, sd2)`, `bf01` | t-test |
| `b`, `se`, `z` or `t`, `p`, optional `ci`, `show_ci`, `standardized = true` ($\beta$), `odds_ratio = true` / `exp_ratio = true`, `exp_label = :OR \| :RR \| :IRR \| :HR` | regression term or contrast |
| `r`, `rho`, or `tau`, `p`, optional `df` / `n`, `ci`, `show_ci`, `partial = true` | correlation (Pearson, Spearman, Kendall) |
| `mean` or `median`, optional `sd`, `sem`, `iqr`, `quartiles = (q1, q3)`, `min`, `max`, `ci`, `n` | descriptives (`display = :m_pm_sd`, `:m_pm_se`, `:mdn_quartiles`, …) |
| `count`, `total` | proportion |
| `range = (lo, hi)` or `low`, `high` | range |
| `bf01` or `bf10` | Bayes factor (scientific notation or clamping for extreme values) |
| `median` / `mean`, `hdi` / `cri`, optional `pd`, `rope`, `rhat`, `ess`, `interval_level` | Bayesian posterior summary (`show_pd = true`, `show_rope` / `show_rhat` / `show_ess`) |
| `chisq`, `df`, `p`, optional `n`, `V` / `phi` / `w` | chi-squared test (with optional Cramér's $V$, $\phi$, or Cohen's $w$) |
| any registered symbol, e.g. `H`, `W`, `U`, `ICC`, `D`, `W_sw`, `JB`, `A2` | generic statistic |

Common options are `unit = "μV"`, `signed = true` (always show `+`/`−`), and `digits = 1`.
Descriptives also accept `scale = 100`, for example to report proportions as percentages.

Named tuples are handled the same way, so anything that returns `(t = ..., df = ..., p = ...)`
can be piped straight into `report!`. This includes `AnovaFun.paired_ttest` and
`AnovaFun.independent_ttest`. Their unsigned `dz` / `d` take the sign of `t` unless you pass
`sign_from_t = false`.

### Threshold-safe labelled p-values

Cluster and permutation results are often reported as `p_min`, and corrected values as `p_adj`.
Record them with the matching keyword so the relation (`=` or `<`) is chosen together with the
rounding:

```julia
report!("tfce.pmin"; p_min = minimum(p_corrected))   # p_min < .001  or  p_min = .082
report!("pw.adj"; p_adj = p_holm)                    # p_adj = .012
report!("cl.fwer"; p_fwer = p_cluster)               # p_FWER = .049
report!("custom"; p = p_val, label = :p_min)         # same as p_min = p_val
```

If you would rather write the symbol in the manuscript yourself, use the `.p_rel` sub-key, which
always includes the relation: `$p_{\min}$~\rep{tfce.pmin.p_rel}`. Do not write
`$p_{\min} = \rep{tfce.pmin.p}$`: that breaks as soon as a re-run gives a value below `.001`.

### Sphericity, jackknife ANOVA, and t-test group means

For `AnovaFun.AnovaResult`, pass `epsilon_type = :GG` or `:HF` to distinguish $\varepsilon_{\text{GG}}$
and $\varepsilon_{\text{HF}}$, `show_eps = :always | :never` to control whether $\varepsilon$ is
appended in prose, `jackknife = true` (or `Fc = ...`) for jackknife-adjusted $F_c$ statistics, and
`sphericity = AnovaFun.sphericity_check(aov)` to attach Mauchly's $W$ and $p$ to each effect without
running inference inside ReportFun:

```julia
sph = sphericity_check(aov)
aov |> report!("aov"; epsilon_type = :GG, sphericity = sph)
# \rep{aov.cond.mauchly_str} → W = .64, p = .012
# \rep{aov.cond.eps_str}     → ε_GG = .78

report!("lrp.cond"; Fc = 8.45, df = (1, 19), p = 0.009)
# \rep{lrp.cond}             → F_c(1, 19) = 8.45, p = .009
```

For two-group t-tests, pass `means = (m1, m2)` (and optionally `sds = (sd1, sd2)`) to expose
`.m1`, `.m2`, `.m1_sd1_str`, `.m2_sd2_str`, and `.means_str` (e.g. `"500 vs. 549 ms"`):

```julia
paired_ttest(x, y) |> report!("rt.comp"; means = (mean(x), mean(y)), unit = "ms", digits = 0)
# \rep{rt.comp.means_str}    → 500 vs. 549 ms
```

### Significance stars and standalone formatters

Every `p`-bearing entry exposes `.stars` (`***`, `**`, `*`, or `sig_ns`, configurable via
`sig_thresholds` and `sig_ns` on any style). `format_p(p; stars = true)` appends superscript stars
and `format_p(p; stars = :only)` returns plain stars. Store-free helpers `ReportFun.format_num`,
`ReportFun.format_ci`, and `ReportFun.format_stat` format one-off values without touching a store.

### Batch descriptives and contrast tables

Pass `key_cols` when piping a summary `DataFrame` into `report!` to record each row as a keyed
`:descriptive` entry (matching common column names such as `:mean`/`:M`, `:sd`/`:SD`,
`:sem`/`:SE`/`:err`, `:median`/`:Mdn`, `:iqr`, `:q1`/`:q3`, `:min`, `:max`,
`:Lower`/`:Upper`/`:lower`/`:upper`, `:n`/`:N`, or custom `col_map`). Tables with contrast columns
(`:t` + `Pr(>|t|)` or `:z` + `Pr(>|z|)` alongside `:err`/`:SE`/`:se`, such as `Effects.empairs`
output) are recorded as `:ttest` (finite `dof`) or `:regression` (`z` / infinite `dof`) entries:

```julia
cells |> report!("cells";
    key_cols = [:PreviousCongruency, :CurrentCongruency],
    unit = "ms", digits = 1,
    table = "cell_means",
)
# Records inline entries cells.congruent_incongruent (.m, .sd, .m_sd_cell, ...)
# AND registers table:cell_means.
```

### Package extensions

Extensions load automatically when the corresponding package is loaded:

- **`AnovaFun.jl`**: `AnovaResult` (with `sphericity`, `epsilon_type`, `jackknife`, `table`), `EmmeansResult`, `PairwiseResult`, `paired_ttest`, `independent_ttest`.
- **`MixedModels.jl`**: `MixedModel` fixed effects (with `include_fit = true` for `n_obs`, `aic`, `bic`, `loglik`, `deviance`, `n_groups.<factor>`, and `warn_singular = true` by default), `likelihoodratiotest(m1, m2, ...)` (`:chisq` entries + `ReportTable`), and `VarCorr(m)` (random-effects SDs/correlations + `ReportTable`).
- **`GLM.jl` / `StatsModels.jl`**: `LinearModel` / `GeneralizedLinearModel` (with `include_fit = true` adding `n_obs`, `aic`, `bic`, `deviance`, `loglik`, and omnibus `f_test` for OLS), `ftest(m.model)` (`SingleFTestResult`), `ftest(m1.model, m2.model, ...)` (`FTestResult` + `ReportTable`), and `lrtest(g1, g2, ...)` (`LRTestResult` + `ReportTable`).
- **`HypothesisTests.jl`**: one- and two-sample `TTest` and `ZTest`, `CorrelationTest`, `MannWhitneyUTest`, `SignedRankTest`, `KruskalWallisTest`, `PowerDivergenceTest` (`ChisqTest`), `BinomialTest`, `FisherExactTest`, `OneWayANOVATest`, `LeveneTest`, `BrownForsytheTest`, `FlignerKilleenTest`, `VarianceFTest`, `BartlettTest` (covariance-matrix equality), `ShapiroWilkTest`, `KSTest`, `SignTest`, `JarqueBeraTest`, and `OneSampleADTest`.
- **`StatsBase.jl`**: `summarystats(x)` (`SummaryStats`) recorded as a `:descriptive` entry (`mean`, `sd`, `median`, `q1`, `q3`, `iqr`, `min`, `max`, valid `n`).

### Bayesian posterior summaries

Record posterior point estimates and intervals (e.g. from Turing, MCMCChains, or Stan) using
keywords or a `NamedTuple`. `pd` and `rope` are proportions in `[0, 1]` and render as percentages:

```julia
report!("post.cond";
    median = 0.42, hdi = (0.18, 0.67), interval_level = 0.89,
    pd = 0.996, rope = 0.012, rhat = 1.001, ess = 3420,
    show_rope = true, unit = "ms",
)
# Mdn = 0.42 ms, 89% HDI [0.18, 0.67 ms], pd = 99.6%, ROPE = 1.2%
# Sub-keys: .mdn, .hdi, .hdi_str, .pd, .pd_str, .rope, .rhat_str, .ess_str
```

## Tables

### From statistical models and ANOVAs

`ReportTable` builds formatted tables directly from `AnovaFun`, `GLM`, and `MixedModels` objects,
preserving full precision so tables adapt when rendered under another style:

```julia
# Single ANOVA (auto-places F(df1, df2) in header when df match, or uses a df column otherwise)
ReportTable(aov;
    effect_map = Dict("PreviousCongruency" => "Previous trial"),
    include_stars = :attach,   # false, :attach (superscript), or :column
    caption = "Repeated-Measures ANOVA",
    label = "tbl-anova",
) |> report!("anova")

# Or record both inline entries and a linked ReportRef table in one pipe:
aov |> report!("aov"; table = "anova", table_kwargs = (; caption = "ANOVA summary"))

# Stacked multi-ANOVA with section headers
ReportTable(["Reaction Time" => aov_rt, "Error Rate" => aov_er]) |> report!("anova_both")

# Marginal means (single DV or side-by-side multi-DV)
ReportTable(em; effect = "PreviousCongruency × CurrentCongruency", digits = 1) |> report!("em_tbl")
ReportTable(["RT (ms)" => em_rt, "Error (%)" => em_er]; digits = [0, 1], format = :m_sd) |> report!("means_both")

# Pairwise comparisons (auto-grouped by Context)
ReportTable(pw; digits = 1, unit = "ms") |> report!("pw_tbl")

# Regression (single model, multi-model comparison, model comparison tests, random effects)
ReportTable(lm_fit; include_stars = :column) |> report!("ols_tbl")
ReportTable(["Model 1" => m1, "Model 2" => m2]; include_stars = :attach) |> report!("models_cmp")
ReportTable(MixedModels.likelihoodratiotest(m1, m2); model_names = ["Null", "Full"]) |> report!("lrt_tbl")
ReportTable(VarCorr(m2); caption = "Random-Effects Variance Components") |> report!("vc_tbl")
ReportTable(GLM.ftest(m0.model, m1.model, m2.model)) |> report!("ftest_tbl")
```

### From a table

Any Tables.jl source (for example a `DataFrame`) can be piped into `report!`:

```julia
summary_df |> report!("summary";
    headers = ["Condition", :M, :SD, :p],
    p_cols = [:p],
    p_stars = :column,         # :column (adds star column), :attach (superscript), or false
    signed_cols = [:M],
    int_cols = [:N],           # format as integer with thousands separator
    pct_cols = [:Acc],         # append % / \%
    group_col = :Experiment,   # group rows into TableGroupRow sections
    combine_cols = [(:M, :SD) => :m_sd, (:Lower, :Upper) => :ci],
    spanners = ["Reaction Time (ms)" => 2:3],
    digits = Dict(:M => 2, :SD => 2),
    caption = "Condition means",
    note = :auto,
)
```

Use `star_cols = [:p]` to render a numeric `p`-value column solely as significance stars.
`render_table` supports `:latex`, `:markdown`, `:typst`, `:html`, and `:text` targets, and both
`ReportTable` and `ReportEntry` implement rich `show` methods (`text/plain`, `text/html`,
`text/markdown`, `text/latex`) for REPL, Pluto, Jupyter, and Quarto-Julia notebooks.

### Structured tables

`ReportTable` builds a table from headers and rows. Headers, cells, captions, and notes accept:

- plain strings (Unicode such as `×`, `μ`, `–` is escaped correctly for each target)
- symbols for statistical notation: `:p`, `:etap2`, `:bf01`, `:SD`
- `:F => (1, 46)` for a symbol with degrees of freedom
- tuples for mixed text, e.g. `(:M, " (", :SD, ") [μV]")`
- `ReportRef("key.subkey")` for recorded values
- `nothing` for an em-dash placeholder
- `ReportFun.RawTarget(; latex = ..., typst = ..., markdown = ...)` for backend-specific markup

`TableGroupRow("Experiment 1")` adds a full-width section heading, and `indent_rows` indents the
rows under it:

```julia
report!("anova_summary", ReportTable(
    ["Effect", :F => (1, 46), :p, :etap2],
    [
        TableGroupRow("N400 (300–500 ms)"),
        ["Redundancy", ReportRef("n400.redundancy.F"), ReportRef("n400.redundancy.p"), ReportRef("n400.redundancy.es")],
        ["Operator", ReportRef("n400.operator.F"), ReportRef("n400.operator.p"), ReportRef("n400.operator.es")],
    ];
    indent_rows = [false, true, true],
    caption = "ANOVA summary",
    note = ("Effect sizes are partial ", :etap2, "."),
    note_macro = :tablenote,     # use apa7.cls \tablenote instead of threeparttable tablenotes
    label = "tab:anova",
))
```

LaTeX output defaults to `booktabs` and `threeparttable`, and supports layout options on both
`ReportTable(...)` and `render_table(...)`:

- `floating = false`: emits `\begin{tabular}...\end{tabular}` without `\begin{table}` or `threeparttable`.
- `only_contents = true`: emits only `\toprule`, header, `\midrule`, rows, and `\bottomrule` (for embedding in a custom tabular environment).
- `environment = :longtable`: multi-page `longtable` with repeated headers and continued footers.
- `two_column = true` (`table*`), `landscape = true` (`sidewaystable` / `\begin{landscape}`), `placement = "t"`, and `font_size = "small"` (or `nothing` to omit).
- `align` accepts `:S` for `siunitx` decimal-point alignment in LaTeX (falling back to right alignment in Markdown and Typst).

Tables can reference keys recorded by other scripts. If a referenced key is missing when the files
are written, a visible `??key??` placeholder is rendered and a warning is printed instead of
failing the export.

## Styles

| Style | Typical use |
|---|---|
| `APA7()` | Psychology (default): `p < .001`, no leading zero for bounded values |
| `Nature()` | Exact p-values, scientific notation below `.001` |
| `AMA()` | Medical journals: uppercase `P`, CIs in parentheses with "to" |
| `Lancet()` | Like AMA, with leading zeros |
| `IEEE()` | Engineering: leading zeros, square-bracket CIs |
| `CustomStyle(...)` | Full control over every option |

Each built-in style accepts keyword overrides, for example `APA7(micro_symbol = :upgreek)`,
`APA7(thousands_sep = false)`, `APA7(ci_unit_position = :outside)`, `APA7(bf_exact = false)`,
or localized German APA:

```julia
de = APA7(decimal_mark = ",", ci_sep = "; ", ci_label = "-KI", note_label = "Anmerkung.")
```

The available options are the fields of `CustomStyle` (digits for each quantity, `p_min`, `p_exact`,
`leading_zero_bounded`, `ci_brackets`, `ci_sep`, `ci_label`, `ci_unit_position`, `decimal_mark`,
`thousands_mark`, `note_label`, `bf_exact`, `bf_scientific_above`/`below`, `sig_thresholds`,
`plus_sign`, `anova_effect_size`, and so on).

Values are stored unrounded in `stats.json`, and the style is applied only when the files are
written, so each number is rounded exactly once.

## Multiple scripts

Several scripts can share one `stats.json`. Each entry records the script that wrote it
(`source`, taken from the file name). When a script is run with `replace_source = true`:

- entries from other scripts are never touched;
- keys this script wrote in a previous run but not in the current one are removed when the script
  finishes (at `ReportFun.report_flush()` or process exit), not during intermediate saves.

Writes are protected by a lock file, keys are sorted so the JSON diffs cleanly, and files are only
rewritten when something changed. Wrap large loops in `ReportFun.report_batch() do ... end` to
save once at the end.

`ReportFun.delete_source!(store, "old_script")` followed by `ReportFun.save!(store)` removes
everything a script recorded, for example after renaming it.

### Auditing, restyling, and diffing

- **Audit a manuscript** before compiling (`check_manuscript` scans `.tex`, `.typ`, `.qmd`/`.md` files or directories, follows `\input` / `#include`, and verifies `ReportRef`s inside cited tables):

```julia
audit = check_manuscript("manuscript/manuscript.tex")   # auto-discovers ReportFun.toml / stats.json
check_manuscript("manuscript/"; strict = true)          # throws on missing keys (with typo suggestions)
```

- **Re-render / change style** without re-running analysis scripts (e.g. after changing `style` in `ReportFun.toml` from `"APA7"` to `"Nature"`):

```julia
render_project()                                        # re-renders from ReportFun.toml + stats.json
render_project(; style = Nature())                      # override style without editing ReportFun.toml
render_project("manuscript/stats.json"; style = Lancet(), latex = "manuscript/stats.tex")
```

- **Compare two runs** (`diff_store` flags changed values, added/removed keys and tables, and `p`-values crossing $\alpha = .05$):

```julia
diff_store("manuscript/stats_old.json", "manuscript/stats.json")
```

- **Cross-script overwrite protection**: if one script overwrites a key or table previously recorded by another script, ReportFun logs a warning (disable with `warn_overwrite = false` in `ReportFun.toml` or `report_to`).

## Output formats

### LaTeX

Add `\input{stats}` to the preamble and use `\rep{key}` or `\rep{table:name}`. Missing keys render
as a bold `??key??` instead of stopping compilation. Use [`flatten_latex`](@ref) to produce a
submission file with every `\rep{...}` replaced by its value (pass `inline_inputs = true` to also
merge `\input{...}` files).

### Quarto

Set `quarto = "<dir>"` (or call `ReportFun.export_quarto(dir)`). This writes a small Lua shortcode
extension into `<dir>/_extensions/rep/`, which reads `stats.rendered.json` when the document is
rendered. Use `{{< rep key >}}` and `{{< rep table:name >}}`; the same document renders to PDF,
HTML, and Word. Use [`flatten_quarto`](@ref) to expand every shortcode into a standalone `.qmd`
requiring neither `_extensions/rep/` nor `stats.json`.

### Typst

Set `typst = "rep.typ"` (or call `ReportFun.export_typst`) and import it:

```typst
#import "rep.typ": rep, rep-table, rep-raw
Main effect: #rep("aov.cond").
#rep-table("anova_summary")
```

`rep-raw("key")` returns the unrounded values as a Typst dictionary. Use [`flatten_typst`](@ref) to
produce a self-contained `.typ` file with `#rep`, `#rep-table`, `#rep-raw`, and optional `#include`
files inlined.

## Extending

### New symbols

```julia
ReportFun.register_symbol!(:dprime; latex = "d'", typst = "d'", markdown = "*d*′", html = "<i>d</i>′", text = "d'")
report!("sdt.dprime"; dprime = dprime_val)
```

Pass `bounded = true` for quantities in [−1, 1] so the style's leading-zero rule applies.

### New entry types

```julia
function ReportFun.render_kind(::Val{:auc}, e::ReportFun.ReportEntry, ctx::ReportFun.RenderContext)
    v = ReportFun.fmt_num(ctx, e.raw["auc"]; digits = 2, bounded = true)
    return OrderedDict("" => ReportFun.sym_eq(ctx, :AUC, v), "auc" => ReportFun.cell(ctx, v))
end
report!("clf.auc", ReportFun.ReportEntry(:auc, Dict("auc" => auc_val)))
```

### Results from other packages

Define a method for the result type and record entries on the store:

```julia
function ReportFun.report!(store::ReportFun.ReportStore, key::AbstractString, x::MyResult; kwargs...)
    report!(store, key; t = x.t, df = x.df, p = x.p, kwargs...)
    return x
end
```

The formatting helpers (`fmt_num`, `fmt_int`, `fmt_df`, `fmt_p`, `fmt_ci`, `sym_eq`, `sym_with_df`,
`cell`, `math_wrap`, `unit_math`, `unit_text`, `en_dash`, `escape_text`) handle rounding, signs,
leading zeros, units, escaping, and target-specific markup.
