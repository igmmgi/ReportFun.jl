"""
    ReportFun

Reproducible statistical reporting: record full-precision results from any analysis script
with `report!` / `@report`, then render them consistently (APA 7, Nature, or a custom style)
into LaTeX, Quarto, and Typst. ReportFun never performs statistical inference; it only records
and formats reported results.
"""
module ReportFun

using Dates: Dates
using FileWatching.Pidfile: mkpidlock
using JSON: JSON
using OrderedCollections: OrderedDict
using Printf: Printf
using SHA: sha256
using TOML: TOML
using Tables: Tables

# Daily reporting API
export report!, report, @report, report_to, report_prefix

# Tables
export ReportTable, ReportRef, TableGroupRow, render_table

# Styles
export APA7, Nature, AMA, Lancet, IEEE, CustomStyle

# Submission, workflow, auditing & standalone p-value formatting
export flatten_latex, flatten_typst, flatten_quarto
export check_manuscript, render_project, diff_store, format_p

@static if VERSION >= v"1.11"
    eval(Expr(
        :public,
        :ReportStore, :ReportEntry, :LatexTableOptions, :ManuscriptAudit, :StoreDiff,
        :save!, :load_store, :delete_source!,
        :report_flush, :report_batch, :reset_session!,
        :export_latex, :export_quarto, :export_typst,
        :AbstractReportStyle, :style_config, :RenderContext, :render_kind, :register_symbol!,
        :fmt_stars, :fmt_bf, :format_num, :format_ci, :format_stat,
        :Sym, :RichText, :RawTarget, :rendered_path, :rendered_flat_map,
    ))
end

include("styles.jl")
include("symbols.jl")
include("formatting.jl")
include("entries.jl")
include("store.jl")
include("tables.jl")
include("export_latex.jl")
include("export_quarto.jl")
include("export_typst.jl")
include("report.jl")
include("workflow.jl")

end # module ReportFun
